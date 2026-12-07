-- ============================================================================
-- queries_checks/014_normalization_demo.sql
-- Демонстрация аномалий вставки/обновления/удаления и разложения 1НФ -> 3НФ
-- для пункта 4. Работает в отдельной схеме demo и НЕ трогает боевую схему gis.
-- Запускать целиком, одной сессией. 
-- Разделы 3 и 5 (вставка/удаление) обёрнуты в BEGIN ... ROLLBACK.
-- Раздел 4 (обновление) вносит ПОСТОЯННОЕ исправление: это намеренно, 
-- чтобы показать, как трудоёмко исправлять аномалию в 0НФ/1НФ (правим все строки).
-- После этого данные чистые и пригодны для разложения в 3НФ.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- Раздел 0. Подготовка: отдельная схема
-- ----------------------------------------------------------------------------
CREATE SCHEMA IF NOT EXISTS demo;
SET search_path TO demo, public;

DROP TABLE IF EXISTS demo.j3_run_method, demo.j3_run, demo.j3_order, demo.j3_method,
                     demo.j3_crew, demo.j3_contractor, demo.j3_well, demo.j3_pad,
                     demo.j3_field, demo.j2_run_method, demo.j2_run, demo.j2_method,
                     demo.j2_order, demo.journal_1nf, demo.raw_journal_unf CASCADE;

-- ----------------------------------------------------------------------------
-- Раздел 1. Исходная денормализованная таблица (0НФ): методы, единицы и метраж
-- заданы повторяющимися группами через ';'. Это «журнал работ партии» из Excel.
-- CHECK защищает от разной длины списков: многоаргументный unnest при разной
-- длине молча дополняет строки NULL'ами, поэтому без CHECK ошибка ввода
-- осталась бы незамеченной.
-- ----------------------------------------------------------------------------
CREATE TABLE demo.raw_journal_unf (
    order_no        text,   run_no          integer, well_no  text, pad_no integer,
    field_name      text,   license_holder  text,    order_purpose text,
    contractor_name text,   crew_code       text,    chief_name text,
    started_at      timestamp, hole_condition text,  run_status text,
    defect_reason   text,   cost_rub        numeric,
    methods         text,   units           text,    footage_m text,
    CONSTRAINT chk_lists_equal_len CHECK (
        cardinality(string_to_array(methods,  ';')) = cardinality(string_to_array(units,    ';'))
    AND cardinality(string_to_array(methods,  ';')) = cardinality(string_to_array(footage_m,';'))
    )
);

