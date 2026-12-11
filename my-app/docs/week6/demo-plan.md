# ClassQ demo plan (initial presentation)

**7 minutes: web app and API.** For December 16 I add 2 to 3 minutes for the Flutter app, plus fixes from the feedback I get.

| Time | Part | What I will show |
| --- | --- | --- |
| 1 min | **Problem** | Online defenses and consultations where students keep checking a shared document and teachers message each group by hand. My personas Marcus (waits, gets anxious when the document stops updating) and Sir Bustos (calls groups, wants one click). The MVP: join without an account, live position, one *Call Next*, serve or no-show |
| 2 min | **User flow** | On a phone-width window: join as a group, land on My place (*You are number 3 of 5 in line*). Then as staff: *Call Next*, show My place changing by itself to *It's your turn!* and the *Join Call* button, then *Serve* |
| 1 min | **Data** | The ERD (`rooms`, `services`, `tickets`), a ticket row in psql, and the Reports page with the "where do we lose groups?" table |
| 2 min | **API** | Run the Postman collection in the Collection Runner (all tests green), then send one request that must fail: `POST /api/v1/tickets` with an empty group name for a **422**, or call a ticket that is not allowed for a **409** |
| 1 min | **Code** | `call_next()` in `queries.py`: the `FOR UPDATE SKIP LOCKED` query, explained in my own words |

**Before my turn:** `docker compose up -d`, `flask --app app db upgrade`, `flask --app app seed`, then join a few groups so the dashboard and the reports are not empty. Open the app, Postman and psql in separate windows.

## My failure plan

- Start Docker and seed the data **before** my turn, and open the app once to check it loads.
- Keep screenshots ready of: the phone-width join page, My place, the staff dashboard, the Reports page, the Postman Collection Runner results, and the `EXPLAIN ANALYZE` before and after.
- If the network or Docker fails, I show the screenshots and the code in VS Code, and explain the Postman collection from the exported file.
- If the live demo breaks halfway, I continue from the next step with the screenshots instead of fixing it on stage.

## Practice

**Data: why these tables and keys? What happens on delete?**
`rooms` holds the meeting link, `services` holds the service names and codes, and `tickets` belongs to one room and one service (two 1:N relationships). There is no users table, because students never log in and I collect as little personal data as possible. A room or service that still has tickets cannot be deleted (`ON DELETE RESTRICT`), so a service is switched off instead.

**Queries: walk me through this join. Where is your index used?**
The dashboard joins `tickets` to `services` to show each ticket's service name and code in one query. The index `ix_tickets_waiting` is a partial index on `(room_id, created_at, id)` for waiting tickets only, so the upcoming line and *Call Next* read the first rows in the right order without sorting. The `EXPLAIN ANALYZE` shows it in the plan.

**Concurrency: what if two staff press Call Next at the same moment?**
The query uses `FOR UPDATE SKIP LOCKED`, so the second request skips the ticket the first one has locked. On top of that, a unique index allows only one `called` ticket per room, so the database refuses a second call even if some code forgets to lock.

**API design: why this status code? Why PATCH and not PUT?**
`201 Created` with a `Location` header for a new ticket, `422` when the JSON is valid but the values are wrong, `409` when the request is valid but the ticket's current state does not allow it (for example serving a ticket that is still waiting). `PATCH` changes one field (the status), whereas `PUT` would replace the whole ticket.

**Validation: what stops bad data if someone skips your form?**
Three layers. The form attributes help honest users, Flask and the API validate every field and return 400, 409 or 422, and the database refuses bad data with NOT NULL, CHECK, UNIQUE and foreign keys. I tested each layer separately in `docs/week4/validation.md`.

**Process: show the issue, branch and pull request.**
Issue `Week 6: queries, reports and REST API`, branch `feature/week6-api`, and the pull request into `main` that closes it, with the Reports screenshot and the Collection Runner results.

*Rehearsed with a timer: TODO (date and time it took).*
