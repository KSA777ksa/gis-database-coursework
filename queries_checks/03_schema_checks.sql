-- В12. Загрузка бригад: максимум должен упасть с ~560 до ~200 рейсов/год
SELECT c.contractor_name, cr.crew_code, count(*) AS runs,
       round(count(*) / 8.0) AS runs_per_year,
       round(count(*) / 8.0 / 230, 2) AS runs_per_workday
FROM logging_run r
JOIN crew cr ON cr.crew_id = r.crew_id
JOIN contractor c ON c.contractor_id = cr.contractor_id
GROUP BY 1,2 ORDER BY 4 DESC LIMIT 8;

-- В13. Статусы и NULL-поля в факте (ожидаем 'В работе' = 10 с NULL finish/cost/accept)
SELECT run_status, count(*) AS runs,
       count(*) FILTER (WHERE finished_at IS NULL) AS no_finish,
       count(*) FILTER (WHERE cost_rub    IS NULL) AS no_cost,
       count(*) FILTER (WHERE accepted_at IS NULL) AS no_accept
FROM logging_run GROUP BY 1 ORDER BY 2 DESC;

-- В14. Итоговые объёмы и сохранность хронологии
SELECT 'logging_run' AS tbl, count(*) FROM logging_run
UNION ALL SELECT 'run_curve',  count(*) FROM run_curve
UNION ALL SELECT 'work_order', count(*) FROM work_order
UNION ALL SELECT 'crew',       count(*) FROM crew;

SELECT corr(run_id::float8, extract(epoch from started_at)::float8) AS id_time_corr,
       max(started_at)::date AS last_run FROM logging_run;

-- В15. Доменные правила после перераспределения (все 0)
SELECT 'tool/crew mismatch' AS rule, count(*) AS violations
FROM logging_run r JOIN crew c ON c.crew_id=r.crew_id JOIN logging_tool t ON t.tool_id=r.tool_id
WHERE t.contractor_id <> c.contractor_id
UNION ALL SELECT 'curve outside interval', count(*)
FROM run_curve rc JOIN logging_run r ON r.run_id=rc.run_id
WHERE rc.depth_from_m < r.depth_from_m OR rc.depth_to_m > r.depth_to_m;