INSERT INTO demo.raw_journal_unf VALUES
('ПЗ-2025-000812',1,'3124Н',5,'Вынгапуровское','ООО «Газпромнефть-Ноябрьскнефтегаз»','Контроль техсостояния','ООО «ТНГ-Групп»','Партия №1','Сафин Р. И.','2025-03-14 09:00','Обсаженный','Принят',NULL,245800.00,'ГК;НГК;ННК-Т;ТЕРМ','мкР/ч;у.е.;у.е.;°C','2840;2840;2840;2840'),
('ПЗ-2025-000812',2,'3124Н',5,'Вынгапуровское','ООО «Газпромнефть-Ноябрьскнефтегаз»','Контроль техсостояния','ООО «ТНГ-Групп»','Партия №1','Сафин Р. И.','2025-03-14 15:00','Обсаженный','Принят',NULL,41200.00,'ИНКЛ','градус','2840'),
('ПЗ-2025-000837',1,'1507Г',12,'Приобское','ООО «Газпромнефть-Хантос»','Исследование при бурении','АО «Тверьгеофизика»','Бригада №14','Никитин В. О.','2025-04-02 08:00','Открытый ствол','Принят частично','Помехи/шумы',412300.00,'ГК;АК;БК;МБК;ВИКИЗ','мкР/ч;мкс/м;Ом·м;Ом·м;Ом·м','1720;1720;1720;1720;1720'),
('ПЗ-2025-000902',1,'2088',3,'Царичанское','ООО «Газпромнефть-Восток»','Плановое исследование фонда','ООО «Сургутнефтегеофизика»','Партия №2','Хайруллин Р. З.','2025-05-18 10:00','Обсаженный','Принят частично','Некачественная калибровка',198400.00,'ГК;НГК;ТЕРМ','мкР/ч;у.е.;°C','1960;1960;1960'),
('ПЗ-2025-000955',1,'3124Н',5,'Вынгапуровское','ООО «Газпромнефть-Ноябрьскнефтегаз»','Оценка после КРС','ООО «ТНГ-Групп»','Партия №1','Сафин Р. И.','2025-06-21 09:00','Обсаженный','Брак','Прихват прибора',NULL,'ГК;ННК-Т','мкР/ч;у.е.','2840;2840'),
('ПЗ-2025-000955',2,'3124Н',5,'Вынгапуровское','ООО «Газпромнефть-Ноябрьскнефтегаз»','Оценка после КРС','ООО «ТНГ-Групп»','Партия №1','Сафин Р. И.','2025-06-22 08:00','Обсаженный','Принят',NULL,262100.00,'ГК;ННК-Т;ТЕРМ;ИНКЛ','мкР/ч;у.е.;°C;градус','2840;2840;2840;2840'),
('ПЗ-2025-001041',1,'4512',17,'Приобское','ООО «Газпром Нефть-Хантос»','Плановое исследование фонда','АО «Тверьгеофизика»','Бригада №12','Ершов Д. А.','2025-07-09 09:00','Обсаженный','Принят',NULL,231700.00,'ГК;НГК;ННК-Т','мкР/ч;у.е.;у.е.','2790;2790;2790'),
('ПЗ-2025-001041',2,'4512',17,'Приобское','ООО «Газпромнефть-Хантос»','Плановое исследование фонда','АО «Тверьгеофизика»','Бригада №12','Ершов Д. А.','2025-07-09 14:00','Обсаженный','Принят',NULL,38900.00,'ИНКЛ','градус','2790'),
('ПЗ-2025-001103',1,'1507Г',12,'Приобское','ООО «Газпромнефть-Хантос»','Ввод после ГРП','АО «Тверьгеофизика»','Бригада №14','Никитин В. О.','2025-08-30 08:00','Обсаженный','Принят',NULL,214600.00,'ГК;НГК;ТЕРМ','мкР/ч;у.е.;°C','2960;2960;2960'),
('ПЗ-2026-000144',1,'3124Н',5,'Вынгапуровское','ООО «Газпромнефть-Ноябрьскнефтегаз»','Контроль техсостояния','ООО «ТНГ-Групп»','Партия №1','Сафин Р. И.','2026-02-10 09:00','Обсаженный','Принят',NULL,251300.00,'ГК;НГК;ННК-Т;ТЕРМ','мкР/ч;у.е.;у.е.;°C','2840;2840;2840;2840'),
('ПЗ-2026-000144',2,'3124Н',5,'Вынгапуровское','ООО «Газпромнефть-Ноябрьскнефтегаз»','Контроль техсостояния','ООО «ТНГ-Групп»','Партия №1','Сафин Р. И.','2026-02-10 15:00','Обсаженный','В работе',NULL,NULL,'ИНКЛ','градус','2840');

-- ----------------------------------------------------------------------------
-- Раздел 2. Приведение к 1НФ: разворачиваем повторяющиеся группы по позициям.
-- Было 11 строк -> становится 31 (по одной на каждый метод каждого рейса).
-- ----------------------------------------------------------------------------
CREATE TABLE demo.journal_1nf AS
SELECT r.order_no, r.run_no, r.well_no, r.pad_no, r.field_name, r.license_holder,
       r.order_purpose, r.contractor_name, r.crew_code, r.chief_name, r.started_at,
       r.hole_condition, r.run_status, r.defect_reason, r.cost_rub,
       m.method_code, m.unit, m.footage_m::numeric AS footage_m
FROM demo.raw_journal_unf r
CROSS JOIN LATERAL unnest(string_to_array(r.methods,';'),
                          string_to_array(r.units,';'),
                          string_to_array(r.footage_m,';'))
                 AS m(method_code, unit, footage_m);

SELECT (SELECT count(*) FROM demo.raw_journal_unf) AS unf_rows,
       (SELECT count(*) FROM demo.journal_1nf)     AS nf1_rows;   -- ожидается 11 и 31

