# ClassQ queries (Week 6)

All SQL is in [`queries.py`](../../queries.py), written with `text()` and named parameters. No SQL is built from user input.

## Part 2: the staff dashboard in one query

**Requirement:** FR-04 · **Used by:** `/staff`

ClassQ has only three tables and no `users` table, so the dashboard joins `tickets` with `services` (the room is filtered with `WHERE`).

```sql
SELECT t.id, t.group_name, t.topic,
       s.name AS service, s.code AS service_code,
       t.status, t.created_at,
       t.created_at < now() - (
           SELECT AVG(called_at - created_at) FROM tickets WHERE called_at IS NOT NULL
       ) AS waiting_long
FROM tickets t
JOIN services s ON s.id = t.service_id
WHERE t.room_id = :room_id
  AND (CAST(:service_id AS integer) IS NULL OR t.service_id = :service_id)
ORDER BY t.created_at, t.id
```

**How many SELECT statements does the dashboard run?** I counted them with 20 tickets and 3 services:

| Way of loading | SELECT statements |
| --- | --- |
| Lazy loading (`ticket.service` read inside the loop) | 4 (1 for the tickets, then 1 for each different service) |
| `joinedload(Ticket.service)` (my Week 4 version) | 1 |
| The explicit JOIN above | 1 |

Because SQLAlchemy remembers each service it already loaded, my "N+1" is limited to the number of services, not the number of tickets. The explicit JOIN also lets me add computed columns, such as `waiting_long`.

## Part 3: position in line (window function)

**Requirement:** FR-03 · **Used by:** My place and `GET /api/v1/tickets/{id}`

```sql
WITH line AS (
    SELECT id,
           ROW_NUMBER() OVER (PARTITION BY room_id ORDER BY created_at, id) AS position,
           COUNT(*)     OVER (PARTITION BY room_id)                         AS in_line
    FROM tickets
    WHERE status = 'waiting'
)
SELECT position, in_line FROM line WHERE id = :ticket_id
```

The filter on `id` has to happen **outside** the CTE: if it were inside, there would be one row and every ticket would be number 1 of 1. `id` is the tiebreaker in `ORDER BY`, so two tickets that joined at the same instant never swap places. The line is per **room** (not per service), because ClassQ calls one group at a time for all services.

## Part 4: reports

**Requirement:** FR-12 · **Used by:** `/staff/reports`

**Daily summary** (aggregate with `FILTER`, in a CTE):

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
ORDER BY day DESC
LIMIT 7
```

`100.0 *` avoids integer division (`55 / 64` would give `0`). Days are in Philippine time, so a group that joins at 7 AM is counted on the right day.

**Services today** (`LEFT JOIN` with the date test in `ON`, so services with no tickets still appear):

```sql
SELECT s.name,
       COUNT(t.id) AS tickets,
       AVG(t.called_at - t.created_at) AS avg_wait
FROM services s
LEFT JOIN tickets t
       ON t.service_id = s.id
      AND (t.created_at AT TIME ZONE 'Asia/Manila')::date = (now() AT TIME ZONE 'Asia/Manila')::date
GROUP BY s.name
ORDER BY tickets DESC, s.name
```

**Who has waited longer than average** (scalar subquery): the `waiting_long` column in the dashboard query above. The dashboard shows a *Waiting long* badge when a ticket is still waiting and `waiting_long` is true. Tickets called before this week have no `called_at`, so they are left out of the average.

**My persona's report: where do we lose groups?** Sir Bustos wants to know which services lose the most groups.

```sql
SELECT s.name,
       COUNT(*)                                     AS tickets,
       COUNT(*) FILTER (WHERE t.status = 'no-show') AS no_show,
       COUNT(*) FILTER (WHERE t.status = 'left')    AS left_queue,
       ROUND(100.0 * COUNT(*) FILTER (WHERE t.status IN ('no-show', 'left')) / COUNT(*), 1) AS lost_pct
FROM tickets t
JOIN services s ON s.id = t.service_id
WHERE t.created_at >= now() - INTERVAL '7 days'
GROUP BY s.name
HAVING COUNT(*) FILTER (WHERE t.status IN ('no-show', 'left')) > 0
ORDER BY lost_pct DESC, s.name
```

`WHERE` filters tickets before they are grouped, and `HAVING` filters the groups afterwards, so services that lost nobody are not listed.

## Part 4e: correctness check (expected versus actual)

I tested the reports with a small dataset I could count by hand. Start from an empty `tickets` table (for example with *Clear Queue*), then:

1. Join five groups: **Alpha** (Project Defense), **Bravo** (Lab Consultation), **Charlie** (Project Defense), **Delta** (Lab Consultation), **Echo** (Project Defense).
2. Call Next, then **Serve** Alpha. Call Next, then **No-show** Bravo. Call Next, then **Serve** Charlie.
3. Delta presses **Leave Queue**. Echo keeps waiting.

| What | Expected (counted by hand) | Actual |
| --- | --- | --- |
| Daily summary, today: joined | 5 | 5 |
| Daily summary, today: served | 2 | 2 |
| Daily summary, today: no-show | 1 | 1 |
| Daily summary, today: left | 1 | 1 |
| Daily summary, today: served % | 40.0% (2 of 5) | 40.0% |
| Today by service: Project Defense | 3 tickets | 3 |
| Today by service: Lab Consultation | 2 tickets | 2 |
| Today by service: Grade & Requirement Inquiry | 0 tickets, listed anyway (`LEFT JOIN`) | - |
| Where we lose groups | only Lab Consultation: 2 tickets, 1 no-show, 1 left, 100.0%. Project Defense is **not** listed (`HAVING`) | only Lab Consultation: 2 tickets, 1 no-show, 1 left, 100.0%. |
| Charlie's position on My place, before anyone is called | number 3 of 5 in line | number 3 of 5 in line |
| Echo's position on My place, before anyone is called | number 5 of 5 in line | number 5 of 5 in line |

