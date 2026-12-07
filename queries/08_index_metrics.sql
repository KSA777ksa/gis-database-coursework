SET search_path TO gis, public;

-- М1. Размеры: heap / индексы / итого по топ-5 таблицам
SELECT relname,
       pg_size_pretty(pg_relation_size(relid))       AS heap,
       pg_size_pretty(pg_indexes_size(relid))        AS indexes,
       pg_size_pretty(pg_total_relation_size(relid)) AS total
FROM pg_stat_user_tables
WHERE schemaname = 'gis'
ORDER BY pg_total_relation_size(relid) DESC LIMIT 5;

-- М2. Какие индексы реально использовались (после pg_stat_reset)
SELECT indexrelname,
       pg_size_pretty(pg_relation_size(indexrelid)) AS size,
       idx_scan, idx_tup_read, idx_tup_fetch
FROM pg_stat_user_indexes
WHERE schemaname = 'gis'
ORDER BY idx_scan DESC, pg_relation_size(indexrelid) DESC;

-- М3. Обоснование BRIN: корреляция с физическим порядком
SELECT corr(run_id::float8, extract(epoch from started_at)::float8) AS corr_started_at,
       corr(run_id::float8, cost_rub::float8)                       AS corr_cost_rub
FROM logging_run;

-- М4. Финальное распределение статусов (для README)
SELECT run_status, count(*) AS runs,
       round(100.0 * count(*) / sum(count(*)) OVER (), 2) AS pct
FROM logging_run GROUP BY 1 ORDER BY 2 DESC;