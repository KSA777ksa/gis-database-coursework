-- =====================================================================
-- mart/14_mart_populate.sql
-- Загрузка витрины. Запускать после всей цепочки 00–12. Повторный запуск безопасен.
-- =====================================================================
SET search_path TO gis, public;

TRUNCATE mart.fact_logging_run, mart.dim_well, mart.dim_contractor, mart.dim_date
RESTART IDENTITY CASCADE;

-- ---------------------------------------------------------------------
-- 1. dim_date
-- ---------------------------------------------------------------------
INSERT INTO mart.dim_date (date_key, full_date, year, quarter, month_no, month_name_ru,
                           day, dow_no, dow_name_ru, is_weekend)
SELECT to_char(d, 'YYYYMMDD')::int, d,
       extract(YEAR    FROM d)::smallint,
       extract(QUARTER FROM d)::smallint,
       extract(MONTH   FROM d)::smallint,
       (ARRAY['Январь','Февраль','Март','Апрель','Май','Июнь','Июль',
              'Август','Сентябрь','Октябрь','Ноябрь','Декабрь'])[extract(MONTH FROM d)::int],
       extract(DAY    FROM d)::smallint,
       extract(ISODOW FROM d)::smallint,
       (ARRAY['Понедельник','Вторник','Среда','Четверг','Пятница',
              'Суббота','Воскресенье'])[extract(ISODOW FROM d)::int],
       extract(ISODOW FROM d) >= 6
FROM (SELECT gs::date AS d
      FROM generate_series(DATE '2019-01-01', DATE '2027-12-31', INTERVAL '1 day') gs) t;

-- ---------------------------------------------------------------------
-- 2. dim_contractor (тип 1)
-- ---------------------------------------------------------------------
INSERT INTO mart.dim_contractor (contractor_id, contractor_name, is_internal, base_region,
                                 active_crews, active_complex_tools)
SELECT c.contractor_id, c.contractor_name, c.is_internal, c.base_region,
       (SELECT count(*) FROM crew cr
         WHERE cr.contractor_id = c.contractor_id AND cr.is_active),
       (SELECT count(*) FROM logging_tool t
         WHERE t.contractor_id = c.contractor_id
           AND t.tool_kind = 'Комплексный' AND t.tool_status = 'В работе')
FROM contractor c;

-- ---------------------------------------------------------------------
-- 3. dim_well — SCD-2.
--    3a) кандидаты версий во временную таблицу
--    3b) валидация: версии упорядочены и не пересекаются
--    3c) перенос в измерение
--    Хронология: бурение -> эксплуатация -> [ПНП] -> [поздний переход].
--    ПНП строго между вводом и поздним переходом; обе истории могут
--    сочетаться (скважина переведена в ППД и позже ликвидирована).
-- ---------------------------------------------------------------------

