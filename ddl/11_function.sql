-- =====================================================================
-- ddl/11_function.sql
-- Интегральный показатель качества подрядчика за период (п. 9).
-- Вырастает из бизнес-вопроса №2 и запроса Q2.
-- Формула рейтинга: 100 - 2*доля_брака,% - 5*НПВ_на_1000м - 1*доля_повторных,%
-- =====================================================================
CREATE OR REPLACE FUNCTION gis.f_contractor_quality(
    p_contractor_id integer,
    p_date_from     date,
    p_date_to       date
)
RETURNS TABLE (
    contractor_name text,
    runs_total      bigint,
    runs_finished   bigint,
    defects         bigint,
    defect_pct      numeric,
    npt_hours       numeric,
    meters          numeric,
    npt_per_1000m   numeric,
    repeat_pct      numeric,
    avg_cost_rub    numeric,
    quality_score   numeric,
    verdict         text
)
LANGUAGE plpgsql
STABLE
SET search_path = gis, public
AS $fn$
DECLARE
    -- весовые коэффициенты рейтинга (документированы в README)
    c_w_defect CONSTANT numeric := 2.0;
    c_w_npt    CONSTANT numeric := 5.0;
    c_w_repeat CONSTANT numeric := 1.0;

    v_name       text;
    v_runs       bigint;
    v_finished   bigint;
    v_defects    bigint;
    v_repeats    bigint;
    v_npt        numeric;
    v_meters     numeric;
    v_avg_cost   numeric;
    v_defect_pct numeric;
    v_repeat_pct numeric;
    v_npt_1000   numeric;
    v_score      numeric;
BEGIN
    ------------------------------------------------------------------
    -- 1. Валидация входных параметров: падаем сразу и с понятным текстом
    ------------------------------------------------------------------
    IF p_contractor_id IS NULL OR p_date_from IS NULL OR p_date_to IS NULL THEN
        RAISE EXCEPTION 'Все три параметра обязательны: получен NULL';
    END IF;
    IF p_date_from > p_date_to THEN
        RAISE EXCEPTION 'Некорректный период: дата начала % позже даты окончания %',
                        p_date_from, p_date_to;
    END IF;

    SELECT c.contractor_name INTO v_name
    FROM gis.contractor c
    WHERE c.contractor_id = p_contractor_id;

    IF v_name IS NULL THEN
        RAISE EXCEPTION 'Подрядчик с contractor_id=% не найден', p_contractor_id;
    END IF;

    ------------------------------------------------------------------
    -- 2. Агрегация за период.
    --    avg(cost_rub) игнорирует NULL по определению: неоплачиваемые рейсы
    --    (брак, в работе) не искажают среднюю стоимость принятого рейса.
    ------------------------------------------------------------------
    SELECT count(*),
           count(*) FILTER (WHERE r.run_status IN ('Принят','Принят частично','Брак')),
           count(*) FILTER (WHERE r.run_status = 'Брак'),
           count(*) FILTER (WHERE r.run_type  = 'Повторный'),
           coalesce(sum(r.npt_hours)
                    FILTER (WHERE r.run_status IN ('Принят','Принят частично','Брак')), 0),
           coalesce(sum(r.recorded_m)
                    FILTER (WHERE r.run_status IN ('Принят','Принят частично','Брак')), 0),
           avg(r.cost_rub)
      INTO v_runs, v_finished, v_defects, v_repeats, v_npt, v_meters, v_avg_cost
      FROM gis.logging_run r
      JOIN gis.crew cr ON cr.crew_id = r.crew_id
     WHERE cr.contractor_id = p_contractor_id
       AND r.started_at >= p_date_from::timestamptz
       AND r.started_at <  p_date_to::timestamptz;

    ------------------------------------------------------------------
    -- 3. Граничный случай: рейсов нет вовсе
    --    (реальный кейс — «Печоранипинефтегеофизика»: нет активных бригад)
    ------------------------------------------------------------------
    IF v_runs = 0 THEN
        RAISE NOTICE 'Подрядчик "%" не выполнял рейсов в период %..%',
                     v_name, p_date_from, p_date_to;
        contractor_name := v_name;
        runs_total      := 0;
        runs_finished   := 0;
        defects         := 0;
        defect_pct      := NULL;
        npt_hours       := 0;
        meters          := 0;
        npt_per_1000m   := NULL;
        repeat_pct      := NULL;
        avg_cost_rub    := NULL;
        quality_score   := NULL;
        verdict         := 'Нет данных для оценки';
        RETURN NEXT;
        RETURN;
    END IF;

    ------------------------------------------------------------------
    -- 4. NULL-безопасные деления: если завершённых рейсов нет
    --    (например, в период попали только рейсы «В работе»),
    --    nullif возвращает NULL вместо деления на ноль.
    ------------------------------------------------------------------
    v_defect_pct := round(100.0 * v_defects / nullif(v_finished, 0), 2);
    v_repeat_pct := round(100.0 * v_repeats / nullif(v_finished, 0), 2);
    v_npt_1000   := CASE WHEN v_meters > 0
                         THEN round(v_npt / v_meters * 1000, 2)
                         ELSE NULL END;

    ------------------------------------------------------------------
    -- 5. Рейтинг. Если хотя бы одна компонента не вычислима — рейтинг NULL.
    ------------------------------------------------------------------
    v_score := CASE WHEN v_defect_pct IS NULL OR v_repeat_pct IS NULL OR v_npt_1000 IS NULL
                    THEN NULL
                    ELSE greatest(0, round(100
                                           - c_w_defect * v_defect_pct
                                           - c_w_npt    * v_npt_1000
                                           - c_w_repeat * v_repeat_pct, 1))
               END;

    ------------------------------------------------------------------
    -- 6. Вердикт
    ------------------------------------------------------------------
    contractor_name := v_name;
    runs_total      := v_runs;
    runs_finished   := v_finished;
    defects         := v_defects;
    defect_pct      := v_defect_pct;
    npt_hours       := v_npt;
    meters          := v_meters;
    npt_per_1000m   := v_npt_1000;
    repeat_pct      := v_repeat_pct;
    avg_cost_rub    := round(v_avg_cost, 2);
    quality_score   := v_score;
    verdict         := CASE
            WHEN v_score IS NULL THEN 'Оценка невозможна: нет завершённых рейсов'
            WHEN v_score >= 80   THEN 'Надёжный подрядчик'
            WHEN v_score >= 65   THEN 'Удовлетворительно'
            WHEN v_score >= 50   THEN 'Требует контроля'
            ELSE 'Критично: рекомендуется аудит'
        END
        || CASE WHEN v_score IS NOT NULL AND v_finished < 100
                THEN ' (выборка мала: ' || v_finished || ' завершённых рейсов)'
                ELSE '' END;

    RETURN NEXT;
    RETURN;
END;
$fn$;

COMMENT ON FUNCTION gis.f_contractor_quality(integer, date, date) IS
    'Интегральный показатель качества подрядчика за период: доля брака, НПВ на 1000 м, доля повторных рейсов, взвешенный рейтинг 0..100. Обрабатывает отсутствие рейсов, только незавершённые рейсы, NULL-стоимости и деление на ноль.';