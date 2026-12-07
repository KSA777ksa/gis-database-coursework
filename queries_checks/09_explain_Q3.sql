EXPLAIN (ANALYZE, BUFFERS)
WITH params AS (
    SELECT 24 AS norm_months
),
fund AS (
    SELECT w.well_id, w.well_no, w.well_purpose, w.md_bottom_m,
           f.field_name, wp.pad_no, wp.cdng_no
    FROM well w
    JOIN well_pad wp ON wp.pad_id = w.pad_id
    JOIN field f     ON f.field_id = wp.field_id
    WHERE w.well_status = 'В работе'
      AND w.well_purpose IN ('Добывающая','Нагнетательная')
),
queue AS (
    SELECT fu.*,
           -- коррелированный подзапрос №1: дата последнего ПРИНЯТОГО исследования
           (SELECT max(r.started_at)::date
              FROM work_order o
              JOIN logging_run r ON r.order_id = o.order_id
             WHERE o.well_id = fu.well_id
               AND r.run_status IN ('Принят','Принят частично'))  AS last_accepted,
           -- коррелированный подзапрос №2: статус самого свежего рейса
           (SELECT r2.run_status
              FROM work_order o2
              JOIN logging_run r2 ON r2.order_id = o2.order_id
             WHERE o2.well_id = fu.well_id
             ORDER BY r2.started_at DESC
             LIMIT 1)                                             AS last_run_status
    FROM fund fu
)
SELECT q.field_name, q.cdng_no, q.pad_no, q.well_no, q.well_purpose,
       q.last_accepted,
       round((CURRENT_DATE - q.last_accepted) / 30.44, 1) AS months_since_gis,
       q.last_run_status,
       CASE WHEN q.last_accepted IS NULL      THEN 'Принятых исследований не было'
            WHEN q.last_run_status = 'Брак'   THEN 'Последний рейс — брак, нужен повтор'
            ELSE 'Просрочен норматив давности' END        AS queue_reason,
       count(*) OVER ()                                   AS total_in_queue
FROM queue q
CROSS JOIN params p
WHERE q.last_accepted IS NULL
   OR q.last_run_status = 'Брак'
   OR q.last_accepted < (CURRENT_DATE - make_interval(months => p.norm_months))::date
ORDER BY months_since_gis DESC NULLS FIRST, q.field_name, q.well_no
LIMIT 30;