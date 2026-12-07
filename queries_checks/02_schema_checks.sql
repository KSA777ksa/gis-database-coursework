-- В6. Объёмы (цель: рейсы ≥20000, кривые ≥80000)
SELECT 'work_order' AS tbl, count(*) FROM work_order
UNION ALL SELECT 'planned_method', count(*) FROM planned_method
UNION ALL SELECT 'logging_run',    count(*) FROM logging_run
UNION ALL SELECT 'run_curve',      count(*) FROM run_curve;

-- В7. Распределение по годам: объёмы, метраж, доля брака (сезонность/тренд)
SELECT to_char(started_at,'YYYY') AS yr, count(*) AS runs,
       round(sum(recorded_m)) AS total_m,
       round(100.0*count(*) FILTER (WHERE run_status='Брак')/count(*),2) AS defect_pct,
       round(sum(npt_hours)) AS npt_h
FROM logging_run GROUP BY 1 ORDER BY 1;

-- В8. Неравномерность качества подрядчиков (задел под вопрос №2 и функцию п.9)
SELECT c.contractor_name, count(*) AS runs,
       round(100.0*count(*) FILTER (WHERE r.run_status='Брак')/count(*),2) AS defect_pct,
       round(sum(r.npt_hours)/nullif(sum(r.recorded_m),0)*1000,2) AS npt_per_1000m,
       round(avg(r.cost_rub)) AS avg_cost_rub
FROM logging_run r
JOIN crew cr ON cr.crew_id = r.crew_id
JOIN contractor c ON c.contractor_id = cr.contractor_id
GROUP BY 1 ORDER BY 3 DESC;

-- В9. Готовность к BRIN: корреляция физического порядка и времени (ожидаем ~0.999+)
SELECT corr(run_id::float8, extract(epoch from started_at)::float8) AS id_time_corr,
       min(started_at)::date AS first_run, max(started_at)::date AS last_run
FROM logging_run;

-- В10. Доменные правила, не выражаемые FK (все четыре должны быть 0)
SELECT 'tool/crew contractor mismatch' AS rule, count(*) AS violations
FROM logging_run r JOIN crew c ON c.crew_id=r.crew_id JOIN logging_tool t ON t.tool_id=r.tool_id
WHERE t.contractor_id <> c.contractor_id
UNION ALL SELECT 'run before commission', count(*)
FROM logging_run r JOIN work_order o ON o.order_id=r.order_id JOIN well w ON w.well_id=o.well_id
WHERE w.commission_date IS NOT NULL AND r.started_at::date < w.commission_date
UNION ALL SELECT 'curve outside run interval', count(*)
FROM run_curve rc JOIN logging_run r ON r.run_id=rc.run_id
WHERE rc.depth_from_m < r.depth_from_m OR rc.depth_to_m > r.depth_to_m
UNION ALL SELECT 'open-hole method in cased hole', count(*)
FROM run_curve rc JOIN logging_run r ON r.run_id=rc.run_id JOIN logging_method m ON m.method_id=rc.method_id
WHERE r.hole_condition='Обсаженный' AND m.applicable_hole='Открытый ствол';

-- В11. Тексты ОТК и незавершённые рейсы + топ-5 таблиц по размеру (это цель п.7)
SELECT round(100.0*count(*) FILTER (WHERE qc_note IS NOT NULL)/count(*),1) AS note_pct,
       count(*) FILTER (WHERE run_status='В работе') AS wip_runs,
       round(avg(recorded_m)) AS avg_recorded_m
FROM logging_run;

SELECT relname, pg_size_pretty(pg_total_relation_size(relid)) AS size, n_live_tup
FROM pg_stat_user_tables WHERE schemaname='gis'
ORDER BY pg_total_relation_size(relid) DESC LIMIT 5;