SET search_path TO gis, public;

-- ОПЫТ 1: BRIN против B-tree на одном и том же поле — цена размера
CREATE INDEX IF NOT EXISTS ix_run_started_btree ON logging_run USING btree (started_at);
ANALYZE logging_run;

SELECT indexrelname, pg_size_pretty(pg_relation_size(indexrelid)) AS size
FROM pg_stat_user_indexes
WHERE indexrelname IN ('ix_run_started_btree','ix_run_started_brin');

EXPLAIN (ANALYZE, BUFFERS)
SELECT count(*) AS runs, round(sum(recorded_m)) AS meters
FROM logging_run
WHERE started_at >= '2025-06-01'::timestamptz AND started_at < '2025-06-08'::timestamptz;

DROP INDEX ix_run_started_btree;

-- ОПЫТ 2 (отрицательный контроль): BRIN по НЕкоррелированному полю бесполезен
CREATE INDEX IF NOT EXISTS ix_run_cost_brin
    ON logging_run USING brin (cost_rub) WITH (pages_per_range = 32);
ANALYZE logging_run;

EXPLAIN (ANALYZE, BUFFERS)
SELECT count(*) FROM logging_run WHERE cost_rub BETWEEN 240000 AND 245000;

DROP INDEX ix_run_cost_brin;
ANALYZE logging_run;