-- 3a. Кандидаты версий
DROP TABLE IF EXISTS tmp_well_versions;
CREATE TEMP TABLE tmp_well_versions AS
WITH src AS (
    SELECT w.well_id, w.well_no, w.well_purpose, w.well_status, w.trajectory_type,
           w.md_bottom_m, w.spud_date, w.commission_date,
           f.field_name, f.field_code, wp.pad_no, wp.cdng_no, fm.formation_code,
           GREATEST(CURRENT_DATE - w.commission_date - 60, 0) AS days_op,
           ('x' || substr(md5(w.well_id::text || '#scd2a'), 1, 7))::bit(28)::int AS h1,
           ('x' || substr(md5(w.well_id::text || '#scd2b'), 1, 7))::bit(28)::int AS h2,
           ('x' || substr(md5(w.well_id::text || '#scd2c'), 1, 7))::bit(28)::int AS h3
    FROM well w
    JOIN well_pad wp ON wp.pad_id = w.pad_id
    JOIN field f     ON f.field_id = wp.field_id
    LEFT JOIN formation fm ON fm.formation_id = w.current_formation_id
),
late AS (   -- дата ухода из активного фонда: бездействие / консервация / ликвидация
    SELECT s.*,
           (s.well_status IN ('Бездействующая','В консервации','Ликвидирована')
              AND s.commission_date IS NOT NULL
              AND s.days_op > 120) AS has_late,
           CASE WHEN s.well_status IN ('Бездействующая','В консервации','Ликвидирована')
                     AND s.commission_date IS NOT NULL
                     AND s.days_op > 120
                THEN s.commission_date + 30 + (s.h2 % GREATEST(s.days_op - 30, 1))
           END AS late_date
    FROM src s
),
conv_flag AS (   -- окно для ПНП: не позднее чем за 30 дней до ухода из фонда
    SELECT l.*,
           CASE WHEN l.has_late THEN l.late_date - 30 ELSE CURRENT_DATE - 60 END AS conv_upper,
           (CASE WHEN l.has_late THEN l.late_date - 30 ELSE CURRENT_DATE - 60 END)
             - (l.commission_date + 365) AS conv_window,
           (l.well_purpose = 'Нагнетательная'
              AND l.commission_date IS NOT NULL
              AND l.h1 % 2 = 0
              AND ((CASE WHEN l.has_late THEN l.late_date - 30 ELSE CURRENT_DATE - 60 END)
                   - (l.commission_date + 365)) > 0) AS was_converted
    FROM late l
),
conv AS (   -- дата ПНП лежит строго в [ввод+1год, поздний переход - 30д]
    SELECT cf.*,
           CASE WHEN cf.was_converted
                THEN cf.commission_date + 365 + (cf.h3 % cf.conv_window)
           END AS conv_date,
           CASE WHEN cf.was_converted THEN 'Добывающая'::varchar(20)
                ELSE cf.well_purpose END AS base_purpose
    FROM conv_flag cf
),
versions AS (
    -- ветка 1: бурение
    SELECT d.well_id, d.well_no, d.field_name, d.field_code, d.pad_no, d.cdng_no,
           d.base_purpose::varchar(20) AS v_purpose, 'В бурении'::varchar(20) AS v_status,
           d.trajectory_type, d.formation_code, d.md_bottom_m, d.spud_date, d.commission_date,
           d.spud_date AS v_from,
           GREATEST(d.spud_date, COALESCE(d.commission_date - 1, DATE '9999-12-31')) AS v_to
    FROM conv d
    UNION ALL
    -- ветка 2: эксплуатация до ПНП / до позднего перехода / бессрочно
    SELECT d.well_id, d.well_no, d.field_name, d.field_code, d.pad_no, d.cdng_no,
           d.base_purpose::varchar(20),
           CASE WHEN d.was_converted OR d.has_late THEN 'В работе'::varchar(20)
                ELSE d.well_status END,
           d.trajectory_type, d.formation_code, d.md_bottom_m, d.spud_date, d.commission_date,
           d.commission_date AS v_from,
           CASE WHEN d.was_converted THEN d.conv_date - 1
                WHEN d.has_late      THEN d.late_date - 1
                ELSE DATE '9999-12-31' END AS v_to
    FROM conv d
    WHERE d.commission_date IS NOT NULL
    UNION ALL
    -- ветка 3: нагнетательная эксплуатация после ПНП
    SELECT d.well_id, d.well_no, d.field_name, d.field_code, d.pad_no, d.cdng_no,
           'Нагнетательная'::varchar(20), 'В работе'::varchar(20),
           d.trajectory_type, d.formation_code, d.md_bottom_m, d.spud_date, d.commission_date,
           d.conv_date AS v_from,
           CASE WHEN d.has_late THEN d.late_date - 1 ELSE DATE '9999-12-31' END AS v_to
    FROM conv d
    WHERE d.was_converted
    UNION ALL
    -- ветка 4: поздний статус (бездействие / консервация / ликвидация)
    SELECT d.well_id, d.well_no, d.field_name, d.field_code, d.pad_no, d.cdng_no,
           d.well_purpose::varchar(20), d.well_status::varchar(20),
           d.trajectory_type, d.formation_code, d.md_bottom_m, d.spud_date, d.commission_date,
           d.late_date AS v_from, DATE '9999-12-31' AS v_to
    FROM conv d
    WHERE d.has_late
)
SELECT * FROM versions;

