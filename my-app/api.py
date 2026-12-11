"""ClassQ REST API, served under /api/v1.

The rules (validation, queue order, allowed status changes) live here once, so the web
pages, Postman and the Flutter app all get the same behavior.
"""
from flask import Blueprint, current_app, request, url_for
from sqlalchemy import func
from sqlalchemy.exc import IntegrityError
from werkzeug.exceptions import HTTPException

from models import Room, Service, Ticket, db
from queries import call_next, queue_position

api = Blueprint("api", __name__, url_prefix="/api/v1")


# ---------------------------------------------------------------------------
# One error format: {"title": ..., "status": ..., "errors": {...}}
# ---------------------------------------------------------------------------

def problem(status, title, errors=None):
    body = {"title": title, "status": status}
    if errors:
        body["errors"] = errors
    return body, status


@api.errorhandler(HTTPException)
def http_error(e):
    return problem(e.code, e.name)


@api.app_errorhandler(404)
@api.app_errorhandler(405)
def routing_error(e):
    # A wrong URL or method never reaches the blueprint, so catch it app-wide
    # and answer in JSON only for API paths. Other pages keep Flask's HTML page.
    if request.path.startswith(api.url_prefix):
        return problem(e.code, e.name)
    return e


@api.errorhandler(Exception)
def server_error(e):
    db.session.rollback()
    current_app.logger.exception(e)
    return problem(500, "Something went wrong.")


# ---------------------------------------------------------------------------
# Serializers: only these fields leave the server
# ---------------------------------------------------------------------------

def service_json(s):
    return {"id": s.id, "name": s.name, "code": s.code}


def room_json(r):
    return {"id": r.id, "name": r.name, "meeting_link": r.meeting_link}


def ticket_json(t):
    position, in_line = queue_position(t.id)
    return {
        "id": t.id,
        "label": f"{t.service.code}{t.id:02d}",
        "status": t.status,
        "group_name": t.group_name,
        "topic": t.topic,
        "service_id": t.service_id,
        "service": t.service.name,
        "position": position,
        "in_line": in_line,
        "created_at": t.created_at.isoformat(),
        "called_at": t.called_at.isoformat() if t.called_at else None,
    }


def default_room():
    """ClassQ has one default room for now (created by the seed command)."""
    return db.session.scalar(db.select(Room).order_by(Room.id))


# ---------------------------------------------------------------------------
# Part 7: reading
# ---------------------------------------------------------------------------

@api.get("/services")
def list_services():
    stmt = db.select(Service).filter_by(active=True).order_by(Service.id)
    return [service_json(s) for s in db.session.scalars(stmt)]


STATUSES = {"waiting", "called", "served", "no-show", "left"}


@api.get("/tickets")
def list_tickets():
    status = request.args.get("status", "waiting")
    if status not in STATUSES:
        return problem(400, f"Unknown status '{status}'.")
    limit = min(max(request.args.get("limit", 20, type=int), 1), 100)
    offset = max(request.args.get("offset", 0, type=int), 0)
    base = db.select(Ticket).filter_by(status=status)
    service_id = request.args.get("service_id", type=int)
    if service_id:
        base = base.filter_by(service_id=service_id)
    total = db.session.scalar(db.select(func.count()).select_from(base.subquery()))
    items = db.session.scalars(
        base.order_by(Ticket.created_at, Ticket.id).limit(limit).offset(offset)).all()
    return {"items": [ticket_json(t) for t in items],
            "total": total, "limit": limit, "offset": offset}


@api.get("/tickets/<int:ticket_id>")
def get_ticket(ticket_id):
    return ticket_json(db.get_or_404(Ticket, ticket_id))


# ---------------------------------------------------------------------------
# Part 8: creating, changing and deleting
# ---------------------------------------------------------------------------

