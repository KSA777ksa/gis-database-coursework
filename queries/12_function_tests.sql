-- =====================================================================
-- queries/12_function_tests.sql
-- Тестовые вызовы функции качества подрядчика (п. 9)
-- =====================================================================
SET search_path TO gis, public;

-- T1. Нормальный случай: ТНГ-Групп, 2025–2026.
--     Ожидание: полная строка метрик, качество ~80.
SELECT * FROM gis.f_contractor_quality(
    (SELECT contractor_id FROM gis.contractor WHERE contractor_name = 'ООО «ТНГ-Групп»'),
    '2025-01-01', '2027-01-01');

-- T2. Худшее качество: Тверьгеофизика.
--     Ожидание: минимальный quality_score среди активных подрядчиков,
--     вердикт «Требует контроля» или ниже.
SELECT * FROM gis.f_contractor_quality(
    (SELECT contractor_id FROM gis.contractor WHERE contractor_name = 'АО «Тверьгеофизика»'),
    '2025-01-01', '2027-01-01');

-- T3. Граничный случай №1: подрядчик без рейсов (Печора).
--     Ожидание: runs_total = 0, все доли и рейтинг NULL,
--     вердикт «Нет данных для оценки», ошибки деления на ноль нет.
SELECT * FROM gis.f_contractor_quality(
    (SELECT contractor_id FROM gis.contractor WHERE contractor_name = 'ООО «Печоранипинефтегеофизика»'),
    '2025-01-01', '2027-01-01');

-- T4. Граничный случай №2: пустой период у реального подрядчика (до горизонта данных).
--     Ожидание: тот же результат, что в T3.
SELECT * FROM gis.f_contractor_quality(
    (SELECT contractor_id FROM gis.contractor WHERE contractor_name = 'ООО «ТНГ-Групп»'),
    '2018-01-01', '2018-12-31');

-- T5. Малая выборка: две недели.
--     Ожидание: вердикт с припиской «(выборка мала: N завершённых рейсов)».
SELECT * FROM gis.f_contractor_quality(
    (SELECT contractor_id FROM gis.contractor WHERE contractor_name = 'ООО «Когалымнефтегеофизика»'),
    '2026-06-01', '2026-06-15');

-- T6. Граничный случай №3: в периоде ТОЛЬКО рейсы «В работе» (06.12.2026).
--     Ожидание: runs_total = 4, runs_finished = 0, defect_pct = NULL,
--     quality_score = NULL, вердикт «Оценка невозможна…» — деление на ноль не произошло.
SELECT * FROM gis.f_contractor_quality(
    (SELECT contractor_id FROM gis.contractor WHERE contractor_name = 'ООО «ТНГ-Групп»'),
    '2026-12-06', '2026-12-07');

-- T7. Ошибка: несуществующий подрядчик. Ожидание: «не найден».
DO $$
BEGIN
    PERFORM * FROM gis.f_contractor_quality(999, '2025-01-01', '2027-01-01');
    RAISE NOTICE 'T7 FAIL: исключение не возникло';
EXCEPTION WHEN raise_exception THEN
    RAISE NOTICE 'T7 OK: %', SQLERRM;
END $$;

-- T8. Ошибка: инверсия дат. Ожидание: «Некорректный период».
DO $$
BEGIN
    PERFORM * FROM gis.f_contractor_quality(1, '2027-01-01', '2025-01-01');
    RAISE NOTICE 'T8 FAIL: исключение не возникло';
EXCEPTION WHEN raise_exception THEN
    RAISE NOTICE 'T8 OK: %', SQLERRM;
END $$;

-- T9. Ошибка: NULL-параметр. Ожидание: «получен NULL».
DO $$
BEGIN
    PERFORM * FROM gis.f_contractor_quality(NULL, '2025-01-01', '2027-01-01');
    RAISE NOTICE 'T9 FAIL: исключение не возникло';
EXCEPTION WHEN raise_exception THEN
    RAISE NOTICE 'T9 OK: %', SQLERRM;
END $$;

-- T10. Использование функции в отчёте: рейтинг всех подрядчиков.
--      Ожидание: 6 строк; Печора в конце с NULL-рейтингом (NULLS LAST);
--      Тверьгеофизика — последняя из оцениваемых.
SELECT q.*
FROM gis.contractor c
CROSS JOIN LATERAL gis.f_contractor_quality(c.contractor_id, '2025-01-01', '2027-01-01') q
ORDER BY q.quality_score DESC NULLS LAST;