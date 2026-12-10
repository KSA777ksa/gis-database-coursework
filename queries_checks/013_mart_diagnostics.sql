-- Д1. Исходные атрибуты скважины 47
SELECT well_id, well_no, well_purpose, well_status, spud_date, commission_date
FROM gis.well WHERE well_id = 47;

/*-- Д2. Какими ДОЛЖНЫ быть даты версий по формулам из скрипта
SELECT w.well_id, w.well_purpose, w.well_status, w.spud_date, w.commission_date,
       (w.commission_date + 365 + (x.h2 % GREATEST(x.days_op - 365, 1))) AS conv_date_expected,
       (w.commission_date + 30  + (x.h2 % GREATEST(x.days_op - 30,  1))) AS late_date_expected
FROM gis.well w
CROSS JOIN LATERAL (
    SELECT GREATEST(CURRENT_DATE - w.commission_date - 60, 0) AS days_op,
           ('x' || substr(md5(w.well_id::text || '#scd2b'), 1, 7))::bit(28)::int AS h2
) x
WHERE w.well_id = 47;*/

-- Д2. Даты версий по формулам 14_mart_populate.sql (скважина 47)
WITH s AS (
  SELECT w.well_id, w.well_purpose, w.well_status, w.spud_date, w.commission_date,
         GREATEST(CURRENT_DATE - w.commission_date - 60, 0) AS days_op,
         ('x'||substr(md5(w.well_id::text||'#scd2a'),1,7))::bit(28)::int AS h1,
         ('x'||substr(md5(w.well_id::text||'#scd2b'),1,7))::bit(28)::int AS h2,
         ('x'||substr(md5(w.well_id::text||'#scd2c'),1,7))::bit(28)::int AS h3
  FROM gis.well w WHERE w.well_id = 47
), l AS (
  SELECT s.*,
         (s.well_status IN ('Бездействующая','В консервации','Ликвидирована')
          AND s.commission_date IS NOT NULL AND s.days_op > 120) AS has_late,
         CASE WHEN s.well_status IN ('Бездействующая','В консервации','Ликвидирована')
               AND s.commission_date IS NOT NULL AND s.days_op > 120
              THEN s.commission_date + 30 + (s.h2 % GREATEST(s.days_op - 30, 1)) END AS late_date
  FROM s
), c AS (
  SELECT l.*,
         (CASE WHEN l.has_late THEN l.late_date - 30 ELSE CURRENT_DATE - 60 END)
           - (l.commission_date + 365) AS conv_window,
         (l.well_purpose = 'Нагнетательная' AND l.commission_date IS NOT NULL
          AND l.h1 % 2 = 0
          AND ((CASE WHEN l.has_late THEN l.late_date - 30 ELSE CURRENT_DATE - 60 END)
               - (l.commission_date + 365)) > 0) AS was_converted
  FROM l
)
SELECT c.well_id, c.well_purpose, c.well_status, c.spud_date, c.commission_date,
       CASE WHEN c.was_converted
            THEN c.commission_date + 365 + (c.h3 % c.conv_window) END AS conv_date_expected,
       c.late_date AS late_date_expected
FROM c;