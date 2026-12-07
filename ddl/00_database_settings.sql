-- Выполнять, подключившись к БД gis_db от пользователя postgres.
-- После выполнения ПЕРЕПОДКЛЮЧИТЬ сессию DBeaver (настройки применяются к новым сессиям).

ALTER DATABASE gis_db SET timezone = 'Asia/Yekaterinburg';   -- UTC+5: ХМАО, ЯНАО, Оренбург
ALTER DATABASE gis_db SET search_path = gis, mart, public;

COMMENT ON DATABASE gis_db IS 'Курсовая: БД проведения и приёмки ГИС по месторождениям';

CREATE SCHEMA IF NOT EXISTS mart;
COMMENT ON SCHEMA mart IS 'Витрина Кимбалла: fact_logging_run + dim_well (SCD-2), dim_date, dim_contractor';