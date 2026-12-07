-- =====================================================================
-- queries/10_business_queries.sql
-- 5 запросов, отвечающих на бизнес-вопросы из описания предметной области
-- PostgreSQL 15. Схема gis. Данные: 22 761 рейс, 131 006 кривых, 2019–2026
-- =====================================================================
SET search_path TO gis, public;

-- ---------------------------------------------------------------------
-- Q1. Выполнение программы ГИС по месторождениям и ЦДНГ за 2025–2026.
--     Заказ считается выполненным, если (а) покрыт весь ОБЯЗАТЕЛЬНЫЙ
--     комплекс методов принятыми кривыми и (б) материал принят в срок.
--     Фичи: 6 CTE, FILTER, ROLLUP. Граница: сравниваем состав методов,
--     а не интервалы покрытия (интервальное покрытие — отдельная задача).
-- ---------------------------------------------------------------------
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


-- ---------------------------------------------------------------------
-- Q2. Рейтинг подрядчиков для пролонгации договоров, 2025–2026.
--     Ранг считается ВНУТРИ месторождения, а не глобально: условия работ
--     разные, сравнивать корректно только внутри одного объекта.
--     Фичи: RANK, AVG OVER, SUM OVER (три оконные функции).
-- ---------------------------------------------------------------------
WITH src AS (
    SELECT f.field_name, c.contractor_name,
           r.run_status, r.run_type, r.npt_hours, r.recorded_m
    FROM logging_run r
    JOIN crew cr      ON cr.crew_id = r.crew_id
    JOIN contractor c ON c.contractor_id = cr.contractor_id
    JOIN work_order o ON o.order_id = r.order_id
    JOIN well w       ON w.well_id = o.well_id
    JOIN well_pad wp  ON wp.pad_id = w.pad_id
    JOIN field f      ON f.field_id = wp.field_id
    WHERE r.started_at >= DATE '2025-01-01'
      AND r.started_at <  DATE '2027-01-01'
      AND r.run_status <> 'В работе'          -- незавершённые не оцениваем
),
agg AS (
    SELECT field_name, contractor_name,
           count(*)                                        AS runs,
           count(*) FILTER (WHERE run_status = 'Брак')      AS defects,
           count(*) FILTER (WHERE run_type = 'Повторный')   AS repeats,
           sum(npt_hours)                                   AS npt_h,
           sum(recorded_m)                                  AS meters
    FROM src GROUP BY 1, 2
),
metrics AS (
    SELECT a.*,
           100.0 * defects / nullif(runs, 0)        AS defect_pct,
           100.0 * repeats / nullif(runs, 0)        AS repeat_pct,
           npt_h / nullif(meters, 0) * 1000         AS npt_per_1000m
    FROM agg a
)
SELECT field_name, contractor_name, runs,
       round(defect_pct, 2)        AS defect_pct,
       round(repeat_pct, 2)        AS repeat_pct,
       round(npt_per_1000m, 2)     AS npt_per_1000m,
       RANK() OVER (PARTITION BY field_name ORDER BY defect_pct)          AS quality_rank,
       round(defect_pct - AVG(defect_pct) OVER (PARTITION BY field_name), 2) AS diff_vs_field_avg,
       round(100.0 * runs / SUM(runs) OVER (PARTITION BY field_name), 1)  AS share_of_field_pct
FROM metrics
ORDER BY field_name, quality_rank;


-- ---------------------------------------------------------------------
-- Q3. Очередь скважин действующего фонда на включение в план ГИС.
--     Основания: (а) принятых исследований не было вовсе,
--              (б) последний рейс забракован — материала нет, нужен повтор,
--              (в) давность принятого ГИС превышает норматив (24 мес).
--     Фичи: ДВА коррелированных подзапроса + count(*) OVER () + NULLS FIRST.
--     Доступ: ix_work_order_well (B-tree по FK) внутри подзапросов.
-- ---------------------------------------------------------------------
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


-- ---------------------------------------------------------------------
-- Q4a. Динамика удельной стоимости ГИС (руб. за метр регистрации) по месяцам.
--      Окна считаются по всем 24 месяцам, и только потом отсекается 2026 —
--      иначе LAG(...,12) не с чем было бы сравнивать.
--      Фичи: CTE, LAG(1) и LAG(12), скользящее среднее ROWS BETWEEN.
--      ВНИМАНИЕ: декабрь 2026 — неполный месяц (оперативный хвост до 06.12).
-- ---------------------------------------------------------------------
WITH monthly AS (
    SELECT date_trunc('month', r.started_at)::date AS month,
           count(*)          AS runs,
           sum(r.recorded_m) AS meters,
           sum(r.cost_rub)   AS cost_rub
    FROM logging_run r
    WHERE r.started_at >= DATE '2025-01-01'
      AND r.started_at <  DATE '2027-01-01'
      AND r.run_status IN ('Принят','Принят частично')   -- только оплачиваемые рейсы
    GROUP BY 1
),
calc AS (
    SELECT month, runs, meters, cost_rub,
           cost_rub / nullif(meters, 0) AS rub_per_m
    FROM monthly
),
win AS (
    SELECT c.*,
           LAG(rub_per_m)     OVER (ORDER BY month) AS prev_month,
           LAG(rub_per_m, 12) OVER (ORDER BY month) AS prev_year,
           AVG(rub_per_m)     OVER (ORDER BY month
                                    ROWS BETWEEN 2 PRECEDING AND CURRENT ROW) AS ma3
    FROM calc c
)
SELECT month, runs,
       round(meters)                                       AS meters,
       round(cost_rub / 1000000, 2)                         AS cost_mln_rub,
       round(rub_per_m, 2)                                  AS rub_per_m,
       round(ma3, 2)                                        AS ma3_rub_per_m,
       round(100.0 * (rub_per_m - prev_month) / nullif(prev_month, 0), 1) AS mom_pct,
       round(100.0 * (rub_per_m - prev_year)  / nullif(prev_year, 0), 1)  AS yoy_pct
