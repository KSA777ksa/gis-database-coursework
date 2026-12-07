-- =====================================================================
-- data/03_generate_events.sql
-- Событийный контур: заказ-наряды -> программа -> рейсы -> кривые
-- PostgreSQL 15. Запускать ОДНОЙ сессией после 02_seed_reference.sql
-- Ожидание: work_order ~11 194, planned_method ~41 993, logging_run ~22 761, run_curve ~131 006
-- =====================================================================
SET search_path TO gis, public;
SET max_parallel_workers_per_gather = 0;
SELECT setseed(0.77);

-- ---------------------------------------------------------------------
-- 1. ЗАКАЗ-НАРЯДЫ
-- ---------------------------------------------------------------------
WITH ctr_arr AS (
    SELECT array_agg(contractor_id ORDER BY contractor_id) AS arr
    FROM contractor
    WHERE is_active AND contractor_id IN (SELECT contractor_id FROM crew WHERE is_active)
),
w AS (
    SELECT wl.well_id, wl.well_purpose, wl.well_status, wl.md_bottom_m, p.cdng_no,
           GREATEST(COALESCE(wl.commission_date, wl.spud_date + 60), DATE '2019-01-01') AS w_start,
           CASE WHEN wl.well_status = 'Ликвидирована' THEN 2
                WHEN wl.well_status = 'В консервации' THEN 4
                WHEN wl.well_status = 'В бурении'     THEN 3
                WHEN wl.well_purpose = 'Добывающая'     THEN 16
                WHEN wl.well_purpose = 'Нагнетательная' THEN 10
                WHEN wl.well_purpose IN ('Оценочная','Разведочная') THEN 3
                ELSE 4 END AS n_orders,
           (('x' || substr(md5(wl.well_id::text || '#phase'), 1, 7))::bit(28)::int % 1000) / 1000.0 AS phase				
    FROM well wl JOIN well_pad p ON p.pad_id = wl.pad_id
),
slots AS (
    SELECT w.*, g.i AS slot_no,
           (row_number() OVER (ORDER BY w.well_id, g.i))::int AS ord_seq
    FROM w CROSS JOIN LATERAL generate_series(1, w.n_orders) AS g(i)
),
calc AS (
    SELECT s.*,
           GREATEST(s.w_start,
                    s.w_start
                    + (((s.slot_no - 1 + s.phase) * (DATE '2026-11-20' - s.w_start) / s.n_orders)::int)
                    + ((s.ord_seq * 13) % 11) - 5) AS p_start,
           CASE WHEN s.well_status = 'В бурении'     THEN 'Исследование при бурении'
                WHEN s.well_status = 'Ликвидирована' THEN 'Ликвидационные работы'
                WHEN s.well_purpose = 'Нагнетательная' THEN
                     (ARRAY['Контроль техсостояния','Оценка после ПНП','Плановое исследование фонда'])[1 + (s.ord_seq % 3)]
                WHEN s.well_purpose IN ('Разведочная','Оценочная') THEN
                     (ARRAY['Плановое исследование фонда','Контроль техсостояния'])[1 + (s.ord_seq % 2)]
                WHEN s.well_purpose IN ('Пьезометрическая','Поглощающая') THEN 'Контроль техсостояния'
                ELSE (ARRAY['Контроль техсостояния','Контроль техсостояния','Плановое исследование фонда',
                            'Ввод после ГРП','Оценка после КРС','Оценка после ПНП'])[1 + (s.ord_seq % 6)]
           END AS purpose
    FROM slots s
)
INSERT INTO work_order (order_no, well_id, planned_contractor_id, order_purpose, requested_by,
                        plan_start_date, plan_end_date, planned_cost_rub, order_status, created_at)
