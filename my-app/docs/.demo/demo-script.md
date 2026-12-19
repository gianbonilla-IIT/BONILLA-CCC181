# ClassQ demo script: everything through SQL and the API, no front-end

**The rule:** I do not open the web pages. I show the data and the logic with **psql** (SQL) and **Postman** (the API), and I explain the code in VS Code. Every API call is checked in the database right after it, so the audience sees that it really changed the data.

**Time: 7 minutes.** Problem 0:30 · Data 1:00 · Queries 2:15 · API 2:30 · Code 0:45.

---

## Before my turn (5 minutes, do this early)

**1. Start everything**

```
docker compose up -d
flask --app app db upgrade
flask --app app seed
flask --app app run --debug
```

Leave Flask running in its own terminal. The API needs it, but the browser is not used.

**2. Load the demo data** (10 tickets over 3 days, with different statuses). It deletes every ticket, so use it on the development database only. In a second PowerShell window:

```
Get-Content docs/.demo/demo-data.sql | docker compose exec -T db psql -U classq
```

(or open psql and paste the contents of `demo-data.sql`). Check it:

```
docker compose exec db psql -U classq
```

```sql
SELECT status, count(*) FROM tickets GROUP BY status ORDER BY status;
```

You should see: `left 1`, `no-show 1`, `served 4`, `waiting 4`.

**3. Open four windows and put them where you can switch quickly**

| Window | What is in it |
|---|---|
| **A: SQL** | `docker compose exec db psql -U classq`, then type `\pset pager off` (so long output does not freeze) |
| **B: Postman** | The ClassQ API collection imported, Flask running |
| **C: Code** | VS Code with `queries.py` open at `call_next()` and `api.py` open at `create_ticket()` |
| **D: Flask terminal** | Just leave it running |

Zoom the fonts in A and C so the back row can read them.

**4. Warm up Postman.** The collection saves values between requests (`service_id`, `room_id`, `called_id`). Before you present, send these two once, so the values exist:

- **0. Rooms: list the room** (saves `room_id`)
- **1. Services: list active services** (saves `service_id`)

Without them, the create and call-next requests have an empty variable and fail.

**5. Rehearse once with a timer.** After each rehearsal, reload the demo data (step 2), because the demo changes tickets.

---

## The 7-minute run

### 0:00 Problem (30 seconds, talk only)

> "In my class, defenses and consultations happen online, one group at a time. Students keep refreshing a shared document, and teachers message each group by hand. ClassQ is a queue: a group joins, sees its place, and the teacher calls the next group with one action. Today I show how it works underneath: the database, the SQL, and the API."

### 0:30 Data (1 minute), in window A

```sql
\dt
\d tickets
SELECT id, name, code, active FROM services;
SELECT id, name, meeting_link FROM rooms;
SELECT status, count(*) FROM tickets GROUP BY status ORDER BY status;
```

**Say:** "Three tables: `rooms` holds the meeting link, `services` holds the kinds of session, and `tickets` is one row per group in the queue. Each ticket belongs to one room and one service, so those are the two relationships."

**Scroll `\d tickets` and point at three things at the bottom:**

1. **Foreign keys with `ON DELETE RESTRICT`:** "A room or service that still has tickets cannot be deleted."
2. **Check constraints:** "The status can only be one of five values, and the group name and topic cannot be blank."
3. **The two partial unique indexes:** `ux_tickets_active_group_name` ("the same group cannot be in line twice") and `ux_tickets_one_called_per_room` ("only one ticket can be called at a time").

### 1:30 Queries (2 minutes 15 seconds), in window A

Paste each query, wait for the result, say one sentence, and move on.

**Query 1: the staff queue (a JOIN)**

