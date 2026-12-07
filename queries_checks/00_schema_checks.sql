-- 1. Таблицы и комментарии
SELECT table_name, obj_description(('gis.'||table_name)::regclass) AS comment
FROM information_schema.tables
WHERE table_schema = 'gis' ORDER BY table_name;

-- 2. Инвентаризация ограничений: PK / FK / CHECK / UNIQUE по таблицам
SELECT conrelid::regclass AS tbl, contype, count(*) AS cnt
FROM pg_constraint
WHERE connamespace = 'gis'::regnamespace
GROUP BY 1,2 ORDER BY 1,2;