-- 3b. Валидация: версии каждой скважины упорядочены и не пересекаются
DO $$
DECLARE
    v_bad record;
BEGIN
    SELECT t.* INTO v_bad
    FROM (
        SELECT w.well_id, w.v_from, w.v_to,
               LAG(w.v_to) OVER (PARTITION BY w.well_id ORDER BY w.v_from, w.v_to) AS prev_to
        FROM tmp_well_versions w
    ) t
    WHERE t.v_to < t.v_from
       OR (t.prev_to IS NOT NULL AND t.v_from <= t.prev_to)
    LIMIT 1;

    IF FOUND THEN
        RAISE EXCEPTION 'SCD-2: некорректные версии скважины well_id=%: [% .. %], предыдущая версия до %',
            v_bad.well_id, v_bad.v_from, v_bad.v_to, COALESCE(v_bad.prev_to::text, '(нет)');
    END IF;
END $$;

-- 3c. Перенос в измерение
INSERT INTO mart.dim_well (well_id, well_no, field_name, field_code, pad_no, cdng_no,
                           well_purpose, well_status, trajectory_type, formation_code,
                           md_bottom_m, spud_date, commission_date,
                           effective_from, effective_to, is_current, version_no)
SELECT t.well_id, t.well_no, t.field_name, t.field_code, t.pad_no, t.cdng_no,
       t.v_purpose, t.v_status, t.trajectory_type, t.formation_code,
       t.md_bottom_m, t.spud_date, t.commission_date,
       t.v_from, t.v_to, (t.v_to = DATE '9999-12-31'),
       row_number() OVER (PARTITION BY t.well_id ORDER BY t.v_from)::smallint
FROM tmp_well_versions t;

DROP TABLE tmp_well_versions;

-- ---------------------------------------------------------------------
-- 4. fact_logging_run: рейс уходит в ту версию скважины,
--    которая действовала на дату рейса (точка во времени).
-- ---------------------------------------------------------------------
INSERT INTO mart.fact_logging_run (run_id, order_no, run_no, well_key, date_key, contractor_key,
                                   run_type, hole_condition, run_status, defect_reason,
                                   recorded_m, npt_hours, cost_rub, duration_hours, curves_count,
                                   is_defect, is_partial, is_wip, is_repeat)
SELECT r.run_id, o.order_no, r.run_no,
       dw.well_key,
       to_char(r.started_at::date, 'YYYYMMDD')::int,
       dc.contractor_key,
       r.run_type, r.hole_condition, r.run_status, r.defect_reason,
       r.recorded_m, r.npt_hours, r.cost_rub,
       CASE WHEN r.finished_at IS NOT NULL
            THEN round(extract(EPOCH FROM (r.finished_at - r.started_at))::numeric / 3600, 2) END,
       coalesce(cc.curves, 0),
       r.run_status = 'Брак',
       r.run_status = 'Принят частично',
       r.run_status = 'В работе',
       r.run_type = 'Повторный'
FROM logging_run r
JOIN work_order o ON o.order_id = r.order_id
JOIN mart.dim_well dw
     ON dw.well_id = o.well_id
    AND r.started_at::date BETWEEN dw.effective_from AND dw.effective_to
JOIN mart.dim_date dd
     ON dd.date_key = to_char(r.started_at::date, 'YYYYMMDD')::int
JOIN crew cr ON cr.crew_id = r.crew_id
JOIN mart.dim_contractor dc ON dc.contractor_id = cr.contractor_id
LEFT JOIN (SELECT run_id, count(*) AS curves FROM run_curve GROUP BY run_id) cc
       ON cc.run_id = r.run_id;

ANALYZE mart.dim_well; ANALYZE mart.fact_logging_run;
ANALYZE mart.dim_date; ANALYZE mart.dim_contractor;