```sql
SELECT t.id, t.group_name,
       s.code || CASE WHEN t.id < 10 THEN '0' || t.id ELSE t.id::text END AS label,
       s.name AS service, t.status,
       t.created_at < now() - (
           SELECT AVG(called_at - created_at) FROM tickets WHERE called_at IS NOT NULL
       ) AS waiting_long
FROM tickets t
JOIN services s ON s.id = t.service_id
WHERE t.room_id = (SELECT id FROM rooms ORDER BY id LIMIT 1)
  AND t.status = 'waiting'
ORDER BY t.created_at, t.id;
```

**Say:** "This is the staff queue. The JOIN brings each ticket's service name from the other table in a single query. The last column compares each ticket's waiting time with the average wait of everyone who was already called. `t` means this group has waited longer than average, which is the *Waiting long* flag."

**Query 2: the position in line (a window function)**

```sql
WITH line AS (
    SELECT id, group_name,
           ROW_NUMBER() OVER (PARTITION BY room_id ORDER BY created_at, id) AS position,
           COUNT(*)     OVER (PARTITION BY room_id)                         AS in_line
    FROM tickets
    WHERE status = 'waiting'
)
SELECT * FROM line ORDER BY position;
```

**Say:** "This numbers the waiting groups in the order they joined: number 1 of 4, 2 of 4, and so on. A window function looks at all the rows without collapsing them into one. I do not store the position, because it would be wrong as soon as someone leaves. The database counts it every time."

**Query 3: the daily summary (a report)**

```sql
WITH daily AS (
    SELECT (created_at AT TIME ZONE 'Asia/Manila')::date AS day,
           COUNT(*)                                     AS joined,
           COUNT(*) FILTER (WHERE status = 'served')    AS served,
           COUNT(*) FILTER (WHERE status = 'no-show')   AS no_show,
           COUNT(*) FILTER (WHERE status = 'left')      AS left_queue
    FROM tickets
    GROUP BY 1
)
SELECT day, joined, served, no_show, left_queue,
       ROUND(100.0 * served / joined, 1) AS served_pct
FROM daily
ORDER BY day DESC;
```

**Say:** "One row per day: how many joined, how many were served, no-shows, and how many left. `FILTER` counts only the tickets that match a status, and `100.0` makes sure the percentage is not rounded down to zero."

**Query 4: my persona's report, where do we lose groups? (GROUP BY and HAVING)**

```sql
SELECT s.name,
       COUNT(*) AS tickets,
       COUNT(*) FILTER (WHERE t.status = 'no-show') AS no_show,
       COUNT(*) FILTER (WHERE t.status = 'left')    AS left_queue,
       ROUND(100.0 * COUNT(*) FILTER (WHERE t.status IN ('no-show', 'left')) / COUNT(*), 1) AS lost_pct
FROM tickets t
JOIN services s ON s.id = t.service_id
WHERE t.created_at >= now() - INTERVAL '7 days'
GROUP BY s.name
HAVING COUNT(*) FILTER (WHERE t.status IN ('no-show', 'left')) > 0
ORDER BY lost_pct DESC, s.name;
```

**Say:** "Sir Bustos, my teacher persona, wants to know which services lose the most groups. `WHERE` filters tickets before they are grouped, and `HAVING` filters the groups afterwards, so a service that lost nobody is not listed."

**Query 5: the index is used**

```sql
SET enable_seqscan = off;
EXPLAIN SELECT id FROM tickets
WHERE room_id = (SELECT min(id) FROM rooms) AND status = 'waiting'
ORDER BY created_at, id LIMIT 4;
RESET enable_seqscan;
```

**Say:** "This is the query that finds the next groups to call. The plan says `Index Only Scan using ix_tickets_waiting` and there is no `Sort` step, because the index already lists the waiting tickets in order. With only ten tickets PostgreSQL would rather read the whole table, so I turned that off to show you the index. With 200,000 tickets it picks the index by itself, and my measured time went from TODO ms to TODO ms." *(fill in your numbers from `performance.md`)*

### 3:45 API (2 minutes 30 seconds), in window B (Postman), checking in window A

**Step 1: list (10 seconds).** Send `GET {{base_url}}/api/v1/tickets?status=waiting&limit=2`.
**Say:** "Status 200, a page of two tickets with `position` and `in_line`, and the total."

