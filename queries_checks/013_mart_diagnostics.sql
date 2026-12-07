-- Д1. Исходные атрибуты скважины 47
SELECT well_id, well_no, well_purpose, well_status, spud_date, commission_date
FROM gis.well WHERE well_id = 47;

-- Д2. Какими ДОЛЖНЫ быть даты версий по формулам из скрипта
SELECT w.well_id, w.well_purpose, w.well_status, w.spud_date, w.commission_date,
       (w.commission_date + 365 + (x.h2 % GREATEST(x.days_op - 365, 1))) AS conv_date_expected,
       (w.commission_date + 30  + (x.h2 % GREATEST(x.days_op - 30,  1))) AS late_date_expected
FROM gis.well w
CROSS JOIN LATERAL (
    SELECT GREATEST(CURRENT_DATE - w.commission_date - 60, 0) AS days_op,
           ('x' || substr(md5(w.well_id::text || '#scd2b'), 1, 7))::bit(28)::int AS h2
) x
WHERE w.well_id = 47;