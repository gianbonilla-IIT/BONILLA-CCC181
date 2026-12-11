# ClassQ: Week 6 report

## 1. Title details

| | |
| --- | --- |
| **App** | ClassQ |
| **Setting** | Academic defenses and 1-on-1 instructor consultations in schools |
| **Name** | Bonilla, Gian Christian |
| **Student ID** | 2024-0408 |
| **Section** | CS3A |
| **Date** | 2026-12-11 |
| **Pull request** | [\[GitHub Pull Request Link Here\]](https://github.com/gianbonilla-IIT/BONILLA-CCC181/pull/7) |

---

## 2. Plan

I planned seven questions the app must answer and nine API endpoints before writing code: [`docs/week6/plan.md`](plan.md). The API is documented endpoint by endpoint in [`docs/api.md`](../api.md). This week adds two requirements to `docs/requirements.md`: **FR-12** (reports) and **FR-13** (REST API).

---

## 3. Queries

All queries are in `queries.py`, with the full SQL in [`queries.md`](queries.md).

| Query | Requirement | Where it appears | Screenshot |
| --- | --- | --- | --- |
| **Join:** the staff dashboard, tickets joined to services in one query | FR-04 | `/staff` | ![Dashboard](screenshots/queries-dashboard.png) |
| **Window function:** `ROW_NUMBER() OVER (PARTITION BY room_id ORDER BY created_at, id)` and `COUNT(*) OVER (...)` | FR-03 | My place: *You are number 3 of 5 in line* | ![My place](screenshots/queries-myplace.png) |
| **Report 1:** the daily summary, `COUNT(*) FILTER (...)` inside a CTE | FR-12 | `/staff/reports` | ![Reports](screenshots/queries-report-1.png) |
| **Report 2:** services today, `LEFT JOIN` with the date test in `ON` | FR-12 | `/staff/reports` | ![Reports](screenshots/queries-report-2.png) |
| **Subquery:** tickets that waited longer than the average wait (*Waiting long*) | FR-04 | `/staff`, status column | ![Waiting long](screenshots/queries-waitinglong.png) |
| **My persona's report:** which services lose the most groups (`GROUP BY` and `HAVING`) | FR-12 | `/staff/reports`, *Where do we lose groups?* | ![Where we lose groups](screenshots/queries-report-3.png) |

The SQL for the join, the window function and my persona's report:

```sql
SELECT t.id, t.group_name, t.topic, s.name AS service, s.code AS service_code,
       t.status, t.created_at,
       t.created_at < now() - (SELECT AVG(called_at - created_at) FROM tickets
                               WHERE called_at IS NOT NULL) AS waiting_long
FROM tickets t
JOIN services s ON s.id = t.service_id
WHERE t.room_id = :room_id
  AND (CAST(:service_id AS integer) IS NULL OR t.service_id = :service_id)
ORDER BY t.created_at, t.id
```

```sql
WITH line AS (
    SELECT id,
           ROW_NUMBER() OVER (PARTITION BY room_id ORDER BY created_at, id) AS position,
           COUNT(*)     OVER (PARTITION BY room_id)                         AS in_line
    FROM tickets WHERE status = 'waiting'
)
SELECT position, in_line FROM line WHERE id = :ticket_id
```

```sql
SELECT s.name, COUNT(*) AS tickets,
       COUNT(*) FILTER (WHERE t.status = 'no-show') AS no_show,
       COUNT(*) FILTER (WHERE t.status = 'left')    AS left_queue,
       ROUND(100.0 * COUNT(*) FILTER (WHERE t.status IN ('no-show', 'left')) / COUNT(*), 1) AS lost_pct
FROM tickets t JOIN services s ON s.id = t.service_id
WHERE t.created_at >= now() - INTERVAL '7 days'
GROUP BY s.name
HAVING COUNT(*) FILTER (WHERE t.status IN ('no-show', 'left')) > 0
ORDER BY lost_pct DESC, s.name
```

**Why this persona report:** Sir Bustos wants to know which services lose the most groups, either because a group did not show up or because it left, so he can change how he runs them.

---

## 4. Correctness

I checked the reports and the position against a small dataset that I counted by hand (steps in [`queries.md`](queries.md)):

| What | Expected | Actual |
| --- | --- | --- |
| Joined / served / no-show / left today | 5 / 2 / 1 / 1 | 5 / 2 / 1 / 1 |
| Served % today | 40.0% | 40.0% |
| Grade & Requirement Inquiry (no tickets) | listed, with 0 tickets | listed, with 0 tickets |
| Where we lose groups | only Lab Consultation: 2 tickets, 1 no-show, 1 left, 100.0% | only Lab Consultation: 2 tickets, 1 no-show, 1 left, 100.0% |
| Charlie's position before anyone is called | number 3 of 5 | number 3 of 5 |

---

## 5. Concurrency

![T1 holds Lock 1, T2 hangs](screenshots\concurrency-1-1.png)
![T2 gets its result after T1's COMMIT, with Time](screenshots\concurrency-1-2.png)
![T1 holds Lock 1, T2 returns Lock 2 at once](screenshots\concurrency-2.png)

I ran the two-terminal test from [`concurrency.md`](concurrency.md). With a plain `FOR UPDATE`, the second terminal waited until the first one committed. With `FOR UPDATE SKIP LOCKED`, it returned the next ticket immediately.

**The race in my setting:** two staff members press *Call Next* at the same moment and both call the same group. *Call Next* is protected twice: by the row lock in `call_next()`, which stops the same ticket being picked twice, and by the unique index `ux_tickets_one_called_per_room`, which makes the database refuse a second called ticket in the same room.

---

## 6. Performance

| | Plan | Execution time |
| --- | --- | --- |
| Before | `Bitmap Heap Scan` (via `ux_tickets_active_group_name`) and `Sort` (top-N heapsort of 19,883 rows) | 8.620 ms |
| After | `Index Only Scan using ix_tickets_waiting` (0 heap fetches, reading 4 rows) | 0.051 ms |

**What changed:** Adding `ix_tickets_waiting` reduced query execution time from 8.620 ms to 0.051 ms by eliminating both the heap scan and the in-memory sort. My Week 4 index on active group names already helped find the room's tickets, so the "before" plan was not a `Seq Scan`, but it still had to sort about 20,000 tickets. The new partial index `ix_tickets_waiting` lists them in the right order, so PostgreSQL reads only the first four. I added three indexes, each for a query I really run: the waiting line, the service foreign key and the reports. I then rebuilt the database from my migrations to remove the practice data.

---

## 7. API

Documentation: [`docs/api.md`](../api.md).

| Method and path | Purpose | Success | Errors |
| --- | --- | --- | --- |
| `GET /api/v1/services` | List active services | 200 | |
| `GET /api/v1/tickets` | List tickets, filtered and paged | 200 | 400 |
| `POST /api/v1/tickets` | Join the queue | 201 | 400, 409, 422 |
| `GET /api/v1/tickets/{id}` | One ticket with its position | 200 | 404 |
| `PATCH /api/v1/tickets/{id}` | Change status | 200 | 404, 409, 422 |
| `DELETE /api/v1/tickets/{id}` | Remove a ticket | 204 | 404 |
| `GET /api/v1/rooms` | List rooms and meeting links | 200 | |
| `PATCH /api/v1/rooms/{id}` | Change the meeting link | 200 | 404, 422 |
| `POST /api/v1/rooms/{id}/call-next` | Call the oldest waiting ticket | 200 | 404, 409 |

![A success response](screenshots/api-success.png)
![An error response](screenshots/api-error.png)

---

## 8. Tests

The Postman collection ([`classq.postman_collection.json`](classq.postman_collection.json)) has a success request and a failure request for every endpoint, and runs as a story: create, read, call, serve, delete, then check the 404.

![Collection Runner results](screenshots/postman-results.png)

---

## 9. Reflection

- **Hardest:** The hardest part for this week was learning API development and testing via the use of Postman. This field is a first for me, and I thank online resources for providing me valuable information to help me understand it clearly. Moreover, relearning SQL and its syntax was also a challenge.
- **What I would change in my API before the Flutter app starts using it:** Staff actions (`PATCH`, `DELETE`, `call-next`) are currently open to anyone, so I would separate student and staff endpoints and protect the staff ones.
---

## 10. Declaration

I used **Claude (Anthropic)** as an assistant for this activity. It helped me adapt the Week 6 instructions to my schema, write and test the SQL queries, the locking query, the migrations, the API and the Postman collection, and draft the documents and this report. I reviewed and ran the work myself, and I can explain every query, index and endpoint in my submission. No other outside sources were used apart from the course materials and the PostgreSQL, SQLAlchemy, Flask and Postman documentation.