**Step 2: create (30 seconds).** Send **2. Tickets: join the queue (201)**.
**Say:** "Status 201 Created, and the `Location` header tells the client where the new ticket lives." Then in window A:

```sql
SELECT id, group_name, status FROM tickets WHERE group_name LIKE 'Postman%';
```

**Say:** "And there it is in the database."
*(If you want a name you control, send the raw body `{"group_name": "Demo Group", "topic": "Live demo", "service_id": 1}` and search for `Demo Group` instead.)*

**Step 3: a request that must fail (20 seconds).** Send **2f-a. Tickets: invalid values (422)**.
**Say:** "The JSON is valid but the values are wrong, so it is a 422, and the response names every bad field. The API never trusts the client."

**Step 4: Call Next while another request holds a lock (60 seconds).** This one shows the locking.

In window A, hold the oldest waiting ticket:

```sql
BEGIN;
SELECT id, group_name FROM tickets
WHERE room_id = (SELECT min(id) FROM rooms) AND status = 'waiting'
ORDER BY created_at, id LIMIT 1
FOR UPDATE;
```

**Say:** "Imagine a second teacher is in the middle of calling this group. I lock it." *(The result shows the oldest waiting group, GymSolutions.)*

In Postman, send **8. Rooms: call next (200)** (or `POST {{base_url}}/api/v1/rooms/{{room_id}}/call-next`).
**Say:** "My request did not wait and did not take the same group. It skipped the locked ticket and called the next one. That is `SKIP LOCKED`." *(The response shows the second group, Thrift&Trade, with status `called`.)*

Back in window A:

```sql
ROLLBACK;
```

Send **8f. Rooms: call next while one is called (409)**.
**Say:** "Now one ticket is already being called, so a second call returns 409 Conflict. Even if my code forgot to check, the database has the unique index that allows only one called ticket per room."

**Step 5: finish the call and check (20 seconds).** In Postman, send **8z. Cleanup: serve the ticket that was called (200)**. It sends `PATCH /api/v1/tickets/{{called_id}}` with `{"status": "served"}`, using the ticket that call-next saved. Then in window A:

```sql
SELECT status, count(*) FROM tickets GROUP BY status ORDER BY status;
```

**Say:** "Status 200, and the counts changed in the database."

**Step 6 (only if there is time): the test collection.** Open the Collection Runner and run the collection.
**Say:** "These are the tests: a success and a failure for every endpoint, 25 requests and all checks green." *(The run changes demo data, so do it last.)*

### 6:15 Code and concurrency (45 seconds), in window C

Show `call_next()` in `queries.py` and read the five key lines in your own words:

```python
stmt = (db.select(Ticket)
        .filter_by(room_id=room_id, status="waiting")
        .order_by(Ticket.created_at, Ticket.id)
        .limit(1)
        .with_for_update(skip_locked=True))
```

**Say:** "This picks the oldest waiting ticket of the room, and `with_for_update(skip_locked=True)` locks it, so a second request skips it. Then I set the status to `called`, record the time in `called_at`, and `commit()`, which releases the lock. If anything fails, everything is rolled back."

**If you have 10 seconds left:** show `NEXT` in `api.py`: "These are the only status changes the API allows, and anything else gives a 409."

---

## The code in plain words

**The journey of a request.** Postman sends an HTTP request. Flask finds the matching function in `api.py`. That function validates the data, uses SQLAlchemy (or SQL from `queries.py`) to talk to PostgreSQL, and returns JSON with a status code.

| File | What it does |
|---|---|
| `models.py` | Describes the three tables in Python (`Room`, `Service`, `Ticket`), including constraints and indexes. Migrations turn this into real tables |
| `queries.py` | All the hand-written SQL: the dashboard JOIN, the position, the reports and `call_next()` |
| `api.py` | The REST API under `/api/v1`: validation, the allowed status changes, and the JSON error format |
| `app.py` | The web pages and the glue: it connects the database and registers the API |

