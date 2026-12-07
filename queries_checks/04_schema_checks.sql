-- В16. Объёмы
SELECT 'work_order' AS tbl, count(*) FROM work_order
UNION ALL SELECT 'planned_method', count(*) FROM planned_method
UNION ALL SELECT 'logging_run',    count(*) FROM logging_run
UNION ALL SELECT 'run_curve',      count(*) FROM run_curve
UNION ALL SELECT 'crew',           count(*) FROM crew;

-- В17. ГЛАВНАЯ: загрузка всех 18 бригад. Ни одна не должна превышать ~250 рейсов/год
SELECT c.contractor_name, cr.crew_code, count(*) AS runs,
       round(count(*)/8.0) AS per_year,
       round(count(*)/8.0/230, 2) AS per_workday
FROM logging_run r
JOIN crew cr ON cr.crew_id = r.crew_id
JOIN contractor c ON c.contractor_id = cr.contractor_id
GROUP BY 1,2 ORDER BY 4 DESC;

-- В18. Новый инвариант: один заказ = одна бригада (ожидаем 0)
SELECT count(*) AS orders_with_multiple_crews
FROM (SELECT order_id FROM logging_run GROUP BY order_id HAVING count(DISTINCT crew_id) > 1) s;

-- В19. Статусы и NULL-поля
SELECT run_status, count(*) AS runs,
       count(*) FILTER (WHERE finished_at IS NULL) AS no_finish,
       count(*) FILTER (WHERE cost_rub    IS NULL) AS no_cost
FROM logging_run GROUP BY 1 ORDER BY 2 DESC;

-- В20. Доменные правила (все 0) + хронология
SELECT 'tool/crew mismatch' AS rule, count(*) AS violations
FROM logging_run r JOIN crew c ON c.crew_id=r.crew_id JOIN logging_tool t ON t.tool_id=r.tool_id
WHERE t.contractor_id <> c.contractor_id
UNION ALL SELECT 'curve outside interval', count(*)
FROM run_curve rc JOIN logging_run r ON r.run_id=rc.run_id
WHERE rc.depth_from_m < r.depth_from_m OR rc.depth_to_m > r.depth_to_m
UNION ALL SELECT 'open-hole method in cased hole', count(*)
FROM run_curve rc JOIN logging_run r ON r.run_id=rc.run_id JOIN logging_method m ON m.method_id=rc.method_id
WHERE r.hole_condition='Обсаженный' AND m.applicable_hole='Открытый ствол';

SELECT corr(run_id::float8, extract(epoch from started_at)::float8) AS id_time_corr,
       max(started_at)::date AS last_run FROM logging_run;