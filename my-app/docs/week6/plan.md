# ClassQ Week 6 plan: queries and API

Requirement IDs refer to [`docs/requirements.md`](../requirements.md). **FR-12** (reports) and **FR-13** (REST API) are new this week and are added to that file. FR-11 (ticket labels) was added after my Week 4 schema review.

## 1a. The questions ClassQ asks

| Question | Who asks | Requirement | Kind of query |
| --- | --- | --- | --- |
| Who is in the queue, with their group name, topic and service? | Staff (persona: Sir Bustos) | FR-04 | JOIN of `tickets` and `services` |
| What number am I, out of how many in line? | Person waiting (Marcus) | FR-03 | Window function (`ROW_NUMBER`, `COUNT OVER`) |
| How many groups joined, were served, did not show up or left, each day? | Staff | FR-12 | Aggregate with `FILTER`, in a CTE |
| Which services had tickets today, including ones with none, and how long did people wait? | Staff | FR-12 | `LEFT JOIN` with `GROUP BY` |
| Who has waited longer than the average wait? | Staff | FR-04 | Scalar subquery |
| **Persona report:** which services lose the most groups (no-show or left) in the last 7 days? | Staff (Sir Bustos) | FR-12 | `JOIN`, `GROUP BY`, `HAVING` |
| Who is called next, and what if two staff press *Call Next* at the same moment? | Staff | FR-04 | Transaction with `FOR UPDATE SKIP LOCKED` |

## 1b. The API endpoints

| Method and path | Purpose | Success | Errors | Requirement |
| --- | --- | --- | --- | --- |
| `GET /api/v1/services` | List active services | 200 | | FR-02 |
| `GET /api/v1/tickets?status=waiting` | List tickets, filtered and paged | 200 | 400 | FR-04 |
| `POST /api/v1/tickets` | Join the queue | 201 | 400, 409, 422 | FR-02, FR-13 |
| `GET /api/v1/tickets/{id}` | One ticket with its position in line | 200 | 404 | FR-03 |
| `PATCH /api/v1/tickets/{id}` | Change status (call, serve, no-show, leave) | 200 | 404, 409, 422 | FR-04, FR-06 |
| `DELETE /api/v1/tickets/{id}` | Remove a mistaken ticket | 204 | 404 | FR-10 |
| `GET /api/v1/rooms` | List queue rooms with their meeting link (**my setting's own resource**) | 200 | | FR-01 |
| `PATCH /api/v1/rooms/{id}` | Change the meeting link students are sent to | 200 | 404, 422 | FR-01 |
| `POST /api/v1/rooms/{id}/call-next` | Call the oldest waiting ticket in the room | 200 | 404, 409 | FR-04 |

Notes on how ClassQ differs from the example table: a queue room is shared by every service (one teacher, one call at a time), so *call next* belongs to a **room**, not to a service, and a ticket has no email or user because ClassQ has no accounts.