-- ----------------------------------------------------------------------------
-- Раздел 3. АНОМАЛИЯ ВСТАВКИ: подрядчика нельзя добавить без рейса
-- ----------------------------------------------------------------------------
BEGIN;
INSERT INTO demo.journal_1nf
    (order_no, run_no, well_no, pad_no, field_name, license_holder, order_purpose,
     contractor_name, crew_code, chief_name, started_at, hole_condition, run_status,
     defect_reason, cost_rub, method_code, unit, footage_m)
VALUES (NULL, NULL, NULL, NULL, NULL, NULL, NULL,
        'ООО «Башнефтегеофизика»', 'Партия №9', 'Иванов И. И.',
        NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL);
SELECT * FROM demo.journal_1nf WHERE contractor_name = 'ООО «Башнефтегеофизика»';
ROLLBACK;

-- ----------------------------------------------------------------------------
-- Раздел 4. АНОМАЛИЯ ОБНОВЛЕНИЯ: противоречие уже в данных, правка бьёт по всем строкам
-- ----------------------------------------------------------------------------
SELECT field_name, license_holder, count(*) AS rows_cnt
FROM demo.journal_1nf
WHERE field_name = 'Приобское'
GROUP BY field_name, license_holder
ORDER BY license_holder;    -- 2 строки: видно противоречие написания

UPDATE demo.journal_1nf
SET license_holder = 'ООО «Газпромнефть-Хантос»'
WHERE field_name = 'Приобское';

SELECT count(DISTINCT license_holder) AS distinct_holders
FROM demo.journal_1nf WHERE field_name = 'Приобское';   -- теперь 1

-- ----------------------------------------------------------------------------
-- Раздел 5. АНОМАЛИЯ УДАЛЕНИЯ: вместе с рейсами исчезает скважина и куст
-- ----------------------------------------------------------------------------
BEGIN;
SELECT count(*) AS rows_before FROM demo.journal_1nf WHERE well_no = '4512';  -- 4
DELETE FROM demo.journal_1nf WHERE well_no = '4512';
SELECT count(*) AS rows_after FROM demo.journal_1nf WHERE well_no = '4512';   -- 0
SELECT count(*) AS pad17_left FROM demo.journal_1nf WHERE pad_no = 17;        -- 0
ROLLBACK;

-- ----------------------------------------------------------------------------
-- Раздел 6. Разложение до 2НФ: устраняем частичные зависимости от составного ключа
-- ----------------------------------------------------------------------------
CREATE TABLE demo.j2_order AS
SELECT DISTINCT order_no, well_no, pad_no, field_name, license_holder, order_purpose
FROM demo.journal_1nf;

CREATE TABLE demo.j2_run AS
SELECT DISTINCT order_no, run_no, contractor_name, crew_code, chief_name,
       started_at, hole_condition, run_status, defect_reason, cost_rub
FROM demo.journal_1nf;

CREATE TABLE demo.j2_method AS
SELECT DISTINCT method_code, unit FROM demo.journal_1nf;

CREATE TABLE demo.j2_run_method AS
SELECT DISTINCT order_no, run_no, method_code, footage_m FROM demo.journal_1nf;

-- ----------------------------------------------------------------------------
-- Раздел 7. Разложение до 3НФ: собираем строго из таблиц 2НФ (честная цепочка)
-- ----------------------------------------------------------------------------
CREATE TABLE demo.j3_field (
    field_name     text PRIMARY KEY,
    license_holder text NOT NULL
);
INSERT INTO demo.j3_field SELECT DISTINCT field_name, license_holder FROM demo.j2_order;

CREATE TABLE demo.j3_pad (
    pad_no     integer,
    field_name text NOT NULL REFERENCES demo.j3_field(field_name),
    PRIMARY KEY (pad_no, field_name)
);
INSERT INTO demo.j3_pad SELECT DISTINCT pad_no, field_name FROM demo.j2_order;

CREATE TABLE demo.j3_well (
    well_no    text PRIMARY KEY,
    pad_no     integer NOT NULL,
    field_name text NOT NULL,
    FOREIGN KEY (pad_no, field_name) REFERENCES demo.j3_pad(pad_no, field_name)
);
INSERT INTO demo.j3_well SELECT DISTINCT well_no, pad_no, field_name FROM demo.j2_order;

