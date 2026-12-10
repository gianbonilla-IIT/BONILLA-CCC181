# ClassQ performance (Week 6)

## The query I measured

The query ClassQ runs most is the **upcoming line**: the first few tickets still waiting in the room, oldest first. It runs every time someone opens or refreshes My place (every 5 seconds per open tab):

```sql
EXPLAIN ANALYZE
SELECT id FROM tickets
WHERE room_id = (SELECT min(id) FROM rooms) AND status = 'waiting'
ORDER BY created_at, id
LIMIT 4;
```

## The test data (development database only)

```sql
INSERT INTO tickets (room_id, service_id, group_name, topic, status, created_at)
SELECT r.id,
       s.ids[1 + floor(random() * array_length(s.ids, 1))::int],
       'Test ' || n,
       'Practice topic ' || n,
       (ARRAY['waiting', 'served', 'served', 'served', 'served', 'served',
              'served', 'no-show', 'left', 'left'])[1 + floor(random() * 10)::int],
       now() - random() * INTERVAL '90 days'
FROM generate_series(1, 200000) AS n,
     (SELECT id FROM rooms ORDER BY id LIMIT 1) AS r,
     (SELECT array_agg(id) AS ids FROM services) AS s;

ANALYZE tickets;
```

ClassQ has no `users` table, so the tickets get a unique group name (`Test 1`, `Test 2`, ...). That also keeps my partial unique index on active group names happy.

## Before

### Query Plan Output
```text
QUERY PLAN                    
-----------------------------------------------------------------------------------------------------------------------------------------------------------
 Limit  (cost=3505.79..3505.80 rows=4 width=12) (actual time=8.592..8.595 rows=4 loops=1)
   InitPlan 2
     ->  Result  (cost=0.59..0.60 rows=1 width=4) (actual time=0.012..0.013 rows=1 loops=1)
           InitPlan 1
             ->  Limit  (cost=0.14..0.59 rows=1 width=4) (actual time=0.010..0.011 rows=1 loops=1)
                   ->  Index Only Scan using rooms_pkey on rooms  (cost=0.14..49.79 rows=110 width=4) (actual time=0.010..0.010 rows=1 loops=1)
                         Heap Fetches: 1
   ->  Sort  (cost=3505.18..3556.50 rows=20527 width=12) (actual time=8.591..8.592 rows=4 loops=1)
         Sort Key: tickets.created_at, tickets.id
         Sort Method: top-N heapsort  Memory: 25kB
         ->  Bitmap Heap Scan on tickets  (cost=619.37..3197.28 rows=20527 width=12) (actual time=1.199..6.783 rows=19883 loops=1)
               Recheck Cond: ((room_id = (InitPlan 2).col1) AND ((status)::text = ANY ('{waiting,called}'::text[])))
               Filter: ((status)::text = 'waiting'::text)
               Heap Blocks: exact=2270
               ->  Bitmap Index Scan on ux_tickets_active_group_name  (cost=0.00..614.24 rows=20527 width=0) (actual time=0.979..0.979 rows=19886 loops=1)
                     Index Cond: (room_id = (InitPlan 2).col1)
 Planning Time: 0.145 ms
 Execution Time: 8.620 ms
(18 rows)
```

### Key Observations

* **Scan Type & Row Count:** Uses a `Bitmap Heap Scan on tickets` (backed by a `Bitmap Index Scan` on `ux_tickets_active_group_name`). It reads `2,270` heap blocks and filters down to **19,883 rows** (matching the ~20,000 rows expected).
* **Sort Operation:** Executes an explicit `Sort` step (`Sort Key: tickets.created_at, tickets.id`, `Sort Method: top-N heapsort`, `Memory: 25kB`), sorting all 19,883 waiting rows in memory just to return the top 4 results.
* **Execution Time:** **8.620 ms** total execution time (`0.145 ms` planning time).

**It did not say `Seq Scan`.** My Week 4 partial unique index `ux_tickets_active_group_name` already starts with `room_id` and covers waiting and called tickets, so PostgreSQL used it to find the rows. It helps find the room's tickets, but it is built on the group name, not on the order I need, so the 20,000 rows still have to be sorted.

## The indexes (migration `add ticket indexes`)

| Index | For which query | Why this shape |
| --- | --- | --- |
| `ix_tickets_waiting` on `(room_id, created_at, id)` **WHERE status = 'waiting'** | The upcoming line, call next, and the position in line | **Partial** (only waiting rows, so it stays small) and **composite** (equality column first, then the exact sort order, so no sort is needed) |
| `ix_tickets_service_id` on `(service_id)` | Joining tickets to services, and the service filter | Foreign keys are not indexed automatically |
| `ix_tickets_created_at` on `(created_at)` | The reports (daily summary, today, last 7 days) | A range or grouping on a date |

## After

### Query Plan Output

```
 QUERY PLAN                         
------------------------------------------------------------------------------------------------------------------------------------------------
 Limit  (cost=0.89..1.04 rows=4 width=12) (actual time=0.030..0.032 rows=4 loops=1)
   InitPlan 2
     ->  Result  (cost=0.59..0.60 rows=1 width=4) (actual time=0.010..0.010 rows=1 loops=1)
           InitPlan 1
             ->  Limit  (cost=0.14..0.59 rows=1 width=4) (actual time=0.008..0.009 rows=1 loops=1)
                   ->  Index Only Scan using rooms_pkey on rooms  (cost=0.14..49.79 rows=110 width=4) (actual time=0.008..0.009 rows=1 loops=1)
                         Heap Fetches: 1
   ->  Index Only Scan using ix_tickets_waiting on tickets  (cost=0.29..762.46 rows=20367 width=12) (actual time=0.030..0.030 rows=4 loops=1)
         Index Cond: (room_id = (InitPlan 2).col1)
         Heap Fetches: 0
 Planning Time: 0.161 ms
 Execution Time: 0.051 ms
(12 rows)
```

### Key Observations

* **Scan Type & Row Count:** Switched to an `Index Only Scan using ix_tickets_waiting on tickets` with `Heap Fetches: 0`. Instead of scanning 2,270 heap blocks and 19,883 rows, PostgreSQL reads only **4 rows** directly from the partial index without touching the main table heap at all.
* **No Sort Operation:** The explicit `Sort` node is completely gone. Because `ix_tickets_waiting` already stores waiting tickets ordered by `(room_id, created_at, id)`, PostgreSQL simply grabs the first 4 entries in order and stops at `Limit`.
* **Execution Time:** **0.051 ms** total execution time (`0.161 ms` planning time)—roughly **169x faster** than the 8.620 ms baseline.

## Comparison

Before, PostgreSQL found about 20,000 waiting tickets through the group-name index, sorted all of them, and kept the first 4, in 8.620 ms. After, the `ix_tickets_waiting` index already lists the waiting tickets in the right order, so PostgreSQL reads only the first 4 entries, in 0.051 ms. The index changed the work from "read and sort every waiting ticket" to "read four".

Indexes are not free: each one takes disk space and makes every `INSERT` and `UPDATE` a little slower. That is why I added three for queries I really run, and not one for every column.

## Reset

The practice rows were removed by rebuilding the database from my migrations:

```
docker compose down -v
docker compose up -d
flask --app app db upgrade
flask --app app seed
```
