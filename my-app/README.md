# ClassQ

ClassQ is a lightweight real-time queue management system tailored for academic defenses and 1-on-1 consultation sessions. It automates student turn-tracking and alerts, eliminating idle anxiety and the manual overhead of updating spreadsheets and shared documents.

## Documentation
- [Functional and Non-functional Requirements](docs/requirements.md)
- [REST API reference](docs/api.md)
- Reports: [Week 3](docs/week3/report.md) · [Week 4](docs/week4/report.md) · [Week 6](docs/week6/report.md)
- Database: [Schema design](docs/week4/schema.md) · [Validation evidence](docs/week4/validation.md)
- Week 6: [Plan](docs/week6/plan.md) · [Queries](docs/week6/queries.md) · [Concurrency](docs/week6/concurrency.md) · [Performance](docs/week6/performance.md) · [Demo plan](docs/week6/demo-plan.md)

## Project structure

```
my-app/
├── .env.example
├── .gitignore
├── api.py
├── app.py
├── compose.yaml
├── docs/
│   ├── api.md
│   ├── requirements.md
│   ├── week1/
│   │   ├── proposal.md
│   │   └── proposal.pdf
│   ├── week3/
│   │   ├── accessibility.md
│   │   ├── feedback.md
│   │   ├── persona-imgs/
│   │   │   ├── persona-1-stock.png
│   │   │   └── persona-2-stock.png
│   │   ├── personas.md
│   │   ├── report.md
│   │   ├── screenshots/
│   │   │   ├── lighthouse-join.png
│   │   │   ├── lighthouse-queue.png
│   │   │   ├── lighthouse-staff.png
│   │   │   ├── nomouse-test1.png
│   │   │   ├── nomouse-test2.png
│   │   │   ├── section-10b-after.png
│   │   │   ├── section-10b-before.png
│   │   │   ├── section-10d-join-laptop.png
│   │   │   ├── section-10d-join-phone.png
│   │   │   ├── section-10d-queue-laptop.png
│   │   │   ├── section-10d-queue-phone.png
│   │   │   ├── section-10d-staff-laptop.png
│   │   │   └── section-10d-staff-phone.png
│   │   ├── usability-test.md
│   │   └── wireframes/
│   │       ├── join-laptop.png
│   │       ├── join-phone.png
│   │       ├── staff-laptop.png
│   │       ├── staff-phone.png
│   │       ├── ticket-laptop.png
│   │       └── ticket-phone.png
│   ├── week4/
│       ├── persistence.md
│       ├── report.md
│       ├── schema-review.md
│       ├── schema.md
│       ├── screenshots/
│       │   ├── 11a-screenshot_1.png
│       │   ├── 11a-screenshot_2.png
│       │   ├── 11b-screenshot_1.png
│       │   ├── 11b-screenshot_2.png
│       │   ├── 11c-1_crud-create.png
│       │   ├── 11c-2_crud-read.png
│       │   ├── 11c-3-1_crud-update.png
│       │   ├── 11c-3-2_crud-update.png
│       │   ├── 11c-3-3_crud-update.png
│       │   ├── 11c-4-1_crud-soft-delete.png
│       │   ├── 11c-4-2_crud-soft-delete.png
│       │   ├── 11c-5_crud-hard-delete.png
│       │   └── erd.png
│       └── validation.md
│   └── week6/
│       ├── classq.postman_collection.json
│       ├── concurrency.md
│       ├── demo-plan.md
│       ├── performance.md
│       ├── plan.md
│       ├── queries.md
│       ├── report.md
│       └── screenshots/
├── migrations/
│   ├── alembic.ini
│   ├── env.py
│   ├── README
│   ├── script.py.mako
│   └── versions/
│       ├── 196d07260edc_initial_tables.py
│       ├── b4ff024814a6_one_called_ticket_per_room.py
│       ├── ad7398bc782d_add_ticket_called_at.py
│       └── d4c4da780af2_add_ticket_indexes.py
├── models.py
├── my-app/
├── queries.py
├── README.md
├── requirements.txt
├── static/
│   ├── css/
│   │   └── style.css
│   ├── js/
│   │   └── main.js
│   └── logo.png
└── templates/
    ├── _badges.html
    ├── base.html
    ├── index.html
    ├── join.html
    ├── reports.html
    ├── services.html
    ├── staff.html
    └── ticket.html

```

## Routes

