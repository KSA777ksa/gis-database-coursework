-- =====================================================================
-- data/04_operational_tail
-- А) выравнивание загрузки бригад - убрано Б) оперативный хвост на текущую дату
-- Запускать после 03_generate_events.sql
-- =====================================================================
SET search_path TO gis, public;
SET max_parallel_workers_per_gather = 0;

-- ---------------------------------------------------------------------
-- Б1. Оперативные заказ-наряды (40 шт., 20.11–02.12.2026), статус 'В работе'
-- ---------------------------------------------------------------------
WITH ctr_arr AS (
    SELECT array_agg(contractor_id ORDER BY contractor_id) AS arr
    FROM contractor
    WHERE is_active AND contractor_id IN (SELECT contractor_id FROM crew WHERE is_active)
),
w AS (
    SELECT wl.well_id, wl.md_bottom_m, p.cdng_no,
           (row_number() OVER (ORDER BY wl.well_id))::int AS wn
    FROM well wl JOIN well_pad p ON p.pad_id = wl.pad_id
    WHERE wl.well_status = 'В работе' AND wl.well_purpose IN ('Добывающая','Нагнетательная')
),
pick AS (SELECT * FROM w WHERE wn % 17 = 3 ORDER BY wn LIMIT 40)
INSERT INTO work_order (order_no, well_id, planned_contractor_id, order_purpose, requested_by,
                        plan_start_date, plan_end_date, planned_cost_rub, order_status, created_at)
SELECT 'ПЗ-2026-ОП-' || lpad(p.wn::text, 4, '0'),
       p.well_id,
       ca.arr[1 + (p.wn % array_length(ca.arr, 1))],
       CASE WHEN p.wn % 2 = 0 THEN 'Контроль техсостояния' ELSE 'Плановое исследование фонда' END,
       'ЦДНГ-' || p.cdng_no || ', отдел геологии и разработки',
       DATE '2026-11-20' + (p.wn % 13),
       DATE '2026-11-20' + (p.wn % 13) + 10,
       round((120000 + p.md_bottom_m * 240)::numeric, 2),
       'В работе',
       (DATE '2026-11-20' + (p.wn % 13) - 15)::timestamp + make_interval(hours => 9)
FROM pick p CROSS JOIN ctr_arr ca;

-- Б2. Программа работ по новым заказам
INSERT INTO planned_method (order_id, method_id, planned_from_m, planned_to_m, is_mandatory)
SELECT o.order_id, m.method_id,
       round((w.md_bottom_m * pm.f_from)::numeric, 2),
       round((w.md_bottom_m * pm.f_to)::numeric, 2), pm.mandatory
FROM work_order o
JOIN well w ON w.well_id = o.well_id
JOIN (VALUES
 ('Контроль техсостояния','ГК',   true, 0.00,1.00),
 ('Контроль техсостояния','НГК',  true, 0.00,1.00),
 ('Контроль техсостояния','ТЕРМ', true, 0.00,1.00),
 ('Контроль техсостояния','ИНКЛ', false,0.00,1.00),
 ('Плановое исследование фонда','ГК',    true, 0.72,0.99),
 ('Плановое исследование фонда','НГК',   true, 0.72,0.99),
 ('Плановое исследование фонда','ННК-Т', true, 0.72,0.99),
 ('Плановое исследование фонда','ТЕРМ',  false,0.72,0.99)
) AS pm(purpose, mcode, mandatory, f_from, f_to) ON pm.purpose = o.order_purpose
JOIN logging_method m ON m.method_code = pm.mcode
WHERE o.order_no LIKE 'ПЗ-2026-ОП-%';