SELECT 'ПЗ-' || to_char(c.p_start, 'YYYY') || '-' || lpad(c.ord_seq::text, 6, '0'),
       c.well_id,
       ca.arr[1 + (c.ord_seq % array_length(ca.arr, 1))],
       c.purpose,
       CASE WHEN c.purpose = 'Ввод после ГРП'   THEN 'Отдел повышения нефтеотдачи'
            WHEN c.purpose = 'Оценка после КРС' THEN 'Отдел капитального ремонта'
            ELSE 'ЦДНГ-' || c.cdng_no || ', отдел геологии и разработки' END,
       c.p_start,
       c.p_start + 10 + (c.ord_seq % 10),
       round((120000 + c.md_bottom_m * (220 + (c.ord_seq % 7) * 15))::numeric, 2),
       CASE WHEN c.ord_seq % 33 = 0            THEN 'Отменён'
            WHEN c.p_start > CURRENT_DATE - 30 THEN 'В работе'
            ELSE 'Выполнен' END,
       (c.p_start - 20 - (c.ord_seq % 15))::timestamp + make_interval(hours => 9)
FROM calc c CROSS JOIN ctr_arr ca;

-- ---------------------------------------------------------------------
-- 2. ПРОГРАММА РАБОТ: плановый комплекс методов по цели заказа
-- ---------------------------------------------------------------------
INSERT INTO planned_method (order_id, method_id, planned_from_m, planned_to_m, is_mandatory)
SELECT o.order_id, m.method_id,
       round((w.md_bottom_m * pm.f_from)::numeric, 2),
       round((w.md_bottom_m * pm.f_to)::numeric, 2),
       pm.mandatory
FROM work_order o
JOIN well w ON w.well_id = o.well_id
JOIN (VALUES
 ('Исследование при бурении','ГК',    true, 0.45,1.00),
 ('Исследование при бурении','АК',    true, 0.45,1.00),
 ('Исследование при бурении','БК',    true, 0.45,1.00),
 ('Исследование при бурении','МБК',   false,0.45,1.00),
 ('Исследование при бурении','ВИКИЗ', true, 0.45,1.00),
 ('Исследование при бурении','ГГК-П', true, 0.45,1.00),
 ('Исследование при бурении','ННК-Т', false,0.45,1.00),
 ('Исследование при бурении','КВ',    true, 0.45,1.00),
 ('Контроль техсостояния','ГК',   true, 0.00,1.00),
 ('Контроль техсостояния','НГК',  true, 0.00,1.00),
 ('Контроль техсостояния','ТЕРМ', true, 0.00,1.00),
 ('Контроль техсостояния','ИНКЛ', false,0.00,1.00),
 ('Плановое исследование фонда','ГК',    true, 0.72,0.99),
 ('Плановое исследование фонда','НГК',   true, 0.72,0.99),
 ('Плановое исследование фонда','ННК-Т', true, 0.72,0.99),
 ('Плановое исследование фонда','ТЕРМ',  false,0.72,0.99),
 ('Ввод после ГРП','ГК',   true, 0.70,1.00),
 ('Ввод после ГРП','НГК',  true, 0.70,1.00),
 ('Ввод после ГРП','ТЕРМ', true, 0.70,1.00),
 ('Оценка после ПНП','ГК',    true, 0.65,1.00),
 ('Оценка после ПНП','НГК',   true, 0.65,1.00),
 ('Оценка после ПНП','ННК-Т', false,0.65,1.00),
 ('Оценка после ПНП','ТЕРМ',  true, 0.65,1.00),
 ('Оценка после КРС','ГК',   true, 0.60,1.00),
 ('Оценка после КРС','НГК',  true, 0.60,1.00),
 ('Оценка после КРС','ТЕРМ', false,0.60,1.00),
 ('Ликвидационные работы','ГК',   true, 0.00,1.00),
 ('Ликвидационные работы','НГК',  true, 0.00,1.00),
 ('Ликвидационные работы','ИНКЛ', true, 0.00,1.00)
) AS pm(purpose, mcode, mandatory, f_from, f_to) ON pm.purpose = o.order_purpose
JOIN logging_method m ON m.method_code = pm.mcode;

