# ClassQ concurrency (Week 6)

## The two-terminal test

Both terminals use `docker compose exec db psql -U classq`. First make sure at least three tickets are waiting. The query is the one *Call Next* runs, written as plain SQL:

```sql
SELECT id, group_name FROM tickets
WHERE room_id = 1 AND status = 'waiting'
ORDER BY created_at, id LIMIT 1
```

### With `FOR UPDATE`

| Step | Terminal 1 | Terminal 2 |
| --- | --- | --- |
| 1 | `BEGIN;` then the query with `FOR UPDATE;` (returns a ticket and holds its lock) | |
| 2 | | `BEGIN;` then the same query with `FOR UPDATE;` |
| 3 | | **Waits** (no output yet) |
| 4 | `COMMIT;` | Gets its result as soon as Terminal 1 commits |

**What happened:** 
![T1 holds Lock 1, T2 hangs](screenshots\concurrency-1-1.png)
![T2 gets its result after T1's COMMIT, with Time](screenshots\concurrency-1-2.png)

### With `FOR UPDATE SKIP LOCKED`

| Step | Terminal 1 | Terminal 2 |
| --- | --- | --- |
| 1 | `BEGIN;` then the query with `FOR UPDATE;` | |
| 2 | | `BEGIN;` then the same query with `FOR UPDATE SKIP LOCKED;` |
| 3 | | Returns immediately with the **next** waiting ticket |
| 4 | `ROLLBACK;` | `ROLLBACK;` |

**What happened:**
![T1 holds Lock 1, T2 returns Lock 2 at once](screenshots\concurrency-2.png)

**What to notice:** with a plain `FOR UPDATE` the second request waits for the first. With `SKIP LOCKED` it does not wait: it skips the row Terminal 1 holds and takes the next one, so two staff never get the same ticket.

## The race in my own setting

**The race:** Sir Bustos presses *Call Next* on his laptop while a teaching assistant presses it on a second screen at the same moment. Without protection, both requests read "the oldest waiting ticket" before either writes, so **both call the same group**, or two different groups are told "it's your turn" for a single call.

**How ClassQ prevents it, with two layers:**

1. **A row lock.** `call_next()` in `queries.py` selects the ticket with `FOR UPDATE SKIP LOCKED`, so a ticket being called by one request is invisible to the other. Two requests can never pick the same ticket.
2. **A UNIQUE constraint.** My Week 4 migration added the partial unique index `ux_tickets_one_called_per_room`, which allows at most one `called` ticket per room. If the second request still tries to call a different ticket, PostgreSQL rejects it, Flask rolls back, and staff see "Serve or mark the current ticket first." This also covers a second staff member calling a ticket **through the API** at the same moment.

The row lock protects *which ticket* is picked. The unique index protects the rule *only one call at a time*, even if some code forgets to lock. Both are needed.

A second race with the same shape is joining: a double tap on *Enter Queue* can create two tickets for one group. That is stopped by the partial unique index `ux_tickets_active_group_name`, not by a lock.