def validate_ticket(data):
    errors = {}
    name = data.get("group_name")
    if not isinstance(name, str) or not name.strip() or len(name.strip()) > 60:
        errors["group_name"] = "Required, up to 60 characters."
    topic = data.get("topic")
    if not isinstance(topic, str) or not topic.strip() or len(topic.strip()) > 150:
        errors["topic"] = "Required, up to 150 characters."
    sid = data.get("service_id")
    if not isinstance(sid, int) or isinstance(sid, bool):
        errors["service_id"] = "Required integer."
    else:
        s = db.session.get(Service, sid)
        if s is None or not s.active:
            errors["service_id"] = "No such service."
    return errors


@api.post("/tickets")
def create_ticket():
    data = request.get_json(silent=True)
    if not isinstance(data, dict):
        return problem(400, "Body must be a JSON object.")
    errors = validate_ticket(data)
    if errors:
        return problem(422, "Invalid ticket.", errors)
    room = default_room()
    if room is None:
        return problem(503, "The queue is not open yet.")
    t = Ticket(room=room, service_id=data["service_id"],
               group_name=data["group_name"].strip(), topic=data["topic"].strip())
    db.session.add(t)
    try:
        db.session.commit()
    except IntegrityError:
        db.session.rollback()  # the unique index on active group names in a room
        return problem(409, "That group is already in the queue.")
    return ticket_json(t), 201, {"Location": url_for("api.get_ticket", ticket_id=t.id)}


# The allowed status changes: a small state machine.
NEXT = {"waiting": {"called", "left"},
        "called": {"served", "no-show", "left"}}


@api.patch("/tickets/<int:ticket_id>")
def update_ticket(ticket_id):
    t = db.get_or_404(Ticket, ticket_id)
    data = request.get_json(silent=True)
    if not isinstance(data, dict) or "status" not in data:
        return problem(422, "Invalid change.", {"status": "Required."})
    new = data["status"]
    if new not in STATUSES:
        return problem(422, "Invalid change.", {"status": f"Must be one of {sorted(STATUSES)}."})
    if new not in NEXT.get(t.status, set()):
        return problem(409, f"Cannot go from {t.status} to {new}.")
    t.status = new
    if new == "called":
        t.called_at = func.now()
    try:
        db.session.commit()
    except IntegrityError:
        db.session.rollback()  # the database allows only one called ticket per room
        return problem(409, "Another ticket is already being called.")
    return ticket_json(t)


@api.delete("/tickets/<int:ticket_id>")
def delete_ticket(ticket_id):
    db.session.delete(db.get_or_404(Ticket, ticket_id))
    db.session.commit()
    return "", 204


# ClassQ's own resource: the room, which holds the meeting link students are sent to.

@api.get("/rooms")
def list_rooms():
    return [room_json(r) for r in db.session.scalars(db.select(Room).order_by(Room.id))]


@api.patch("/rooms/<int:room_id>")
def update_room(room_id):
    room = db.get_or_404(Room, room_id)
    data = request.get_json(silent=True)
    if not isinstance(data, dict):
        return problem(400, "Body must be a JSON object.")
    link = data.get("meeting_link")
    if (not isinstance(link, str) or len(link.strip()) > 300
            or not link.strip().startswith(("https://", "http://"))):
        return problem(422, "Invalid room.",
                       {"meeting_link": "Enter a full link starting with https:// (up to 300 characters)."})
    room.meeting_link = link.strip()
    db.session.commit()
    return room_json(room)


@api.post("/rooms/<int:room_id>/call-next")
def api_call_next(room_id):
    db.get_or_404(Room, room_id)
    if db.session.scalar(db.select(Ticket.id).filter_by(room_id=room_id, status="called")):
        return problem(409, "Another ticket is already being called.")
    try:
        t = call_next(room_id)
    except IntegrityError:
        db.session.rollback()  # someone else called a ticket a moment earlier
        return problem(409, "Another ticket is already being called.")
    if t is None:
        return problem(409, "No one is waiting.")
    return ticket_json(t)