-- ---------------------------------------------------------------------
-- 3. РЕЙСЫ (вставляются строго в хронологии started_at -> задел под BRIN)
-- ---------------------------------------------------------------------
WITH ord AS (
    SELECT o.order_id, o.order_no, o.order_purpose, o.plan_start_date, o.planned_contractor_id,
           w.md_bottom_m, f.field_code,
           (row_number() OVER (ORDER BY o.order_id))::int AS tseq
    FROM work_order o
    JOIN well w     ON w.well_id = o.well_id
    JOIN well_pad p ON p.pad_id  = w.pad_id
    JOIN field f    ON f.field_id = p.field_id
    WHERE o.order_status <> 'Отменён'
),
runs AS (
    SELECT o.*, g.n AS run_no,
           (row_number() OVER (ORDER BY o.tseq, g.n))::int AS rseq
    FROM ord o
    CROSS JOIN LATERAL generate_series(1, CASE o.tseq % 10
             WHEN 0 THEN 1 WHEN 1 THEN 1 WHEN 2 THEN 1
             WHEN 3 THEN 2 WHEN 4 THEN 2 WHEN 5 THEN 2 WHEN 6 THEN 2
             WHEN 7 THEN 3 WHEN 8 THEN 3 ELSE 4 END) AS g(n)
),
draw AS MATERIALIZED (
    SELECT r.*, random() AS r_hole, random() AS r_ctr, random() AS r_tool,
                random() AS r_def,  random() AS r_part, random() AS r_npt,
                random() AS r_npt2, random() AS r_dur,  random() AS r_rate,
                random() AS r_note, random() AS r_off
    FROM runs r
),
ctr_arr AS (
    SELECT array_agg(contractor_id ORDER BY contractor_id) AS arr
    FROM contractor
    WHERE is_active AND contractor_id IN (SELECT contractor_id FROM crew WHERE is_active)
),
crew_pool AS (
    SELECT contractor_id, array_agg(crew_id ORDER BY crew_id) AS crews
    FROM crew WHERE is_active GROUP BY contractor_id
),
tool_pool AS (
    SELECT contractor_id,
           array_agg(tool_id ORDER BY tool_id) FILTER (WHERE tool_kind = 'Комплексный') AS cx,
           array_agg(tool_id ORDER BY tool_id) FILTER (WHERE tool_kind <> 'Комплексный') AS ox,
           array_agg(tool_id ORDER BY tool_id) FILTER (WHERE tool_kind IN ('Нейтронный','Инклинометр','Термометр')) AS cy
    FROM logging_tool WHERE tool_status = 'В работе' GROUP BY contractor_id
),
c1 AS (
    SELECT d.*,
           CASE WHEN d.order_purpose = 'Исследование при бурении' THEN 'Открытый ствол'
                WHEN d.r_hole < 0.20 THEN 'Открытый ствол' ELSE 'Обсаженный' END AS hole,
           CASE WHEN d.order_purpose = 'Исследование при бурении'
                     THEN round((d.md_bottom_m * 0.45)::numeric, 2)
                WHEN d.order_purpose IN ('Контроль техсостояния','Ликвидационные работы') THEN 0::numeric
                ELSE round((d.md_bottom_m - 700 - d.r_off * 200)::numeric, 2) END AS d_from,
           CASE WHEN d.order_purpose IN ('Исследование при бурении','Контроль техсостояния','Ликвидационные работы')
                THEN d.md_bottom_m ELSE round((d.md_bottom_m - 20)::numeric, 2) END AS d_to,
           ((d.plan_start_date + (d.r_off * 3)::int + (d.run_no - 1))::timestamp
              + make_interval(hours => 8 + (d.rseq % 9))) AS start_ts,
           -- перенаём ~10% заказов; выбор цели не коррелирует с номером заказа
           CASE WHEN ('x' || substr(md5(d.order_no), 1, 7))::bit(28)::int % 10 = 7
                THEN ca.arr[1 + (('x' || substr(md5(d.order_no || '#re'), 1, 7))::bit(28)::int
                                 % array_length(ca.arr, 1))]
                ELSE d.planned_contractor_id END AS ctr_id
    FROM draw d CROSS JOIN ctr_arr ca
),
c2 AS (
    SELECT c1.*,
           cp.crews[1 + (('x' || substr(md5(c1.order_no || '#crew'), 1, 7))::bit(28)::int
                         % array_length(cp.crews, 1))] AS crew_id,
           CASE WHEN c1.hole = 'Обсаженный' THEN
                  CASE WHEN c1.r_tool < 0.80 AND tp.cx IS NOT NULL THEN tp.cx[1 + (c1.rseq % array_length(tp.cx,1))]
                       WHEN tp.cy IS NOT NULL THEN tp.cy[1 + (c1.rseq % array_length(tp.cy,1))]
                       ELSE tp.cx[1 + (c1.rseq % array_length(tp.cx,1))] END
                ELSE
                  CASE WHEN c1.r_tool < 0.75 AND tp.cx IS NOT NULL THEN tp.cx[1 + (c1.rseq % array_length(tp.cx,1))]
                       WHEN tp.ox IS NOT NULL THEN tp.ox[1 + (c1.rseq % array_length(tp.ox,1))]
                       ELSE tp.cx[1 + (c1.rseq % array_length(tp.cx,1))] END
           END AS tool_id
    FROM c1
    JOIN crew_pool cp ON cp.contractor_id = c1.ctr_id
    JOIN tool_pool tp ON tp.contractor_id = c1.ctr_id
),
c3 AS (
    SELECT c2.*,
           (EXTRACT(MONTH FROM c2.start_ts) IN (11,12,1,2,3)) AS is_winter,
           false AS is_wip, -- незавершённые рейсы формирует только оперативный хвост (04)
           (c2.d_to - c2.d_from) AS rec_m
    FROM c2
),
c4 AS (
    SELECT c3.*,
           (c3.r_def < (CASE c3.ctr_id WHEN 1 THEN 0.05 WHEN 2 THEN 0.13 WHEN 3 THEN 0.07
                                       WHEN 4 THEN 0.04 ELSE 0.09 END
                        + CASE WHEN c3.is_winter THEN 0.02 ELSE 0 END)
                       * CASE WHEN c3.run_no > 1 THEN 0.6 ELSE 1 END)
           AND NOT c3.is_wip AS is_defect
    FROM c3
),
c5 AS (
    SELECT c4.*,
           (NOT c4.is_defect AND NOT c4.is_wip AND c4.r_part < 0.07) AS is_partial,
           CASE WHEN c4.is_wip    THEN 'В работе'
                WHEN c4.is_defect THEN 'Брак'
                WHEN c4.r_part < 0.07 THEN 'Принят частично'
                ELSE 'Принят' END AS run_status
    FROM c4
),
c6 AS (
    SELECT c5.*,
           CASE WHEN c5.is_wip THEN NULL
                WHEN c5.is_defect OR (c5.is_partial AND c5.r_note < 0.5) THEN
                     (ARRAY['Прихват прибора','Обрыв кабеля','Отказ аппаратуры','Помехи/шумы',
                            'Нарушение методики','Некачественная калибровка','Погодные условия',
                            'Отказ заказчика'])[1 + ((c5.rseq * 11) % 8)]
           END AS reason,
           CASE WHEN c5.is_wip THEN 0::numeric
                ELSE round((CASE WHEN c5.r_npt < (CASE WHEN c5.is_winter THEN 0.45 ELSE 0.22 END)
                                 THEN 1 + c5.r_npt2 * 11 ELSE 0 END)::numeric, 2) END AS npt_base,
           round((3 + c5.rec_m / 400.0 + c5.r_dur * 3)::numeric, 2) AS dur_base
    FROM c5
),
c7 AS (
    SELECT c6.*,
           (c6.npt_base + CASE WHEN c6.reason = 'Прихват прибора' THEN 24 ELSE 0 END)::numeric(6,2) AS npt_h,
           CASE WHEN c6.is_wip THEN NULL
                ELSE c6.start_ts + make_interval(secs => ((c6.dur_base + c6.npt_base
                       + CASE WHEN c6.reason = 'Прихват прибора' THEN 24 ELSE 0 END) * 3600)::float8)
           END AS finish_ts
    FROM c6
)
INSERT INTO logging_run (order_id, crew_id, tool_id, run_no, run_type, hole_condition,
                         started_at, finished_at, depth_from_m, depth_to_m, npt_hours,
                         run_status, defect_reason, cost_rub, accepted_at, las_file_path, qc_note)
