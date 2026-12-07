-- =====================================================================
-- ddl/06_indexes.sql
-- 5 индексов под конкретные пути доступа.
-- В продуктиве создавались бы CREATE INDEX CONCURRENTLY (без блокировки записи).
-- =====================================================================
SET search_path TO gis, public;

-- IX1: FK без индекса. Селективность ~16 строк из 11 194 (0.14%)
CREATE INDEX IF NOT EXISTS ix_work_order_well
    ON work_order USING btree (well_id);
COMMENT ON INDEX ix_work_order_well IS
    'B-tree по FK well_id: история заказ-нарядов скважины, соединение well -> work_order';

-- IX2: составной. Метод (~2% строк) + качество (~5%) -> ~0.1% строк
CREATE INDEX IF NOT EXISTS ix_run_curve_method_quality
    ON run_curve USING btree (method_id, curve_quality);
COMMENT ON INDEX ix_run_curve_method_quality IS
    'Составной B-tree: полнота комплекса и брак в разрезе метода ГИС; покрывает FK method_id';

-- IX3: частичный составной. В индексе только 2 978 из 22 761 (13.1%)
CREATE INDEX IF NOT EXISTS ix_run_defect_crew_time
    ON logging_run USING btree (crew_id, started_at)
    WHERE run_status IN ('Брак','Принят частично');
COMMENT ON INDEX ix_run_defect_crew_time IS
    'Частичный составной B-tree: оперативный разбор брака бригады за период; индекс в 7 раз меньше полного';

-- IX4: BRIN. Обоснован физической упорядоченностью (контролируется гейтом: corr >= 0.99)
CREATE INDEX IF NOT EXISTS ix_run_started_brin
    ON logging_run USING brin (started_at) WITH (pages_per_range = 32);
COMMENT ON INDEX ix_run_started_brin IS
    'BRIN по времени начала рейса: диапазонные выборки за период; данные вставлены в хронологии';

-- IX5: GIN по выражению + частичный (индексируем только 23% строк с текстом)
CREATE INDEX IF NOT EXISTS ix_run_qc_note_gin
    ON logging_run USING gin (to_tsvector('russian', qc_note))
    WHERE qc_note IS NOT NULL;
COMMENT ON INDEX ix_run_qc_note_gin IS
    'GIN по русскому полнотекстовому представлению заключения ОТК; частичный — только непустые заключения';

ANALYZE work_order;
ANALYZE run_curve;
ANALYZE logging_run;