-- Служебный: снятие 5 рабочих индексов для замера baseline "до".
-- После замеров индексы возвращаются скриптом ddl/06_indexes.sql.
DROP INDEX IF EXISTS gis.ix_work_order_well;
DROP INDEX IF EXISTS gis.ix_run_curve_method_quality;
DROP INDEX IF EXISTS gis.ix_run_defect_crew_time;
DROP INDEX IF EXISTS gis.ix_run_started_brin;
DROP INDEX IF EXISTS gis.ix_run_qc_note_gin;
ANALYZE gis.work_order; ANALYZE gis.run_curve; ANALYZE gis.logging_run;