SELECT c.order_id, c.crew_id, c.tool_id, c.run_no,
       CASE WHEN c.run_no = 1 THEN 'Основной'
            WHEN LAG(c.is_defect) OVER (PARTITION BY c.order_id ORDER BY c.run_no) THEN 'Повторный'
            WHEN c.rseq % 7 = 0 THEN 'Шаблонировка'
            ELSE 'Контрольный' END,
       c.hole,
       c.start_ts::timestamptz,
       c.finish_ts::timestamptz,
       c.d_from, c.d_to, c.npt_h,
       c.run_status, c.reason,
       CASE WHEN c.run_status IN ('Принят','Принят частично')
            THEN round((45000 + c.rec_m * (CASE WHEN c.hole = 'Открытый ствол'
                                                THEN 150 + c.r_rate * 120
                                                ELSE  90 + c.r_rate *  70 END))::numeric, 2) END,
       CASE WHEN c.run_status IN ('Принят','Принят частично')
            THEN LEAST(c.finish_ts::date + 2 + (c.rseq % 12), CURRENT_DATE) END,
       CASE WHEN c.is_wip THEN NULL
            ELSE '/gis_archive/' || c.field_code || '/' || to_char(c.start_ts,'YYYY')
                 || '/' || c.order_no || '_R' || c.run_no || '.las' END,
       CASE WHEN c.is_wip THEN NULL
            WHEN c.is_defect OR c.is_partial THEN
                 (ARRAY['Прихват прибора в интервале осложнения, расхаживание, материал записан частично.',
                        'Обрыв каротажного кабеля, потеря телеметрии, рейс прекращён досрочно.',
                        'Повышенный уровень помех по акустическому каналу, требуется переобработка.',
                        'Отказ наземной регистрирующей аппаратуры, запись прервана.',
                        'Нарушение методики: скорость записи выше регламентной на участке.',
                        'Калибровка гамма-канала с отклонением от эталона, данные забракованы ОТК.',
                        'Расхождение показаний каверномера, осложнение ствола, материал не принят.',
                        'Погодные условия: обледенение вышки, простой бригады, работы приостановлены.',
                        'Некачественная привязка по глубине, кривые переписаны повторным рейсом.'
                       ])[1 + ((c.rseq * 13) % 9)]
                 || ' Интервал ' || c.d_from::text || '–' || c.d_to::text || ' м.'
            WHEN c.r_note < 0.12 THEN
                 (ARRAY['Замечаний по материалу нет, комплекс отработан в полном объёме.',
                        'Материал принят, уточнена привязка по глубине в устье.',
                        'Кривые приведены к эталону, качество удовлетворительное.'
                       ])[1 + ((c.rseq * 7) % 3)]
       END
