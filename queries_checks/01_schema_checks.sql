-- В1. Наполнение справочников (ожидаем: field 5, formation 24, well_pad 60, well 900,
--     contractor 6, crew 18, logging_tool 48, logging_method 12; событийные — 0)
SELECT 'field' AS tbl, count(*) FROM field
UNION ALL SELECT 'formation',      count(*) FROM formation
UNION ALL SELECT 'well_pad',       count(*) FROM well_pad
UNION ALL SELECT 'well',           count(*) FROM well
UNION ALL SELECT 'contractor',     count(*) FROM contractor
UNION ALL SELECT 'crew',           count(*) FROM crew
UNION ALL SELECT 'logging_tool',   count(*) FROM logging_tool
UNION ALL SELECT 'logging_method', count(*) FROM logging_method
UNION ALL SELECT 'work_order',     count(*) FROM work_order
UNION ALL SELECT 'logging_run',    count(*) FROM logging_run
UNION ALL SELECT 'run_curve',      count(*) FROM run_curve;

-- В2. Структура фонда по месторождениям (реалистичность распределения)
SELECT f.field_name, w.well_purpose, count(*) AS wells,
       round(avg(w.md_bottom_m)) AS avg_md_m
FROM well w JOIN well_pad p ON p.pad_id = w.pad_id JOIN field f ON f.field_id = p.field_id
GROUP BY 1,2 ORDER BY 1, 3 DESC;

-- В3. Состояние фонда
SELECT well_status, count(*) AS wells,
       round(100.0 * count(*) / sum(count(*)) OVER (), 1) AS pct
FROM well GROUP BY 1 ORDER BY 2 DESC;

-- В4. Метрология: просроченная и истекающая поверка (задел под вопрос №5)
SELECT tool_status, count(*) AS tools,
       count(*) FILTER (WHERE calibration_due_date < CURRENT_DATE) AS expired,
       count(*) FILTER (WHERE calibration_due_date BETWEEN CURRENT_DATE AND CURRENT_DATE + 60) AS due_60d
FROM logging_tool GROUP BY 1 ORDER BY 2 DESC;

-- В5. Бизнес-правило, не выражаемое обычным FK: пласт скважины — из её месторождения. Ожидаем 0
SELECT count(*) AS bad_formation_links
FROM well w
JOIN well_pad  p ON p.pad_id = w.pad_id
JOIN formation f ON f.formation_id = w.current_formation_id
WHERE f.field_id <> p.field_id;