SELECT pg_stat_reset();


WITH period AS (
    SELECT DATE '2025-01-01' AS d_from, DATE '2027-01-01' AS d_to
),
ord AS (
    SELECT o.order_id, o.plan_end_date, w.pad_id
    FROM work_order o
    JOIN well w ON w.well_id = o.well_id
    CROSS JOIN period p
    WHERE o.plan_start_date >= p.d_from
      AND o.plan_start_date <  p.d_to
      AND o.order_status <> 'Отменён'
),
mandatory AS (                       -- что ОБЯЗАНЫ были записать
    SELECT o.order_id, pm.method_id
    FROM ord o
    JOIN planned_method pm ON pm.order_id = o.order_id
    WHERE pm.is_mandatory
),
actual AS (                          -- что реально записано и принято
    SELECT DISTINCT r.order_id, rc.method_id
    FROM logging_run r
    JOIN run_curve rc ON rc.run_id = r.run_id
    WHERE r.order_id IN (SELECT order_id FROM ord)
      AND r.run_status IN ('Принят','Принят частично')
      AND rc.curve_quality = 'Годен'
),
coverage AS (
    SELECT m.order_id,
           count(*)             AS mandatory_cnt,
           count(a.method_id)   AS covered_cnt
    FROM mandatory m
    LEFT JOIN actual a ON a.order_id = m.order_id AND a.method_id = m.method_id
    GROUP BY m.order_id
),
closure AS (
    SELECT o.order_id, max(r.accepted_at) AS accepted_last
    FROM ord o
    LEFT JOIN logging_run r ON r.order_id = o.order_id
    GROUP BY o.order_id
)
SELECT CASE WHEN GROUPING(f.field_name) = 1 THEN 'ВСЕ МЕСТОРОЖДЕНИЯ'
            ELSE f.field_name END                                   AS field_name,
       CASE WHEN GROUPING(wp.cdng_no) = 1 THEN 'все ЦДНГ'
            ELSE wp.cdng_no::text END                               AS cdng,
       count(*)                                                     AS orders_total,
       count(*) FILTER (WHERE cov.covered_cnt = cov.mandatory_cnt)   AS complex_full,
       count(*) FILTER (WHERE cl.accepted_last IS NOT NULL
                          AND cl.accepted_last <= o.plan_end_date)   AS closed_in_time,
       count(*) FILTER (WHERE cov.covered_cnt = cov.mandatory_cnt
                          AND cl.accepted_last IS NOT NULL
                          AND cl.accepted_last <= o.plan_end_date)   AS full_and_in_time,
       round(100.0 * count(*) FILTER (WHERE cov.covered_cnt = cov.mandatory_cnt
                          AND cl.accepted_last IS NOT NULL
                          AND cl.accepted_last <= o.plan_end_date)
             / nullif(count(*), 0), 1)                               AS pct_program_ok
FROM ord o
JOIN well_pad wp ON wp.pad_id = o.pad_id
JOIN field f     ON f.field_id = wp.field_id
LEFT JOIN coverage cov ON cov.order_id = o.order_id
LEFT JOIN closure  cl  ON cl.order_id  = o.order_id
GROUP BY ROLLUP (f.field_name, wp.cdng_no)
ORDER BY GROUPING(f.field_name), f.field_name, GROUPING(wp.cdng_no), wp.cdng_no;


SELECT indexrelname, idx_scan, idx_tup_read
FROM pg_stat_user_indexes
WHERE schemaname='gis' AND relname IN ('planned_method','run_curve');