FROM c7 c
ORDER BY c.start_ts;

-- ---------------------------------------------------------------------
-- 4. КРИВЫЕ: состав зависит от типа прибора и состояния ствола
--    ~10% кривых не дописано (план/факт), первая кривая набора сохраняется всегда
-- ---------------------------------------------------------------------
WITH cmap (tool_kind, hole, ord, mcode, mnemonic, unit) AS (
    VALUES
 ('Комплексный','Открытый ствол', 1,'ГК',    'GR',   'мкР/ч'),
 ('Комплексный','Открытый ствол', 2,'АК',    'DT',   'мкс/м'),
 ('Комплексный','Открытый ствол', 3,'АК',    'DTS',  'мкс/м'),
 ('Комплексный','Открытый ствол', 4,'БК',    'BK',   'Ом·м'),
 ('Комплексный','Открытый ствол', 5,'МБК',   'MBK',  'Ом·м'),
 ('Комплексный','Открытый ствол', 6,'ВИКИЗ', 'VZ05', 'Ом·м'),
 ('Комплексный','Открытый ствол', 7,'ВИКИЗ', 'VZ09', 'Ом·м'),
 ('Комплексный','Открытый ствол', 8,'ВИКИЗ', 'VZ16', 'Ом·м'),
 ('Комплексный','Открытый ствол', 9,'ВИКИЗ', 'VZ31', 'Ом·м'),
 ('Комплексный','Открытый ствол',10,'ВИКИЗ', 'VZ50', 'Ом·м'),
 ('Комплексный','Открытый ствол',11,'ГГК-П', 'RHOB', 'г/см3'),
 ('Комплексный','Открытый ствол',12,'ГГК-П', 'DRHO', 'г/см3'),
 ('Комплексный','Открытый ствол',13,'ННК-Т', 'NKTS', 'у.е.'),
 ('Комплексный','Открытый ствол',14,'ННК-Т', 'NKTL', 'у.е.'),
 ('Комплексный','Открытый ствол',15,'КВ',    'CALI', 'мм'),
 ('Комплексный','Обсаженный',     1,'ГК',    'GR',   'мкР/ч'),
 ('Комплексный','Обсаженный',     2,'НГК',   'NGK',  'у.е.'),
 ('Комплексный','Обсаженный',     3,'ННК-Т', 'NKTS', 'у.е.'),
 ('Комплексный','Обсаженный',     4,'ННК-Т', 'NKTL', 'у.е.'),
 ('Комплексный','Обсаженный',     5,'ТЕРМ',  'TEMP', '°C'),
 ('Электрический','Открытый ствол',1,'ВИКИЗ','VZ05', 'Ом·м'),
 ('Электрический','Открытый ствол',2,'ВИКИЗ','VZ09', 'Ом·м'),
 ('Электрический','Открытый ствол',3,'ВИКИЗ','VZ16', 'Ом·м'),
 ('Электрический','Открытый ствол',4,'ВИКИЗ','VZ31', 'Ом·м'),
 ('Электрический','Открытый ствол',5,'ВИКИЗ','VZ50', 'Ом·м'),
 ('Акустический','Открытый ствол',1,'АК',   'DT',   'мкс/м'),
 ('Акустический','Открытый ствол',2,'АК',   'DTS',  'мкс/м'),
 ('Плотностной','Открытый ствол', 1,'ГГК-П','RHOB', 'г/см3'),
 ('Плотностной','Открытый ствол', 2,'ГГК-П','DRHO', 'г/см3'),
 ('Нейтронный','Любой',           1,'ННК-Т','NKTS', 'у.е.'),
 ('Нейтронный','Любой',           2,'ННК-Т','NKTL', 'у.е.'),
 ('Инклинометр','Любой',          1,'ИНКЛ', 'INCL', 'градус'),
 ('Инклинометр','Любой',          2,'ИНКЛ', 'AZIM', 'градус'),
 ('Каверномер','Открытый ствол',  1,'КВ',   'CALX', 'мм'),
 ('Каверномер','Открытый ствол',  2,'КВ',   'CALY', 'мм'),
 ('Термометр','Любой',            1,'ТЕРМ', 'TEMP', '°C')
)
INSERT INTO run_curve (run_id, curve_mnemonic, method_id, measure_unit,
                       depth_from_m, depth_to_m, sample_step_m, point_count, curve_quality)