FROM win
WHERE month >= DATE '2026-01-01'
ORDER BY month;

-- Q4b. Тот же показатель в разрезе подрядчиков и месторождений за 2026 год.
--      Фича: GROUPING SETS — три среза одним проходом по таблице.
SELECT CASE WHEN GROUPING(c.contractor_name) = 0 THEN 'Подрядчик: ' || c.contractor_name
            WHEN GROUPING(f.field_name) = 0      THEN 'Месторождение: ' || f.field_name
            ELSE 'ИТОГО' END                              AS slice,
       count(*)                                           AS runs,
       round(sum(r.recorded_m))                            AS meters,
       round(sum(r.cost_rub) / 1000000, 2)                  AS cost_mln_rub,
       round(sum(r.cost_rub) / nullif(sum(r.recorded_m), 0), 2) AS rub_per_m,
       round(avg(r.cost_rub))                              AS avg_run_cost_rub
FROM logging_run r
JOIN crew cr      ON cr.crew_id = r.crew_id
JOIN contractor c ON c.contractor_id = cr.contractor_id
JOIN work_order o ON o.order_id = r.order_id
JOIN well w       ON w.well_id = o.well_id
JOIN well_pad wp  ON wp.pad_id = w.pad_id
JOIN field f      ON f.field_id = wp.field_id
WHERE r.started_at >= DATE '2026-01-01'
  AND r.started_at <  DATE '2027-01-01'
  AND r.run_status IN ('Принят','Принят частично')
GROUP BY GROUPING SETS ((c.contractor_name), (f.field_name), ())
ORDER BY GROUPING(c.contractor_name), GROUPING(f.field_name), rub_per_m DESC;


-- ---------------------------------------------------------------------
-- Q5. Метрологическая готовность парка: поверка просрочена или истекает ≤60 дней.
--     Дополнительно — сколько рейсов прибор отработал ПОСЛЕ окончания поверки
--     (это нарушение, а не просто предупреждение) и его место по загрузке
--     внутри подрядчика. Ранг и доля считаются по ВСЕМУ парку до фильтрации.
--     Фичи: CTE, FILTER, RANK, SUM OVER.
-- ---------------------------------------------------------------------
WITH tool_state AS (
    SELECT t.tool_id, t.tool_model, t.serial_no, t.tool_kind, t.tool_status,
           c.contractor_name, t.calibration_due_date,
           t.calibration_due_date - CURRENT_DATE AS days_left
    FROM logging_tool t
    JOIN contractor c ON c.contractor_id = t.contractor_id
    WHERE t.tool_status <> 'Списан'
),
usage AS (
    SELECT ts.tool_id,
           count(r.run_id) FILTER (WHERE r.started_at >= CURRENT_DATE - INTERVAL '12 months') AS runs_12m,
           count(r.run_id) FILTER (WHERE r.started_at::date > ts.calibration_due_date)        AS runs_after_calibration,
           max(r.started_at)::date                                                            AS last_run_date
    FROM tool_state ts
    LEFT JOIN logging_run r ON r.tool_id = ts.tool_id
    GROUP BY ts.tool_id, ts.calibration_due_date
),
ranked AS (
    SELECT ts.*,
           coalesce(u.runs_12m, 0)               AS runs_12m,
           coalesce(u.runs_after_calibration, 0) AS runs_after_calibration,
           u.last_run_date,
           RANK() OVER (PARTITION BY ts.contractor_name
                        ORDER BY coalesce(u.runs_12m, 0) DESC)                AS load_rank_in_contractor,
           round(100.0 * coalesce(u.runs_12m, 0)
                 / nullif(sum(coalesce(u.runs_12m, 0))
                          OVER (PARTITION BY ts.contractor_name), 0), 1)      AS load_share_pct
    FROM tool_state ts
    LEFT JOIN usage u ON u.tool_id = ts.tool_id
)
SELECT contractor_name, tool_model, serial_no, tool_kind, tool_status,
       calibration_due_date, days_left,
       CASE WHEN days_left < 0   THEN 'Просрочена'
            WHEN days_left <= 60 THEN 'Истекает ≤60 дней'
            ELSE 'Действует' END        AS calibration_state,
       runs_12m, runs_after_calibration, last_run_date,
       load_rank_in_contractor, load_share_pct
FROM ranked
WHERE days_left <= 60
ORDER BY days_left, contractor_name, serial_no;