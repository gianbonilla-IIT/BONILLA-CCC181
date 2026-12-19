-- ===========================================================================
-- ClassQ Pure PostgreSQL Demo Queries
-- Replace placeholder IDs/values (e.g., 1, 10, 'https://...') before running.
-- ===========================================================================


-- ===========================================================================
-- AS STUDENT
-- ===========================================================================

-- Join the queue
INSERT INTO tickets (room_id, service_id, group_name, topic)
VALUES (1, 1, 'Team Alpha', 'Need help with database schema')
RETURNING id, room_id, service_id, group_name, topic, status, created_at;

-- Leave the queue (soft delete)
UPDATE tickets
SET status = 'left'
WHERE id = 10
  AND status IN ('waiting', 'called')
RETURNING id, status;

-- Join call (fetch meeting link for the ticket's room)
SELECT r.meeting_link, t.status
FROM tickets t
JOIN rooms r ON r.id = t.room_id
WHERE t.id = 10;


-- ===========================================================================
-- AS STAFF
-- ===========================================================================

-- Call next (row-locked, safe for concurrent staff)
BEGIN;

WITH next_ticket AS (
    SELECT id
    FROM tickets
    WHERE room_id = 1
      AND status = 'waiting'
    ORDER BY created_at, id
    FOR UPDATE SKIP LOCKED
    LIMIT 1
)
UPDATE tickets t
SET status = 'called',
    called_at = now()
FROM next_ticket
WHERE t.id = next_ticket.id
RETURNING t.*;

COMMIT;

-- Mark called ticket as no-show
UPDATE tickets
SET status = 'no-show'
WHERE id = 10
  AND status = 'called'
RETURNING id, status;

-- Mark called ticket as served
UPDATE tickets
SET status = 'served'
WHERE id = 10
  AND status = 'called'
RETURNING id, status;

-- Hard delete specific ticket
DELETE FROM tickets
WHERE id = 10
RETURNING id;

-- Call specific ticket
UPDATE tickets
SET status = 'called',
    called_at = now()
WHERE id = 10
  AND status = 'waiting'
RETURNING id, status, called_at;

-- Count how many in queue (waiting count for a room)
SELECT COUNT(*) AS waiting_count
FROM tickets
WHERE room_id = 1
  AND status = 'waiting';

-- Clear queue
DELETE FROM tickets
WHERE room_id = 1;

-- Change meeting link
UPDATE rooms
SET meeting_link = 'https://meet.google.com/new-link-here'
WHERE id = 1
RETURNING id, name, meeting_link;

-- Add service
INSERT INTO services (name, code)
VALUES ('Thesis Advising', 'TH')
RETURNING id, name, code, active;

-- Deactivate service
UPDATE services
SET active = false
WHERE id = 1
RETURNING id, name, active;

-- Activate service
UPDATE services
SET active = true
WHERE id = 1
RETURNING id, name, active;


-- ===========================================================================
-- REPORTS
-- ===========================================================================

-- Retrieve last 7 days report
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
LIMIT 7;

-- Retrieve today by service report
SELECT s.name,
       COUNT(t.id) AS tickets,
       AVG(t.called_at - t.created_at) AS avg_wait
FROM services s
LEFT JOIN tickets t
       ON t.service_id = s.id
      AND (t.created_at AT TIME ZONE 'Asia/Manila')::date
          = (now() AT TIME ZONE 'Asia/Manila')::date
GROUP BY s.name
ORDER BY tickets DESC, s.name;

-- Retrieve where do we lose groups report
SELECT s.name,
       COUNT(*)                                       AS tickets,
       COUNT(*) FILTER (WHERE t.status = 'no-show')   AS no_show,
       COUNT(*) FILTER (WHERE t.status = 'left')      AS left_queue,
       ROUND(100.0 * COUNT(*) FILTER (WHERE t.status IN ('no-show', 'left'))
             / COUNT(*), 1)                           AS lost_pct
FROM tickets t
JOIN services s ON s.id = t.service_id
WHERE t.created_at >= now() - INTERVAL '7 days'
GROUP BY s.name
HAVING COUNT(*) FILTER (WHERE t.status IN ('no-show', 'left')) > 0
ORDER BY lost_pct DESC, s.name;


-- Check the waiting queue for a specific room
SELECT id, room_id, group_name, status, created_at
FROM tickets
WHERE room_id = 1
  AND status = 'waiting'
ORDER BY created_at, id;


-- Bumping a ticket to the top of its room
BEGIN;

WITH target AS (
    SELECT id, room_id
    FROM tickets
    WHERE id = 42
      AND status = 'waiting'
),
earliest AS (
    SELECT COALESCE(MIN(t.created_at), now()) AS min_ts
    FROM tickets t
    JOIN target tg ON t.room_id = tg.room_id
    WHERE t.status = 'waiting'
      AND t.id <> tg.id
)
UPDATE tickets t
SET created_at = (SELECT min_ts FROM earliest) - INTERVAL '1 millisecond'
FROM target tg
WHERE t.id = tg.id
RETURNING t.id, t.room_id, t.group_name, t.status, t.created_at;

COMMIT;
