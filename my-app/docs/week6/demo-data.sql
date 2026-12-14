DELETE FROM tickets;

INSERT INTO tickets (room_id, service_id, group_name, topic, status, created_at, called_at)
SELECT (SELECT id FROM rooms ORDER BY id LIMIT 1), s.id, v.name, v.topic, v.status,
       now() - v.joined, CASE WHEN v.wait IS NOT NULL THEN now() - v.joined + v.wait END
FROM (VALUES
  ('Sherlock',        'PD', 'Minimizing Traffic by Utilizing Contemporary Solutions', 'served',  INTERVAL '2 days 3 hours', INTERVAL '12 minutes'),
  ('8Eyes',           'PD', 'Utilizing Open-Source Fly Brain to Beat Simple Video Games', 'no-show', INTERVAL '2 days 2 hours', INTERVAL '20 minutes'),
  ('Media Minds',     'LC', 'Analyzing the Impact of Social Media on Student Performance', 'served',  INTERVAL '1 day 4 hours', INTERVAL '8 minutes'),
  ('Tech Innovators', 'PD', 'Exploring the Potential of Quantum Computing in Data Analysis', 'served',  INTERVAL '1 day 3 hours', INTERVAL '15 minutes'),
  ('Index',           'LC', 'Developing a Mobile App for Efficient Campus Navigation', 'left',    INTERVAL '1 day 2 hours', NULL),
  ('LightLLC',        'PD', 'Investigating Light-Based Communication for High-Speed Data Transfer', 'served',  INTERVAL '3 hours', INTERVAL '10 minutes'),
  ('GymSolutions',    'LC', 'Designing a Smart Fitness App to Optimize Workout Routines', 'waiting', INTERVAL '50 minutes', NULL),
  ('Thrift&Trade',    'PD', 'Creating a Sustainable E-commerce Platform for Second-Hand Goods', 'waiting', INTERVAL '40 minutes', NULL),
  ('Campus Nav',      'GR', 'Checking My Grade and Requirement Status', 'waiting', INTERVAL '30 minutes', NULL),
  ('Quantum Crew',    'PD', 'Defending Our Capstone Proposal', 'waiting', INTERVAL '10 minutes', NULL)
) AS v(name, code, topic, status, joined, wait)
JOIN services s ON s.code = v.code
ORDER BY v.joined DESC;