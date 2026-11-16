# ClassQ

ClassQ is a lightweight real-time queue management system tailored for academic defenses and 1-on-1 consultation sessions. It automates student turn-tracking and alerts, eliminating idle anxiety and the manual overhead of updating spreadsheets and shared documents.

## Documentation
- [Functional and Non-functional Requirements](docs/requirements.md)

## Project structure

```
my-app/
├── .env.example
├── .gitignore
├── app.py
├── compose.yaml
├── docs/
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
│   └── week4/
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
├── migrations/
│   ├── alembic.ini
│   ├── env.py
│   ├── README
│   ├── script.py.mako
│   └── versions/
│       ├── 196d07260edc_initial_tables.py
│       └── b4ff024814a6_one_called_ticket_per_room.py
├── models.py
├── my-app/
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
| `/queue/<int:ticket_id>` | `GET` | `ticket()` | Live student ticket status page (“My place”): the ticket label, status, people ahead, the upcoming line and the meeting link when called. Returns `404` for an unknown ticket |
| `/queue/<int:ticket_id>/status.json` | `GET` | `ticket_status()` | JSON endpoint polled every 5s with the ticket status, people ahead, upcoming tickets and who is being called |
| `/queue/<int:ticket_id>/leave` | `POST` | `leave()` | Lets a waiting or called student leave the queue. This is a soft delete: the status becomes `left` and the row stays |
| `/staff` | `GET` | `staff_dashboard()` | Staff dashboard with service filter (`?service_id=`), meeting link form and queue table, refreshed every 5s |
| `/staff/call-next` | `POST` | `call_next()` | Calls the oldest waiting ticket in the room. Refused while another ticket is being called |
| `/staff/tickets/<int:ticket_id>/<action>` | `POST` | `staff_action()` | Marks a ticket as `call`, `serve` or `no-show`, or hard-deletes it with `delete` (the row is removed). `Serve` and `no-show` only work on the called ticket, and a `call` is refused while another ticket is being called |
| `/staff/meeting-link` | `POST` | `set_meeting_link()` | Saves the Google Meet / Zoom link on the room in PostgreSQL. Called students see it as the Join Call button |
| `/staff/clear` | `POST` | `clear_queue()` | Deletes all tickets in the room |
| `/staff/services` | `GET` | `services_list()` | Manage services page: every service with its code, active switch and ticket count |
| `/staff/services` | `POST` | `service_create()` | Adds a service with a name and a 2 to 4 letter code. Rejects a duplicate name or code |
| `/staff/services/<int:service_id>` | `POST` | `service_edit()` | Renames a service and switches it on or off. A switched-off service disappears from the join form |
| `/staff/services/<int:service_id>/delete` | `POST` | `service_delete()` | Deletes a service. Refused if the service still has tickets, so switch it off instead |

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

## 2. Run the app

```bash
flask --app app run --debug
```

Open http://127.0.0.1:5000. With `--debug`, the server reloads every time you save a file. Never use debug mode in production.