**`create_ticket()` in `api.py`, step by step**

1. `request.get_json(silent=True)` reads the body. If it is not a JSON object, return **400**.
2. `validate_ticket(data)` checks the group name, topic and service. Any problem returns **422** with a message for each field.
3. It finds the room, builds a `Ticket`, adds it and calls `commit()`.
4. If the database refuses it (the same group is already in line), `IntegrityError` is caught, the session is rolled back, and the answer is **409**.
5. Otherwise it returns the ticket as JSON with **201** and a `Location` header.

**`update_ticket()` in `api.py`.** `NEXT` is a dictionary of allowed changes: a waiting ticket can become called or left, and a called ticket can become served, no-show or left. Anything else returns **409**. If it becomes `called`, the code also stores `called_at`. If another ticket is already being called, the unique index makes the commit fail, and the API returns **409**.

**`queue_position()` in `queries.py`.** It runs the window-function SQL and returns `(position, in_line)`. `PARTITION BY room_id` means "count separately for each room".

---

## Words I must be able to explain

| Term | In one sentence, in ClassQ |
|---|---|
| **JOIN** | Combines rows of two tables, here each ticket with its service's name |
| **Window function** | Calculates something across rows (like a position number) without merging them |
| **CTE** (`WITH ...`) | A named temporary result that makes a query easier to read |
| **`FILTER`** | Counts only the rows that match, such as only the served tickets |
| **`HAVING`** | Filters groups after `GROUP BY`; `WHERE` filters rows before it |
| **Index** | A sorted shortcut so PostgreSQL does not read the whole table |
| **Partial index** | An index on only some rows, for example only the waiting tickets |
| **Transaction** | A set of changes that all succeed or all roll back together |
| **Row lock** (`FOR UPDATE`) | Stops two requests from changing the same ticket at once |
| **`SKIP LOCKED`** | Instead of waiting for a locked row, move on to the next one |
| **Constraint** | A rule the database enforces (NOT NULL, UNIQUE, CHECK, foreign key) |
| **`ON DELETE RESTRICT`** | You cannot delete a parent row that still has children |
| **Migration** | A versioned script that changes the database, with an undo (`downgrade`) |
| **400, 404, 409, 422** | Unreadable request, not found, conflicts with the current state, valid JSON with wrong values |

---

## If something goes wrong on stage

| Problem | Do this |
|---|---|
| Postman says "Could not get response" | Flask is not running: check window D, restart it, resend |
| A query shows no rows | The demo data was not loaded or was changed: reload it (before-my-turn step 2) |
| Call Next returns 409 immediately in the lock demo | A ticket is still `called` from earlier: `UPDATE tickets SET status = 'served' WHERE status = 'called';`, then repeat |
| Postman hangs on Call Next | Window A still holds a lock from an earlier attempt: type `ROLLBACK;` |
| psql output scrolls away | `\pset pager off`, or run the query again |
| Everything breaks | Say so, show your screenshots (psql results, Postman results, `EXPLAIN` before and after), and explain the code in VS Code |

## Fallback queries (if the professor says "query it live")

```sql
SELECT status, count(*) FROM tickets GROUP BY status;
SELECT id, group_name, status FROM tickets ORDER BY created_at, id;
SELECT s.name, count(*) FROM tickets t JOIN services s ON s.id = t.service_id GROUP BY s.name;
SELECT * FROM tickets WHERE status = 'waiting' ORDER BY created_at LIMIT 3;
```

## Final checklist

- [ ] Rehearsed twice with a timer, under 7 minutes
- [ ] Demo data reloaded, and a check shows `left 1`, `no-show 1`, `served 4`, `waiting 4`
- [ ] Windows A, B, C and D open, with fonts zoomed
- [ ] `TODO ms` numbers in Query 5 replaced with my real before and after times
- [ ] Screenshots saved as a backup
- [ ] I can explain every query and every status code above in my own words
