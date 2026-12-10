-- =====================================================================
-- mart/15_mart_queries.sql
-- Проверки целостности витрины и демонстрация SCD-2
-- =====================================================================
SET search_path TO gis, mart, public;

-- М1. Целостность: строки и суммы мер должны совпадать с OLTP один в один
SELECT (SELECT count(*) FROM mart.fact_logging_run)        AS fact_rows,
       (SELECT count(*) FROM gis.logging_run)               AS oltp_rows,
       (SELECT round(sum(recorded_m)) FROM mart.fact_logging_run) AS fact_meters,
       (SELECT round(sum(recorded_m)) FROM gis.logging_run)       AS oltp_meters,
       (SELECT round(sum(cost_rub)) FROM mart.fact_logging_run)   AS fact_cost,
       (SELECT round(sum(cost_rub)) FROM gis.logging_run)         AS oltp_cost;

-- М2. Сколько версий у скважин (ожидаем 1–4 версии, ~98.7% многоверсионных)
SELECT version_no, count(*) AS wells FROM mart.dim_well GROUP BY 1 ORDER BY 1;

-- М3. Точка во времени: фонд на 01.01.2023 против текущего.
--     Разница — скважины, которые тогда бурись/работали, а сейчас в другом статусе.
SELECT 'на 2023-01-01' AS snapshot, well_status, count(*) AS wells
FROM mart.dim_well
WHERE DATE '2023-01-01' BETWEEN effective_from AND effective_to
GROUP BY 2
UNION ALL
SELECT 'текущий', well_status, count(*) FROM mart.dim_well WHERE is_current GROUP BY 2
ORDER BY 1 DESC, 3 DESC;

-- М4. Корректность атрибуции: рейсы, попавшие в версию «В бурении», —
--     это в точности рейсы 12 скважин, которые до сих пор не введены.
SELECT dw.well_status AS version_status, count(*) AS runs
FROM mart.fact_logging_run f JOIN mart.dim_well dw ON dw.well_key = f.well_key
GROUP BY 1 ORDER BY 2 DESC;

SELECT count(*) AS runs_of_drilling_wells
FROM gis.logging_run r
JOIN gis.work_order o ON o.order_id = r.order_id
JOIN gis.well w ON w.well_id = o.well_id
WHERE w.well_status = 'В бурении';

-- М5. Пример ПНП-скважины: три версии и рейсы в каждой
SELECT dw.well_no, dw.version_no, dw.well_purpose, dw.well_status,
       dw.effective_from, dw.effective_to, dw.is_current,
       count(f.fact_key) AS runs_in_version
FROM mart.dim_well dw
LEFT JOIN mart.fact_logging_run f ON f.well_key = dw.well_key
WHERE dw.well_id = (SELECT well_id FROM mart.dim_well
                    GROUP BY well_id HAVING count(*) >= 3
                    ORDER BY well_id LIMIT 1)
GROUP BY dw.well_key
ORDER BY dw.version_no;

-- М6. Бизнес-агрегат уже на витрине: стоимость и брак по месторождениям и годам
-- (считаем удельную стоимость только по оплаченным рейсам, чтобы сходилось с Q4b)
SELECT d.year, w.field_name,
       count(*) AS runs,
       round(sum(f.cost_rub) / 1000000, 2) AS cost_mln_rub,
       round(sum(f.cost_rub)
             / nullif(sum(f.recorded_m) FILTER (WHERE f.cost_rub IS NOT NULL), 0), 2) AS rub_per_m,
       round(100.0 * count(*) FILTER (WHERE f.is_defect) / count(*), 2) AS defect_pct
FROM mart.fact_logging_run f
JOIN mart.dim_well w ON w.well_key = f.well_key
JOIN mart.dim_date d ON d.date_key = f.date_key
WHERE d.year >= 2025
GROUP BY d.year, w.field_name
ORDER BY d.year, w.field_name;