CREATE TABLE demo.j3_contractor (contractor_name text PRIMARY KEY);
INSERT INTO demo.j3_contractor SELECT DISTINCT contractor_name FROM demo.j2_run;

CREATE TABLE demo.j3_crew (
    crew_code       text PRIMARY KEY,
    chief_name      text NOT NULL,
    contractor_name text NOT NULL REFERENCES demo.j3_contractor(contractor_name)
);
INSERT INTO demo.j3_crew SELECT DISTINCT crew_code, chief_name, contractor_name FROM demo.j2_run;

CREATE TABLE demo.j3_method (method_code text PRIMARY KEY, unit text NOT NULL);
INSERT INTO demo.j3_method SELECT method_code, unit FROM demo.j2_method;

CREATE TABLE demo.j3_order (
    order_no      text PRIMARY KEY,
    well_no       text NOT NULL REFERENCES demo.j3_well(well_no),
    order_purpose text NOT NULL
);
INSERT INTO demo.j3_order SELECT DISTINCT order_no, well_no, order_purpose FROM demo.j2_order;

CREATE TABLE demo.j3_run (
    order_no       text NOT NULL REFERENCES demo.j3_order(order_no),
    run_no         integer NOT NULL,
    crew_code      text NOT NULL REFERENCES demo.j3_crew(crew_code),
    started_at     timestamp,
    hole_condition text, run_status text, defect_reason text, cost_rub numeric,
    PRIMARY KEY (order_no, run_no)
);
INSERT INTO demo.j3_run
SELECT DISTINCT order_no, run_no, crew_code, started_at, hole_condition,
       run_status, defect_reason, cost_rub FROM demo.j2_run;

CREATE TABLE demo.j3_run_method (
    order_no    text NOT NULL,
    run_no      integer NOT NULL,
    method_code text NOT NULL REFERENCES demo.j3_method(method_code),
    footage_m   numeric,
    PRIMARY KEY (order_no, run_no, method_code),
    FOREIGN KEY (order_no, run_no) REFERENCES demo.j3_run(order_no, run_no)
);
INSERT INTO demo.j3_run_method SELECT order_no, run_no, method_code, footage_m FROM demo.j2_run_method;

SELECT 'j3_field' AS t, count(*) FROM demo.j3_field
UNION ALL SELECT 'j3_pad',        count(*) FROM demo.j3_pad
UNION ALL SELECT 'j3_well',       count(*) FROM demo.j3_well
UNION ALL SELECT 'j3_contractor', count(*) FROM demo.j3_contractor
UNION ALL SELECT 'j3_crew',       count(*) FROM demo.j3_crew
UNION ALL SELECT 'j3_method',     count(*) FROM demo.j3_method
UNION ALL SELECT 'j3_order',      count(*) FROM demo.j3_order
UNION ALL SELECT 'j3_run',        count(*) FROM demo.j3_run
UNION ALL SELECT 'j3_run_method', count(*) FROM demo.j3_run_method;

-- ----------------------------------------------------------------------------
-- Раздел 8. Те же операции в 3НФ — аномалии исчезли
-- ----------------------------------------------------------------------------
BEGIN;
INSERT INTO demo.j3_contractor (contractor_name) VALUES ('ООО «Башнефтегеофизика»');
SELECT * FROM demo.j3_contractor WHERE contractor_name LIKE '%Башнефтегеофизика%';
ROLLBACK;

BEGIN;
UPDATE demo.j3_field SET license_holder = 'ПАО «Газпром нефть»' WHERE field_name = 'Приобское';
SELECT field_name, license_holder FROM demo.j3_field WHERE field_name = 'Приобское';
ROLLBACK;

BEGIN;
DELETE FROM demo.j3_run_method
WHERE order_no IN (SELECT order_no FROM demo.j3_order WHERE well_no = '4512');
DELETE FROM demo.j3_run
WHERE order_no IN (SELECT order_no FROM demo.j3_order WHERE well_no = '4512');
SELECT * FROM demo.j3_well WHERE well_no = '4512';   -- скважина на месте
ROLLBACK;

-- ----------------------------------------------------------------------------
-- Раздел 9. Уборка (раскомментировать, когда демо больше не нужно)
-- ----------------------------------------------------------------------------
-- DROP SCHEMA demo CASCADE;

RESET search_path;