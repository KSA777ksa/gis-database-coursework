-- =====================================================================
-- queries/07_bench_queries.sql
-- Замеры планов: запускать ДО и ПОСЛЕ ddl/06_indexes.sql, брать 2-й прогон
-- =====================================================================
SET search_path TO gis, public;

SHOW max_parallel_workers_per_gather;
SHOW work_mem;

SELECT 'BENCH 1 — B-tree work_order(well_id): история ГИС скважины' AS benchmark;
EXPLAIN (ANALYZE, BUFFERS)
SELECT o.order_id, o.order_no, o.order_purpose, o.plan_start_date, o.order_status
FROM work_order o
WHERE o.well_id = (SELECT well_id FROM well
                   WHERE well_purpose = 'Добывающая' AND well_status = 'В работе'
                   ORDER BY well_id LIMIT 1)
ORDER BY o.plan_start_date;

SELECT 'BENCH 2 — составной run_curve(method_id, curve_quality): брак по методу МБК' AS benchmark;
EXPLAIN (ANALYZE, BUFFERS)
SELECT count(*) AS bad_curves,
       round(avg(rc.depth_to_m - rc.depth_from_m)) AS avg_interval_m
FROM run_curve rc
WHERE rc.method_id = (SELECT method_id FROM logging_method WHERE method_code = 'МБК')
  AND rc.curve_quality = 'Брак';

SELECT 'BENCH 3 — частичный logging_run(crew_id, started_at): брак бригады за 2026' AS benchmark;
EXPLAIN (ANALYZE, BUFFERS)
SELECT count(*) AS defect_runs, round(sum(r.npt_hours), 1) AS npt_h
FROM logging_run r
WHERE r.crew_id = (SELECT cr.crew_id FROM crew cr
                   JOIN contractor c ON c.contractor_id = cr.contractor_id
                   WHERE c.contractor_name = 'АО «Тверьгеофизика»'
                     AND cr.crew_code = 'Бригада №14')
  AND r.started_at >= '2026-01-01' AND r.started_at < '2027-01-01'
  AND r.run_status IN ('Брак','Принят частично');

SELECT 'BENCH 4 — BRIN logging_run(started_at): одна неделя июня 2025' AS benchmark;
EXPLAIN (ANALYZE, BUFFERS)
SELECT count(*) AS runs, round(sum(recorded_m)) AS meters, round(avg(npt_hours), 2) AS avg_npt
FROM logging_run
WHERE started_at >= '2025-06-01'::timestamptz
  AND started_at <  '2025-06-08'::timestamptz;

SELECT 'BENCH 5 — GIN по заключениям ОТК: упоминания прихвата' AS benchmark;
EXPLAIN (ANALYZE, BUFFERS)
SELECT count(*) AS mentions,
       min(started_at)::date AS first_mention,
       max(started_at)::date AS last_mention
FROM logging_run
WHERE qc_note IS NOT NULL
  AND to_tsvector('russian', qc_note) @@ to_tsquery('russian', 'прихват');