SELECT r.run_id, c.mnemonic, m.method_id, c.unit,
       round((r.depth_from_m + (c.ord % 3) * 15)::numeric, 2),
       round((r.depth_to_m   - (c.ord % 2) * 10)::numeric, 2),
       m.standard_step_m,
       (((r.depth_to_m - (c.ord % 2) * 10) - (r.depth_from_m + (c.ord % 3) * 15)) / m.standard_step_m)::int + 1,
       CASE WHEN r.run_status = 'Брак' THEN
                 CASE WHEN c.ord % 3 = 0 THEN 'Требует переобработки' ELSE 'Брак' END
            WHEN r.run_status = 'Принят частично' THEN
                 CASE WHEN random() < 0.40 THEN 'Требует переобработки' ELSE 'Годен' END
            WHEN random() < 0.04 THEN 'Требует переобработки'
            ELSE 'Годен' END
FROM logging_run r
JOIN logging_tool   t ON t.tool_id = r.tool_id
JOIN cmap c ON c.tool_kind = t.tool_kind AND (c.hole = r.hole_condition OR c.hole = 'Любой')
JOIN logging_method m ON m.method_code = c.mcode
WHERE r.run_status <> 'В работе'
  AND (c.ord = 1 OR random() > 0.10);

ANALYZE;