SET search_path TO gis, public;

WITH crew_load AS (SELECT crew_id, count(*)/8.0 AS py FROM logging_run GROUP BY 1),
tool_load AS (SELECT tool_id, count(*)/8.0 AS py FROM logging_run GROUP BY 1),
ctr_share AS (
    SELECT cr.contractor_id, 100.0*count(*)/(SELECT count(*) FROM logging_run) AS pct
    FROM logging_run r JOIN crew cr ON cr.crew_id = r.crew_id GROUP BY 1),
rehire AS (
    SELECT s.act_ctr FROM (
        SELECT o.order_id, min(cr.contractor_id) AS act_ctr, o.planned_contractor_id AS plan_ctr
        FROM work_order o
        JOIN logging_run r ON r.order_id = o.order_id
        JOIN crew cr ON cr.crew_id = r.crew_id
        GROUP BY o.order_id, o.planned_contractor_id) s
    WHERE s.act_ctr <> s.plan_ctr GROUP BY 1),
multi AS (SELECT order_id FROM logging_run GROUP BY 1 HAVING count(DISTINCT crew_id) > 1),
viol AS (
    SELECT (SELECT count(*) FROM logging_run r
              JOIN crew c ON c.crew_id=r.crew_id JOIN logging_tool t ON t.tool_id=r.tool_id
            WHERE t.contractor_id <> c.contractor_id)
         + (SELECT count(*) FROM run_curve rc JOIN logging_run r ON r.run_id=rc.run_id
            WHERE rc.depth_from_m < r.depth_from_m OR rc.depth_to_m > r.depth_to_m)
         + (SELECT count(*) FROM run_curve rc JOIN logging_run r ON r.run_id=rc.run_id
              JOIN logging_method m ON m.method_id=rc.method_id
            WHERE r.hole_condition='Обсаженный' AND m.applicable_hole='Открытый ствол') AS n)
SELECT 'runs >= 20000' AS check, (SELECT count(*) FROM logging_run)::text AS actual,
       CASE WHEN (SELECT count(*) FROM logging_run) >= 20000 THEN 'PASS' ELSE 'FAIL' END AS verdict
UNION ALL SELECT 'curves >= 80000', (SELECT count(*) FROM run_curve)::text,
       CASE WHEN (SELECT count(*) FROM run_curve) >= 80000 THEN 'PASS' ELSE 'FAIL' END
UNION ALL SELECT 'max crew runs/year <= 250', round((SELECT max(py) FROM crew_load))::text,
       CASE WHEN (SELECT max(py) FROM crew_load) <= 250 THEN 'PASS' ELSE 'FAIL' END
UNION ALL SELECT 'max tool runs/year <= 200', round((SELECT max(py) FROM tool_load))::text,
       CASE WHEN (SELECT max(py) FROM tool_load) <= 200 THEN 'PASS' ELSE 'FAIL' END
UNION ALL SELECT 'max contractor share <= 25%', round((SELECT max(pct) FROM ctr_share),1)::text,
       CASE WHEN (SELECT max(pct) FROM ctr_share) <= 25 THEN 'PASS' ELSE 'FAIL' END
UNION ALL SELECT 'rehire targets >= 4', (SELECT count(*) FROM rehire)::text,
       CASE WHEN (SELECT count(*) FROM rehire) >= 4 THEN 'PASS' ELSE 'FAIL' END
UNION ALL SELECT 'orders with >1 crew = 0', (SELECT count(*) FROM multi)::text,
       CASE WHEN (SELECT count(*) FROM multi) = 0 THEN 'PASS' ELSE 'FAIL' END
UNION ALL SELECT 'domain violations = 0', (SELECT n FROM viol)::text,
       CASE WHEN (SELECT n FROM viol) = 0 THEN 'PASS' ELSE 'FAIL' END
UNION ALL SELECT 'WIP runs 10..40', (SELECT count(*) FROM logging_run WHERE run_status='В работе')::text,
       CASE WHEN (SELECT count(*) FROM logging_run WHERE run_status='В работе') BETWEEN 10 AND 40 THEN 'PASS' ELSE 'FAIL' END
UNION ALL SELECT 'chronology corr >= 0.99',
       round((SELECT corr(run_id::float8, extract(epoch from started_at)::float8) FROM logging_run)::numeric,4)::text,
       CASE WHEN (SELECT corr(run_id::float8, extract(epoch from started_at)::float8) FROM logging_run) >= 0.99 THEN 'PASS' ELSE 'FAIL' END
UNION ALL SELECT 'complex tools >= active crews',
       (SELECT count(*) FROM (
            SELECT c.contractor_id
            FROM contractor c
            JOIN crew cr ON cr.contractor_id = c.contractor_id AND cr.is_active
            LEFT JOIN logging_tool t ON t.contractor_id = c.contractor_id
                 AND t.tool_kind = 'Комплексный' AND t.tool_status = 'В работе'
            GROUP BY c.contractor_id
            HAVING count(DISTINCT t.tool_id) < count(DISTINCT cr.crew_id)) s)::text,
       CASE WHEN (SELECT count(*) FROM (
            SELECT c.contractor_id
            FROM contractor c
            JOIN crew cr ON cr.contractor_id = c.contractor_id AND cr.is_active
            LEFT JOIN logging_tool t ON t.contractor_id = c.contractor_id
                 AND t.tool_kind = 'Комплексный' AND t.tool_status = 'В работе'
            GROUP BY c.contractor_id
            HAVING count(DISTINCT t.tool_id) < count(DISTINCT cr.crew_id)) s) = 0
            THEN 'PASS' ELSE 'FAIL' END
UNION ALL SELECT 'WIP runs <= active crews',
       (SELECT count(*) FROM logging_run WHERE run_status = 'В работе')::text,
       CASE WHEN (SELECT count(*) FROM logging_run WHERE run_status = 'В работе')
                 <= (SELECT count(*) FROM crew WHERE is_active) THEN 'PASS' ELSE 'FAIL' END
UNION ALL SELECT 'max concurrent WIP per crew <= 1',
       (SELECT coalesce(max(n),0) FROM (SELECT crew_id, count(*) AS n FROM logging_run
                                        WHERE run_status = 'В работе' GROUP BY 1) s)::text,
       CASE WHEN (SELECT coalesce(max(n),0) FROM (SELECT crew_id, count(*) AS n FROM logging_run
                                                  WHERE run_status = 'В работе' GROUP BY 1) s) <= 1
            THEN 'PASS' ELSE 'FAIL' END
UNION ALL SELECT 'monthly min/avg >= 0.5',
       (SELECT round(min(n)::numeric / avg(n), 2) FROM (
            SELECT date_trunc('month', started_at) AS m, count(*) AS n FROM logging_run
            WHERE started_at >= DATE '2025-01-01' AND started_at < DATE '2026-11-01'
            GROUP BY 1) s)::text,
       CASE WHEN (SELECT min(n)::numeric / avg(n) FROM (
            SELECT date_trunc('month', started_at) AS m, count(*) AS n FROM logging_run
            WHERE started_at >= DATE '2025-01-01' AND started_at < DATE '2026-11-01'
            GROUP BY 1) s) >= 0.5 THEN 'PASS' ELSE 'FAIL' END;			