-- ---------------------------------------------------------------------
-- Б3. Рейсы хвоста: 50 шт., из них 10 «В работе» — по одному на РАЗНЫЕ бригады (started сегодня, finish/cost/accept = NULL)
-- ---------------------------------------------------------------------
WITH o AS (
    SELECT wo.order_id, wo.order_no, wo.order_purpose, wo.plan_start_date, wo.planned_contractor_id,
           w.md_bottom_m, f.field_code,
           (row_number() OVER (ORDER BY wo.order_id))::int AS k
    FROM work_order wo
    JOIN well w     ON w.well_id  = wo.well_id
    JOIN well_pad p ON p.pad_id   = w.pad_id
    JOIN field f    ON f.field_id = p.field_id
    WHERE wo.order_no LIKE 'ПЗ-2026-ОП-%'
),
crew_arr AS (
    SELECT array_agg(crew_id ORDER BY crew_id) AS all_crews FROM crew WHERE is_active
),
ctr_crew AS (
    SELECT contractor_id, array_agg(crew_id ORDER BY crew_id) AS crews
    FROM crew WHERE is_active GROUP BY contractor_id
),
ctr_tool AS (
    SELECT contractor_id, array_agg(tool_id ORDER BY tool_id) AS cx
    FROM logging_tool WHERE tool_kind = 'Комплексный' AND tool_status = 'В работе'
    GROUP BY contractor_id
),
o2 AS (   -- бригада назначается НА ЗАКАЗ; у 10 заказов с будущим WIP — разные бригады
    SELECT o.*,
           CASE WHEN o.k % 4 = 0
                THEN ca.all_crews[1 + ((o.k / 4 - 1) % array_length(ca.all_crews, 1))]
                ELSE cc.crews[1 + (('x' || substr(md5(o.order_no || '#crew'), 1, 7))::bit(28)::int
                                   % array_length(cc.crews, 1))]
           END AS crew_id
    FROM o
    CROSS JOIN crew_arr ca
    JOIN ctr_crew cc ON cc.contractor_id = o.planned_contractor_id
),
runs AS (
    SELECT o2.*, g.n AS run_no
    FROM o2 CROSS JOIN LATERAL generate_series(1, CASE WHEN o2.k % 4 = 0 THEN 2 ELSE 1 END) AS g(n)
),
base AS (
    SELECT r.*,
           (r.run_no = 2)                  AS is_wip,
           (r.run_no = 1 AND r.k % 7 = 0)  AS is_defect,
           CASE WHEN r.order_purpose = 'Контроль техсостояния' THEN 0::numeric
                ELSE round((r.md_bottom_m - 800)::numeric, 2) END AS d_from,
           CASE WHEN r.order_purpose = 'Контроль техсостояния' THEN r.md_bottom_m
                ELSE round((r.md_bottom_m - 20)::numeric, 2) END  AS d_to
    FROM runs r
),
fin AS (   -- прибор из парка фактической бригады; для одновременных WIP — разные приборы
    SELECT b.*, cr.contractor_id AS act_ctr,
           row_number() OVER (PARTITION BY b.is_wip, cr.contractor_id
                              ORDER BY b.order_id, b.run_no) AS tool_seq
    FROM base b JOIN crew cr ON cr.crew_id = b.crew_id
)
INSERT INTO logging_run (order_id, crew_id, tool_id, run_no, run_type, hole_condition,
                         started_at, finished_at, depth_from_m, depth_to_m, npt_hours,
                         run_status, defect_reason, cost_rub, accepted_at, las_file_path, qc_note)
SELECT f.order_id, f.crew_id,
       ct.cx[1 + ((f.tool_seq - 1) % array_length(ct.cx, 1))],
       f.run_no,
       CASE WHEN f.run_no = 1 THEN 'Основной'
            WHEN f.k % 7 = 0  THEN 'Повторный' ELSE 'Контрольный' END,
       'Обсаженный',
       CASE WHEN f.is_wip THEN CURRENT_DATE::timestamp + make_interval(hours => 6 + (f.k % 6))
            ELSE f.plan_start_date::timestamp + make_interval(hours => 8 + (f.k % 8)) END,
       CASE WHEN f.is_wip THEN NULL
            ELSE f.plan_start_date::timestamp + make_interval(hours => 8 + (f.k % 8))
                 + make_interval(secs => ((4 + (f.d_to - f.d_from) / 400.0) * 3600)::float8) END,
       f.d_from, f.d_to,
       CASE WHEN f.is_defect THEN 6.50 ELSE 0 END,
       CASE WHEN f.is_wip THEN 'В работе' WHEN f.is_defect THEN 'Брак' ELSE 'Принят' END,
       CASE WHEN f.is_defect THEN 'Помехи/шумы' END,
       CASE WHEN NOT f.is_wip AND NOT f.is_defect
            THEN round((45000 + (f.d_to - f.d_from) * 130)::numeric, 2) END,
       CASE WHEN NOT f.is_wip AND NOT f.is_defect
            THEN LEAST(f.plan_start_date + 3, CURRENT_DATE) END,
       CASE WHEN f.is_wip THEN NULL
            ELSE '/gis_archive/' || f.field_code || '/2026/' || f.order_no || '_R' || f.run_no || '.las' END,
       CASE WHEN f.is_wip THEN NULL
            WHEN f.is_defect THEN 'Повышенный уровень помех по гамма-каналу, материал забракован ОТК. Интервал '
                                  || f.d_from::text || '–' || f.d_to::text || ' м.'
            ELSE 'Материал принят в полном объёме, замечаний нет.' END
FROM fin f
JOIN ctr_tool ct ON ct.contractor_id = f.act_ctr
ORDER BY 7;   -- 7-я колонка = started_at: дописываем в конец хронологии (BRIN не ломается)

-- Б4. Кривые по завершённым оперативным рейсам
INSERT INTO run_curve (run_id, curve_mnemonic, method_id, measure_unit,
                       depth_from_m, depth_to_m, sample_step_m, point_count, curve_quality)
SELECT r.run_id, v.mnemonic, m.method_id, v.unit,
       r.depth_from_m, r.depth_to_m, m.standard_step_m,
       ((r.depth_to_m - r.depth_from_m) / m.standard_step_m)::int + 1,
       CASE WHEN r.run_status = 'Брак' THEN 'Брак' ELSE 'Годен' END
FROM logging_run r
JOIN work_order o ON o.order_id = r.order_id
JOIN (VALUES ('ГК','GR','мкР/ч'), ('НГК','NGK','у.е.'), ('ННК-Т','NKTS','у.е.'),
             ('ННК-Т','NKTL','у.е.'), ('ТЕРМ','TEMP','°C')) AS v(mcode, mnemonic, unit) ON true
JOIN logging_method m ON m.method_code = v.mcode
WHERE o.order_no LIKE 'ПЗ-2026-ОП-%' AND r.run_status <> 'В работе';

ANALYZE;