| URL | Method | View function | What it does |
| :--- | :--- | :--- | :--- |
| `/` | `GET` | `index()` | Landing page with a call-to-action to join the queue |
| `/join` | `GET` | `join_form()` | Shows the join form with the active services in a dropdown |
| `/join` | `POST` | `join()` | Validates the group name, topic and service, then saves a new ticket in PostgreSQL. Returns `400` for invalid input and `409` if that group is already in line |
| `/queue/<int:ticket_id>` | `GET` | `ticket()` | Live student ticket status page (“My place”): the ticket label, status, position in line (“You are number 3 of 5 in line”, from a window function), the upcoming line and the meeting link when called. Returns `404` for an unknown ticket |
| `/queue/<int:ticket_id>/status.json` | `GET` | `ticket_status()` | JSON endpoint polled every 5s with the ticket status, `position`, `in_line`, upcoming tickets and who is being called |
| `/queue/<int:ticket_id>/leave` | `POST` | `leave()` | Lets a waiting or called student leave the queue. This is a soft delete: the status becomes `left` and the row stays |
| `/staff` | `GET` | `staff_dashboard()` | Staff dashboard with service filter (`?service_id=`), meeting link form and queue table (one `JOIN` query, with a *Waiting long* badge), refreshed every 5s |
| `/staff/reports` | `GET` | `staff_reports()` | Reports page: daily totals for the last 7 days, services used today with their average wait, and the services that lose the most groups (no-show or left) |
| `/staff/call-next` | `POST` | `call_next()` | Calls the oldest waiting ticket in the room, using a row lock (`FOR UPDATE SKIP LOCKED`) so two staff never get the same ticket. Refused while another ticket is being called |
| `/staff/tickets/<int:ticket_id>/<action>` | `POST` | `staff_action()` | Marks a ticket as `call`, `serve` or `no-show`, or hard-deletes it with `delete` (the row is removed). `Serve` and `no-show` only work on the called ticket, and a `call` is refused while another ticket is being called |
| `/staff/meeting-link` | `POST` | `set_meeting_link()` | Saves the Google Meet / Zoom link on the room in PostgreSQL. Called students see it as the Join Call button |
| `/staff/clear` | `POST` | `clear_queue()` | Deletes all tickets in the room |
| `/staff/services` | `GET` | `services_list()` | Manage services page: every service with its code, active switch and ticket count |
| `/staff/services` | `POST` | `service_create()` | Adds a service with a name and a 2 to 4 letter code. Rejects a duplicate name or code |
| `/staff/services/<int:service_id>` | `POST` | `service_edit()` | Renames a service and switches it on or off. A switched-off service disappears from the join form |
| `/staff/services/<int:service_id>/delete` | `POST` | `service_delete()` | Deletes a service. Refused if the service still has tickets, so switch it off instead |

## REST API

The JSON API lives under `/api/v1` and is documented, with real request and response examples, in [`docs/api.md`](docs/api.md). Every error uses the same shape (`title`, `status` and, for validation problems, `errors`).

| Method and path | What it does | Success | Errors |
| :--- | :--- | :--- | :--- |
| `GET /api/v1/services` | Lists the active services | `200` | |
| `GET /api/v1/tickets` | Lists tickets, filtered by `status` and `service_id`, paged with `limit` and `offset` | `200` | `400` |
| `POST /api/v1/tickets` | Joins the queue with `group_name`, `topic` and `service_id` | `201` | `400`, `409`, `422` |
| `GET /api/v1/tickets/{id}` | One ticket, with its `position` and `in_line` | `200` | `404` |
| `PATCH /api/v1/tickets/{id}` | Changes a ticket's status (`waiting` → `called`, `called` → `served` or `no-show`, and either → `left`) | `200` | `404`, `409`, `422` |
| `DELETE /api/v1/tickets/{id}` | Permanently removes a ticket | `204` | `404` |
| `GET /api/v1/rooms` | Lists the queue rooms with their meeting link | `200` | |
| `PATCH /api/v1/rooms/{id}` | Changes a room's meeting link | `200` | `404`, `422` |
| `POST /api/v1/rooms/{id}/call-next` | Calls the oldest waiting ticket in the room | `200` | `404`, `409` |

The API has no login yet, so staff actions are open to anyone who knows the URL until Week 11.

To test it, import [`docs/week6/classq.postman_collection.json`](docs/week6/classq.postman_collection.json) into Postman and run it in the Collection Runner with Flask running. It has a success request and a failure request for every endpoint.

# Setup Guide (CLI)

## 1. Set up the Python environment

```bash
# create (once per project)
python -m venv .venv

# activate (every new terminal)
.venv\Scripts\activate          # Windows
source .venv/bin/activate       # macOS/Linux

# install the packages
pip install -r requirements.txt
```

Your prompt shows `(.venv)` when the environment is active. Some systems use `python3` or `py` instead of `python`.
If PowerShell blocks the activate script, run `Set-ExecutionPolicy -Scope CurrentUser RemoteSigned` once, or use Command Prompt.

If you add more packages later, record them with:

```bash
pip freeze > requirements.txt
```

## 2. Set up the database

ClassQ stores everything in PostgreSQL, which runs in Docker. Start Docker Desktop first.

```bash
# copy the example settings, then edit .env and set your own password
# (use the same password in POSTGRES_PASSWORD and DATABASE_URL)
copy .env.example .env          # Windows
cp .env.example .env            # macOS/Linux

# start PostgreSQL in the background
docker compose up -d
docker compose ps               # classq-db should say "healthy"

# create the tables, then add the starting services and the default room
flask --app app db upgrade
flask --app app seed
```

`.env` is ignored by Git, so your password is never committed. The `seed` command is safe to run twice. To start over with an empty database, run `docker compose down -v` and repeat the steps above.

## 3. Run the app

```bash
flask --app app run --debug
```

Open http://127.0.0.1:5000. With `--debug`, the server reloads every time you save a file. Never use debug mode in production.

The staff pages (`/staff`) and the API are open to anyone until login is added in Week 11.

