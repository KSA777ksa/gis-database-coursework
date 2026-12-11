# Курсовая работа: Проектирование БД проведения ГИС по месторождениям

> **СУБД:** PostgreSQL 15 · **Схемы:** `gis` (OLTP), `mart` (витрина), `demo` (нормализация)  
> **Объём данных:** 22 761 рейс · 131 006 кривых · 11 194 заказ-наряда · 900 скважин · 5 месторождений  
> **Запуск:** `docker compose up` — полностью воспроизводимый, детерминирован при фиксированной дате запуска; отчёты сняты 06.12.2026  
> **Пояснение к данным:** названия объектов и компаний реальные; ИНН, ФИО, даты, глубины — синтетические  

---

## Навигация по документации

| № | Раздел | Пункт чек-листа | Содержание |
| :-: | :--- | :-: | :--- |
| 1 | [Описание предметной области](#1-описание-предметной-области) | 1 | Контекст, 5 бизнес-вопросов |
| 2 | [Сущности и обоснование границ](#2-сущности-и-обоснование-границ) | 2 | 12 сущностей, что не включено и почему |
| 3 | [Модели данных и словарь данных](#3-модели-данных) | 3 | КМД, ЛМД, ФМД, индексы, вычисляемые поля |
| 4 | [Нормализация и демонстрация аномалий](#4-нормализация-и-демонстрация-аномалий) | 4 | 0НФ → 1НФ → 2НФ → 3НФ, аномалии |
| 5 | [Структура БД и ограничения](#5-структура-бд-и-ограничения) | 5 | DDL, PK/FK/CHECK/NOT NULL, типы, комментарии |
| 6 | [Генерация данных](#6-генерация-данных) | 6 | $\ge 1000$ строк фактов, распределение, протокол контроля качества |
| 7 | [Индексы и оптимизация](#7-индексы-и-оптимизация) | 7 | 5 индексов, EXPLAIN ANALYZE до/после, опыты |
| 8 | [Сложные бизнес-запросы](#8-сложные-бизнес-запросы) | 8 | 5 запросов: CTE, окна, коррелированные подзапросы |
| 9 | [PL/pgSQL-функция](#9-plpgsql-функция) | 9 | `f_contractor_quality`, граничные случаи, тесты |
| 10 | [Витрина данных Кимбалла](#10-витрина-данных-кимбалла) | 10 | Факт + 3 измерения, SCD-2, проверки целостности |
| 11 | [Воспроизводимый запуск (Docker)](#11-воспроизводимый-запуск-docker) | 11 | Docker Compose, порядок скриптов, структура |

---

## 1. Описание предметной области

### Контекст

Геофизические исследования скважин (ГИС) — обязательный этап жизненного цикла скважины: от бурения до ликвидации. Добывающее общество (заказчик) формирует **план-задание** на исследование, сервисная компания (подрядчик) выполняет **рейсы** — спуско-подъёмы комплексов приборов в ствол скважины. Результат каждого рейса — набор **кривых** (каротажных диаграмм), которые проходят приёмку ОТК: материал принимается, принимается частично или бракуется.

Предметная область охватывает полный контур: **планирование → исполнение → приёмка → тарификация → аналитика**. Ключевые объекты учёта — месторождения, кустовые площадки, скважины, подрядчики с парками приборов и бригадами, методы ГИС, заказ-наряды, рейсы и кривые.

### 5 бизнес-вопросов, на которые отвечает БД

| № | Бизнес-вопрос | Запрос |
| :-: | :--- | :-: |
| 1 | **Выполнение программы ГИС:** какой процент заказ-нарядов по месторождениям и ЦДНГ закрыт полным обязательным комплексом методов и в срок? | Q1 |
| 2 | **Рейтинг подрядчиков:** кто из сервисных компаний обеспечивает наименьший процент брака, повторных рейсов и непроизводительного времени в разрезе месторождений? | Q2 |
| 3 | **Очередь на планирование:** какие скважины действующего фонда требуют включения в план ГИС (нет принятых исследований, последний рейс забракован, просрочен норматив давности)? | Q3 |
| 4 | **Удельная стоимость:** какова динамика стоимости ГИС в руб./м по месяцам, подрядчикам и месторождениям? | Q4a, Q4b |
| 5 | **Метрологическая готовность:** какие приборы имеют просроченную или истекающую поверку, и сколько рейсов выполнено после окончания срока поверки? | Q5 |

---

## 2. Сущности и обоснование границ

### 12 сущностей (схема `gis`)

| № | Сущность | Роль | Связи |
| :-: | :--- | :--- | :--- |
| 1 | `field` | Месторождение — верхний уровень иерархии | $1 \to M$ `well_pad`, `formation` |
| 2 | `well_pad` | Кустовая площадка | $1 \to M$ `well` |
| 3 | `formation` | Пласт (стратиграфический объект) | $0..1 \to M$ `well` (текущий объект эксплуатации; у скважины пласт может отсутствовать) |
| 4 | `well` | Скважина — объект исследования | $1 \to M$ `work_order` |
| 5 | `contractor` | Сервисная организация | $1 \to M$ `crew`, `logging_tool`; $0..1 \to M$ `work_order` (плановый исполнитель) |
| 6 | `crew` | Партия / бригада | $1 \to M$ `logging_run` |
| 7 | `logging_tool` | Прибор / комплекс аппаратуры | $1 \to M$ `logging_run` |
| 8 | `logging_method` | Метод ГИС (справочник) | $1 \to M$ `planned_method`, `run_curve` |
| 9 | `work_order` | Заказ-наряд (план-задание) | $1 \to M$ `logging_run`, `planned_method` |
| 10 | `planned_method` | Программа работ (метод в заказе) | $M : N$ `work_order` $\times$ `logging_method` |
| 11 | `logging_run` | Рейс ГИС — событийная сущность (факт) | $1 \to M$ `run_curve` |
| 12 | `run_curve` | Кривая в рейсе | $M : N$ `logging_run` $\times$ `logging_method` |

### Что сознательно НЕ включено и почему

| Не включено | Причина |
| :--- | :--- |
| **Договоры и спецификации** | Финансовый контур выходит за рамки учёта производства ГИС; стоимость рейса хранится как атрибут факта |
| **Геологические интерпретации** (заключения, отчёты) | Результат интерпретации — отдельный документооборот, не связанный с приёмкой полевого материала |
| **Значения кривых по глубине** (массивы точек) | Объём данных на порядки превышает метаданные; в БД хранится путь к LAS-файлу и метаданные (шаг, количество точек, интервал) |
| **Оборудование буровых** (станки, насосы) | Не относится к геофизическому сервису |
| **Кадровый учёт бригад** (зарплаты, график) | В модели бригада — исполнитель; достаточно ФИО начальника и статуса активности |
| **История изменений скважины в OLTP** | Историчность (смена статуса, перевод в ППД) реализуется в витрине через SCD-2, а не версионированием в операционной схеме |

---

## 3. Модели данных

Все три модели выполнены в нотации **«Воронья лапка»** (Crow's Foot) средствами `erDiagram`.

### 3.1 Концептуальная модель данных (КМД)

Верхний уровень: объекты и связи без атрибутов.

```mermaid
erDiagram
    FIELD ||--o{ WELL_PAD : "содержит"
    FIELD ||--o{ FORMATION : "включает"
    WELL_PAD ||--o{ WELL : "размещает"
    FORMATION |o--o{ WELL : "обслуживает"
    CONTRACTOR ||--o{ CREW : "управляет"
    CONTRACTOR ||--o{ LOGGING_TOOL : "владеет"
    WELL ||--o{ WORK_ORDER : "планируется"
    CONTRACTOR |o--o{ WORK_ORDER : "назначается"
    WORK_ORDER ||--o{ PLANNED_METHOD : "включает"
    LOGGING_METHOD ||--o{ PLANNED_METHOD : "запланирован"
    WORK_ORDER ||--o{ LOGGING_RUN : "порождает"
    CREW ||--o{ LOGGING_RUN : "выполняет"
    LOGGING_TOOL ||--o{ LOGGING_RUN : "используется"
    LOGGING_RUN ||--o{ RUN_CURVE : "записывает"
    LOGGING_METHOD ||--o{ RUN_CURVE : "измеряется"
```

### 3.2 Логическая модель данных (ЛМД)

Ключевые атрибуты: первичные (PK), внешние (FK), уникальные (UK) ключи. Составные UNIQUE помечены маркером `UK` на каждой из входящих колонок.

```mermaid
erDiagram
    FIELD {
        int field_id PK
        varchar field_name UK
        varchar field_code UK
        varchar region
        varchar license_holder
        smallint discovery_year
        boolean is_active
    }
    WELL_PAD {
        int pad_id PK
        int field_id FK, UK
        varchar pad_no UK
        smallint cdng_no
        numeric latitude
        numeric longitude
    }
    FORMATION {
        int formation_id PK
        int field_id FK, UK
        varchar formation_code UK
        varchar formation_name
        varchar strat_system
        boolean is_reservoir
        numeric avg_roof_depth_m
    }
    WELL {
        int well_id PK
        int pad_id FK, UK
        int current_formation_id FK
        varchar well_no UK
        varchar well_purpose
        varchar well_status
        varchar trajectory_type
        date spud_date
        date commission_date
        numeric md_bottom_m
    }
    CONTRACTOR {
        int contractor_id PK
        varchar contractor_name UK
        varchar inn UK
        boolean is_internal
        varchar base_region
        boolean is_active
    }
    CREW {
        int crew_id PK
        int contractor_id FK, UK
        varchar crew_code UK
        varchar crew_type
        varchar chief_name
        varchar base_city
        boolean is_active
    }
    LOGGING_TOOL {
        int tool_id PK
        int contractor_id FK
        varchar tool_model UK
        varchar serial_no UK
        varchar tool_kind
        smallint outer_diameter_mm
        smallint max_temp_c
        smallint max_pressure_mpa
        date calibration_date
        date calibration_due_date
        varchar tool_status
    }
    LOGGING_METHOD {
        int method_id PK
        varchar method_code UK
        varchar method_name
        varchar physical_field
        varchar measured_unit
        varchar applicable_hole
        numeric standard_step_m
    }
    WORK_ORDER {
        bigint order_id PK
        varchar order_no UK
        int well_id FK
        int planned_contractor_id FK
        varchar order_purpose
        varchar requested_by
        date plan_start_date
        date plan_end_date
        numeric planned_cost_rub
        varchar order_status
        timestamptz created_at
    }
    PLANNED_METHOD {
        bigint order_id PK, FK
        int method_id PK, FK
        numeric planned_from_m
        numeric planned_to_m
        boolean is_mandatory
    }
    LOGGING_RUN {
        bigint run_id PK
        bigint order_id FK, UK
        int crew_id FK
        int tool_id FK
        smallint run_no UK
        varchar run_type
        varchar hole_condition
        timestamptz started_at
        timestamptz finished_at
        numeric depth_from_m
        numeric depth_to_m
        numeric recorded_m
        numeric npt_hours
        varchar run_status
        varchar defect_reason
        text qc_note
        numeric cost_rub
        date accepted_at
        varchar las_file_path
    }
    RUN_CURVE {
        bigint run_id PK, FK
        varchar curve_mnemonic PK
        int method_id FK
        varchar measure_unit
        numeric depth_from_m
        numeric depth_to_m
        numeric sample_step_m
        int point_count
        varchar curve_quality
    }

    FIELD ||--o{ WELL_PAD : "field_id"
    FIELD ||--o{ FORMATION : "field_id"
    WELL_PAD ||--o{ WELL : "pad_id"
    FORMATION |o--o{ WELL : "current_formation_id"
    CONTRACTOR ||--o{ CREW : "contractor_id"
    CONTRACTOR ||--o{ LOGGING_TOOL : "contractor_id"
    WELL ||--o{ WORK_ORDER : "well_id"
    CONTRACTOR |o--o{ WORK_ORDER : "planned_contractor_id"
    WORK_ORDER ||--o{ PLANNED_METHOD : "order_id"
    LOGGING_METHOD ||--o{ PLANNED_METHOD : "method_id"
    WORK_ORDER ||--o{ LOGGING_RUN : "order_id"
    CREW ||--o{ LOGGING_RUN : "crew_id"
    LOGGING_TOOL ||--o{ LOGGING_RUN : "tool_id"
    LOGGING_RUN ||--o{ RUN_CURVE : "run_id"
    LOGGING_METHOD ||--o{ RUN_CURVE : "method_id"
```

**Составные уникальные ключи (естественные ключи предметной области):**

* `uq_pad (field_id, pad_no)` — номер куста уникален в пределах месторождения;
* `uq_formation (field_id, formation_code)` — индекс пласта уникален в пределах месторождения;
* `uq_well (pad_id, well_no)` — номер скважины уникален на кустовой площадке;
* `uq_crew (contractor_id, crew_code)` — код партии/бригады уникален у подрядчика;
* `uq_tool (tool_model, serial_no)` — серийный номер прибора уникален в рамках модели;
* `uq_run_no (order_id, run_no)` — порядковый номер рейса уникален в пределах заказ-наряда.

### 3.3 Физическая модель данных (ФМД)

Физическая реализация в PostgreSQL 15 со всеми типами данных и ограничениями. Составные UNIQUE помечены UK на обеих колонках, имя ограничения — в комментарии.

```mermaid
erDiagram
    FIELD {
        int field_id PK "IDENTITY"
        varchar field_name UK "NOT NULL UNIQUE"
        varchar field_code UK "NOT NULL UNIQUE"
        varchar region "NOT NULL"
        varchar license_holder "NOT NULL"
        smallint discovery_year "CHECK 1930..2100"
        boolean is_active "DEFAULT true"
    }
    WELL_PAD {
        int pad_id PK "IDENTITY"
        int field_id FK, UK "RESTRICT"
        varchar pad_no UK "NOT NULL; uq_pad(field_id, pad_no)"
        smallint cdng_no "CHECK 1..30"
        numeric latitude "CHECK -90..90"
        numeric longitude "CHECK -180..180"
    }
    FORMATION {
        int formation_id PK "IDENTITY"
        int field_id FK, UK "RESTRICT"
        varchar formation_code UK "NOT NULL; uq_formation(field_id, formation_code)"
        varchar formation_name "NOT NULL"
        varchar strat_system "NOT NULL"
        boolean is_reservoir "DEFAULT true"
        numeric avg_roof_depth_m "CHECK > 0"
    }
    WELL {
        int well_id PK "IDENTITY"
        int pad_id FK, UK "RESTRICT"
        int current_formation_id FK "SET NULL"
        varchar well_no UK "CHECK btrim <> ''; uq_well(pad_id, well_no)"
        varchar well_purpose "CHECK IN 6 values"
        varchar well_status "CHECK IN 6 values"
        varchar trajectory_type "CHECK IN 3 values"
        date spud_date "NOT NULL"
        date commission_date "CHECK >= spud_date"
        numeric md_bottom_m "CHECK 0..12000"
    }
    CONTRACTOR {
        int contractor_id PK "IDENTITY"
        varchar contractor_name UK "NOT NULL UNIQUE"
        varchar inn UK "CHECK regex 10|12 digits"
        boolean is_internal "DEFAULT false"
        varchar base_region "NOT NULL"
        boolean is_active "DEFAULT true"
    }
    CREW {
        int crew_id PK "IDENTITY"
        int contractor_id FK, UK "RESTRICT"
        varchar crew_code UK "NOT NULL; uq_crew(contractor_id, crew_code)"
        varchar crew_type "CHECK IN 3 values"
        varchar chief_name "NOT NULL"
        varchar base_city "NOT NULL"
        boolean is_active "DEFAULT true"
    }
    LOGGING_TOOL {
        int tool_id PK "IDENTITY"
        int contractor_id FK "RESTRICT"
        varchar tool_model UK "NOT NULL"
        varchar serial_no UK "NOT NULL; uq_tool(tool_model, serial_no)"
        varchar tool_kind "CHECK IN 9 values"
        smallint outer_diameter_mm "CHECK 20..200"
        smallint max_temp_c "CHECK 0..300"
        smallint max_pressure_mpa "CHECK > 0"
        date calibration_date "NOT NULL"
        date calibration_due_date "CHECK > calibration_date"
        varchar tool_status "DEFAULT 'В работе'; CHECK IN 4 values"
    }
    LOGGING_METHOD {
        int method_id PK "IDENTITY"
        varchar method_code UK "NOT NULL UNIQUE"
        varchar method_name "NOT NULL"
        varchar physical_field "CHECK IN 7 values"
        varchar measured_unit "NOT NULL"
        varchar applicable_hole "CHECK IN 3 values"
        numeric standard_step_m "CHECK 0..50"
    }
    WORK_ORDER {
        bigint order_id PK "IDENTITY"
        varchar order_no UK "NOT NULL UNIQUE"
        int well_id FK "RESTRICT"
        int planned_contractor_id FK "SET NULL"
        varchar order_purpose "CHECK IN 7 values"
        varchar requested_by "NOT NULL"
        date plan_start_date "NOT NULL"
        date plan_end_date "CHECK >= plan_start_date"
        numeric planned_cost_rub "CHECK >= 0"
        varchar order_status "DEFAULT 'Создан'; CHECK IN 5 values"
        timestamptz created_at "DEFAULT now()"
    }
    PLANNED_METHOD {
        bigint order_id PK "FK, CASCADE"
        int method_id PK "FK, RESTRICT"
        numeric planned_from_m "CHECK >= 0"
        numeric planned_to_m "CHECK > planned_from_m"
        boolean is_mandatory "DEFAULT true"
    }
    LOGGING_RUN {
        bigint run_id PK "IDENTITY"
        bigint order_id FK, UK "RESTRICT"
        int crew_id FK "RESTRICT"
        int tool_id FK "RESTRICT"
        smallint run_no UK "CHECK > 0; uq_run_no(order_id, run_no)"
        varchar run_type "CHECK IN 4 values"
        varchar hole_condition "CHECK IN 2 values"
        timestamptz started_at "NOT NULL"
        timestamptz finished_at "CHECK > started_at"
        numeric depth_from_m "CHECK >= 0"
        numeric depth_to_m "CHECK > depth_from_m AND < 12000"
        numeric recorded_m "GENERATED STORED"
        numeric npt_hours "DEFAULT 0; CHECK >= 0"
        varchar run_status "CHECK IN 4 values"
        varchar defect_reason "CHECK IN 8 values"
        text qc_note "nullable"
        numeric cost_rub "CHECK >= 0"
        date accepted_at "nullable"
        varchar las_file_path "nullable"
    }
    RUN_CURVE {
        bigint run_id PK "FK, CASCADE"
        varchar curve_mnemonic PK "CHECK btrim <> ''"
        int method_id FK "RESTRICT"
        varchar measure_unit "NOT NULL"
        numeric depth_from_m "CHECK >= 0"
        numeric depth_to_m "CHECK > depth_from_m"
        numeric sample_step_m "CHECK > 0"
        int point_count "CHECK > 0"
        varchar curve_quality "DEFAULT 'Годен'; CHECK IN 3 values"
    }
    FIELD ||--o{ WELL_PAD : "field_id"
    FIELD ||--o{ FORMATION : "field_id"
    WELL_PAD ||--o{ WELL : "pad_id"
    FORMATION |o--o{ WELL : "current_formation_id"
    CONTRACTOR ||--o{ CREW : "contractor_id"
    CONTRACTOR ||--o{ LOGGING_TOOL : "contractor_id"
    WELL ||--o{ WORK_ORDER : "well_id"
    CONTRACTOR |o--o{ WORK_ORDER : "planned_contractor_id"
    WORK_ORDER ||--o{ PLANNED_METHOD : "order_id"
    LOGGING_METHOD ||--o{ PLANNED_METHOD : "method_id"
    WORK_ORDER ||--o{ LOGGING_RUN : "order_id"
    CREW ||--o{ LOGGING_RUN : "crew_id"
    LOGGING_TOOL ||--o{ LOGGING_RUN : "tool_id"
    LOGGING_RUN ||--o{ RUN_CURVE : "run_id"
    LOGGING_METHOD ||--o{ RUN_CURVE : "method_id"
```

### 3.4 Словарь данных (Data Dictionary)

#### Пользовательские индексы (`ddl/06_indexes.sql`)

| Индекс | Таблица | Тип | Выражение / условие | Размер | Назначение |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `ix_work_order_well` | `work_order` | B-tree | `well_id` | 112 kB | История заказ-нарядов скважины; покрывает FK |
| `ix_run_curve_method_quality` | `run_curve` | Составной B-tree | `method_id, curve_quality` | 928 kB | Полнота комплекса и брак в разрезе метода |
| `ix_run_defect_crew_time` | `logging_run` | Частичный составной B-tree | `crew_id, started_at` `WHERE run_status IN ('Брак','Принят частично')` | 112 kB | Оперативный разбор качества по бригаде и периоду |
| `ix_run_started_brin` | `logging_run` | BRIN | `started_at` (`pages_per_range=32`) | 24 kB | Диапазонные выборки за период; хронологическая вставка |
| `ix_run_qc_note_gin` | `logging_run` | GIN (частичный) | `to_tsvector('russian', qc_note)` `WHERE qc_note IS NOT NULL` | 336 kB | Полнотекстовый поиск по заключениям ОТК |

**Суммарно:** 1 512 kB ($\approx 4.6\%$ объёма БД). Частичный индекс `ix_run_defect_crew_time` содержит 2 978 строк из 22 761 (13.1 %) — только брак и частичная приёмка.

#### Системные индексы (авто-созданные)

| Индекс | Таблица | Тип | Размер |
| :--- | :--- | :--- | :--- |
| `well_pkey` | `well` | B-tree | 40 kB |
| `run_curve_pkey` | `run_curve` | B-tree | 4 064 kB |
| `planned_method_pkey` | `planned_method` | B-tree | 1 304 kB |
| `uq_run_no` | `logging_run` | B-tree (UNIQUE) | 944 kB |
| `work_order_order_no_key` | `work_order` | B-tree (UNIQUE) | 744 kB |
| `logging_run_pkey` | `logging_run` | B-tree | 520 kB |
| `work_order_pkey` | `work_order` | B-tree | 264 kB |
| `uq_well` | `well` | B-tree (UNIQUE) | 56 kB |
| `uq_tool` | `logging_tool` | B-tree (UNIQUE) | 16 kB |
| `logging_method_pkey` | `logging_method` | B-tree | 16 kB |
| `logging_method_method_code_key` | `logging_method` | B-tree (UNIQUE) | 16 kB |
| `logging_tool_pkey` | `logging_tool` | B-tree | 16 kB |
| `field_field_name_key` | `field` | B-tree (UNIQUE) | 16 kB |
| `field_field_code_key` | `field` | B-tree (UNIQUE) | 16 kB |
| `well_pad_pkey` | `well_pad` | B-tree | 16 kB |
| `uq_pad` | `well_pad` | B-tree (UNIQUE) | 16 kB |
| `formation_pkey` | `formation` | B-tree | 16 kB |
| `uq_formation` | `formation` | B-tree (UNIQUE) | 16 kB |
| `contractor_pkey` | `contractor` | B-tree | 16 kB |
| `contractor_contractor_name_key` | `contractor` | B-tree (UNIQUE) | 16 kB |
| `contractor_inn_key` | `contractor` | B-tree (UNIQUE) | 16 kB |
| `crew_pkey` | `crew` | B-tree | 16 kB |
| `uq_crew` | `crew` | B-tree (UNIQUE) | 16 kB |
| `field_pkey` | `field` | B-tree | 16 kB |

#### Вычисляемые поля и особенности

| Таблица | Поле | Механизм | Назначение |
| :--- | :--- | :--- | :--- |
| `logging_run` | `recorded_m` | `GENERATED ALWAYS AS (depth_to_m - depth_from_m) STORED` | Исключает аномалию обновления при рассинхронизации глубин |
| `work_order` | `created_at` | `DEFAULT now()` | Аудит создания заказ-наряда |
| БД `gis_db` | `timezone` | `ALTER DATABASE SET timezone = 'Asia/Yekaterinburg'` | Все `timestamptz` в промысловом времени ХМАО/ЯНАО (UTC+5) |
| БД `gis_db` | `search_path` | `ALTER DATABASE SET search_path = gis, mart, public` | Порядок поиска схем по умолчанию |

#### Размеры таблиц (топ-5)

| Таблица | Куча | Индексы | Итого |
| :--- | :--- | :--- | :--- |
| `run_curve` | 12 MB | 4 992 kB | 17 MB |
| `logging_run` | 5 880 kB | 1 960 kB | 7 880 kB |
| `planned_method` | 2 360 kB | 1 304 kB | 3 696 kB |
| `work_order` | 2 336 kB | 1 120 kB | 3 488 kB |
| `well` | 128 kB | 96 kB | 248 kB |

> «Итого» (`pg_total_relation_size`) превышает сумму кучи и индексов на 24–64 kB за счёт TOAST; «Индексы» (`pg_indexes_size`) для `logging_run` больше суммы отдельных индексов (1 936 kB) на 24 kB служебных страниц BRIN.

#### Ключевые бизнес-ограничения (не выражаемые FK)

| Правило | Контроль |
| :--- | :--- |
| Прибор и бригада принадлежат одному подрядчику | Проверка `queries_checks/02_schema_checks.sql` (В10): ожидаем 0 нарушений |
| Кривая в интервале рейса | `rc.depth_from_m >= r.depth_from_m AND rc.depth_to_m <= r.depth_to_m` |
| Метод открытого ствола не применяется в обсаженном | `applicable_hole <> 'Открытый ствол' OR hole_condition = 'Открытый ствол'` |
| Пласт скважины — из её месторождения | Проверка `queries_checks/01_schema_checks.sql` (В5): ожидаем 0 нарушений |
| Статус «Брак» обязывает указать причину | `ck_run_defect`: `run_status <> 'Брак' OR defect_reason IS NOT NULL` |
| Статус «Принят» обязывает заполнить стоимость | `ck_run_billed`: `run_status NOT IN ('Принят','Принят частично') OR cost_rub IS NOT NULL` |

---

## 4. Нормализация и демонстрация аномалий

### Исходная денормализованная таблица (0НФ)

Файл: `raw_normalization_demo_data_csv/raw_gis_journal.csv` $\to$ загрузка в `demo.raw_journal_unf`.

«Журнал работ партии» из Excel: методы, единицы и метраж заданы повторяющимися группами через `;`:

```text
ПЗ-2025-000812 | 1 | 3124Н | ... | ГК;НГК;ННК-Т;ТЕРМ | мкР/ч;у.е.;у.е.;°C | 2840;2840;2840;2840
```

- **Нарушение 1НФ:** повторяющиеся группы в одной ячейке.
- **Защита:** `CHECK` контролирует равенство длин списков методов, единиц и метража.

### Разложение 1НФ → 2НФ → 3НФ

Скрипт: `queries_checks/014_normalization_demo.sql` (схема `demo`, не трогает боевую схему `gis`).

| Этап | Таблицы | Что устранено |
| :--- | :--- | :--- |
| **1НФ** | `demo.journal_1nf` (31 строка из 11) | Повторяющиеся группы развёрнуты через `unnest(string_to_array(...))` |
| **2НФ** | `j2_order`, `j2_run`, `j2_method`, `j2_run_method` | Частичные зависимости от составного ключа `(order_no, run_no)` вынесены в отдельные таблицы |
| **3НФ** | `j3_field`, `j3_pad`, `j3_well`, `j3_contractor`, `j3_crew`, `j3_method`, `j3_order`, `j3_run`, `j3_run_method` | Транзитивные зависимости устранены: `field` $\to$ `license_holder`, `crew_code` $\to$ `chief_name` $\to$ `contractor_name`, `method_code` $\to$ `unit` |

### Аномалии вставки / обновления / удаления

| Аномалия | 0НФ / 1НФ | 3НФ |
| :--- | :--- | :--- |
| **Вставка** | Нельзя добавить подрядчика без рейса (все поля строки обязательны) | `INSERT INTO j3_contractor VALUES ('ООО «Башнефтегеофизика»')` — без рейса |
| **Обновление** | Опечатка в `license_holder` для Приобского встречается в 2 строках: `ООО «Газпром Нефть-Хантос»` и `ООО «Газпромнефть-Хантос»` — правка бьёт по всем строкам | `UPDATE j3_field SET license_holder = '...' WHERE field_name = 'Приобское'` — одна строка |
| **Удаление** | Удаление рейсов скважины 4512 приводит к потере данных о кусте 17 и месторождении | `DELETE FROM j3_run_method / j3_run` — скважина 4512 остаётся в `j3_well` |

Все три аномалии демонстрируются в `014_normalization_demo.sql`:

- Вставка и удаление — в транзакциях `BEGIN ... ROLLBACK`
- Обновление — постоянное (`UPDATE`), показывает трудоёмкость исправления в денормализованной таблице

---

## 5. Структура БД и ограничения

### Файлы

| Файл | Назначение |
| :--- | :--- |
| `ddl/00_database_settings.sql` | Часовой пояс, `search_path`, комментарии к БД и схемам |
| `ddl/01_schema_tables.sql` | 12 таблиц схемы `gis` с ограничениями и комментариями |
| `ddl/06_indexes.sql` | 5 индексов (раздел [7](#7-индексы-и-оптимизация)) |
| `ddl/11_function.sql` | PL/pgSQL-функция (раздел [9](#9-plpgsql-функция)) |

### Ограничения целостности

| Тип | Примеры |
| :--- | :--- |
| **PK** | Все 12 таблиц: `GENERATED BY DEFAULT AS IDENTITY PRIMARY KEY` или составные (`planned_method(order_id, method_id)`, `run_curve(run_id, curve_mnemonic)`) |
| **FK** | 15 внешних ключей с `ON DELETE RESTRICT / CASCADE / SET NULL` в зависимости от семантики |
| **CHECK** | `well_purpose IN (...)`, `depth_to_m > depth_from_m`, `calibration_due_date > calibration_date`, `ck_run_defect`, `ck_run_billed` |
| **NOT NULL** | Все обязательные атрибуты: `field_name`, `well_no`, `started_at`, `depth_from_m`, `depth_to_m` и др. |
| **UNIQUE** | `field_code`, `contractor.inn`, `work_order.order_no`, `logging_tool(tool_model, serial_no)`, `logging_run(order_id, run_no)` |
| **GENERATED** | `logging_run.recorded_m = depth_to_m - depth_from_m STORED` |
| **Типы** | `numeric(7,2)` для глубин и стоимостей, `smallint` для годов и диаметров, `timestamptz` для временных меток, `boolean` для флагов |
| **Комментарии** | `COMMENT ON TABLE / COLUMN` для всех 12 таблиц и каждого столбца |

---

## 6. Генерация данных

### Файлы и порядок

| Файл | Что делает | Объём |
| :--- | :--- | :--- |
| `data/02_seed_reference.sql` | Справочники и фонд: 5 месторождений, 24 пласта, 60 кустов, 900 скважин, 6 подрядчиков, 18 бригад, 48 приборов, 12 методов | ~1 100 строк |
| `data/03_generate_events.sql` | Событийный контур: заказ-наряды $\to$ программа $\to$ рейсы $\to$ кривые | ~11 194 + ~42 000 + 22 761 + 131 006 |
| `data/04_operational_tail.sql` | Оперативный хвост: 40 заказов, 50 рейсов (10 «В работе») на текущую дату | 200 кривых |
| `data/05_quality_checks.sql` | **Протокол контроля качества**: 14 инвариантов, `PASS`/`FAIL` | — |

### Детерминированность

```sql
SET max_parallel_workers_per_gather = 0;   -- детерминированный порядок вычислений
SELECT setseed(0.42);                       -- 02_seed_reference.sql (справочники)
SELECT setseed(0.77);                       -- 03_generate_events.sql (события)
```

Каждый запуск `docker compose up` с чистым томом даёт **идентичные данные при фиксированной дате запуска 06.12.2026**.

### Реалистичность распределения

| Параметр | Значение | Обоснование |
| :--- | :--- | :--- |
| Статусы рейсов | Принят 86.87 %, Брак 6.58 %, Частично 6.50 %, В работе 0.04 % | Типичное распределение для промысловой геофизики |
| Загрузка бригад | $\le 250$ рейсов/год ($\le 1.1$ рейса/рабочий день) | Физическое ограничение одной бригады |
| Доля подрядчика | $\le 25\%$ от общего объёма | Конкурентный рынок, нет монополии |
| Сезонность | Зимние месяцы: $+2\%$ к браку (погодные условия) | Реальный фактор для ХМАО/ЯНАО |
| Хронология | `corr(run_id, started_at) = 0.997` | Вставки в хронологическом порядке (задел под BRIN) |
| Перенаём | ~10 % заказов фактический исполнитель $\ne$ плановый | Реальная практика перенаёма подрядчиков |
| Скважины | 62 % добывающие, 28 % нагнетательные, 10 % прочие | Типичная структура фонда |

### Протокол контроля качества (`05_quality_checks.sql`)

**14 проверок** возвращают `PASS` или `FAIL`:

| № | Проверка | Порог |
| :-: | :--- | :--- |
| 1 | `logging_run` $\ge 20\,000$ | объём фактов |
| 2 | `run_curve` $\ge 80\,000$ | объём фактов |
| 3 | Макс. загрузка бригады $\le 250$/год | физика работ |
| 4 | Макс. загрузка прибора $\le 200$/год | физика работ |
| 5 | Доля подрядчика $\le 25\%$ | конкуренция |
| 6 | Перенаём $\ge 4$ подрядчика | реализм |
| 7 | Заказов с $> 1$ бригадой $= 0$ | целостность |
| 8 | Доменных нарушений $= 0$ | целостность |
| 9 | Рейсов «В работе» $10..40$ | оперативный хвост |
| 10 | `corr(run_id, started_at)` $\ge 0.99$ | хронология для BRIN |
| 11 | Комплексных приборов $\ge$ активных бригад | параллельность работ |
| 12 | Рейсов «В работе» $\le$ активных бригад | параллельность работ |
| 13 | Макс. одновременных WIP на бригаду $\le 1$ | параллельность работ |
| 14 | Месячная неравномерность: $\text{min}/\text{avg} \ge 0.5$ | реалистичность |

---

## 7. Индексы и оптимизация

### 7.1 Созданные индексы (`ddl/06_indexes.sql`)

| Индекс | Таблица | Вид | Размер | Обоснование |
| :--- | :--- | :--- | :--- | :--- |
| `ix_work_order_well` | `work_order` | B-tree по FK | 112 kB | История заказ-нарядов скважины; покрывает FK без индекса |
| `ix_run_curve_method_quality` | `run_curve` | Составной B-tree | 928 kB | Полнота комплекса и брак в разрезе метода; селективность $\sim 0.1\%$ |
| `ix_run_defect_crew_time` | `logging_run` | Частичный составной B-tree | 112 kB | Только брак и частичная приёмка (2 978 из 22 761 = 13.1 %); индекс в $7\times$ меньше полного |
| `ix_run_started_brin` | `logging_run` | BRIN, `pages_per_range=32` | 24 kB | Диапазонные выборки за период; данные вставлены в хронологии (`corr = 0.997`) |
| `ix_run_qc_note_gin` | `logging_run` | GIN по выражению, частичный | 336 kB | Полнотекстовый поиск по заключениям ОТК; индексируются только 23 % строк с текстом |

**Суммарно:** 1 512 kB ($\approx 4.6\%$ объёма БД).

### 7.2 Методика замеров

- Один файл `queries/07_bench_queries.sql` прогоняется **до** и **после** создания индексов.
- Каждый прогон дважды; в отчёт берётся второй (прогретый кеш).
- Настройки планировщика не менялись: `enable_seqscan = on`, `max_parallel_workers_per_gather = 2`, `work_mem = 4MB`.
- Перед замером «после» выполнен `pg_stat_reset()`; `idx_scan = 2` у всех пяти индексов подтверждает использование.

### 7.3 Результаты EXPLAIN (ANALYZE, BUFFERS)

| № | Запрос | План ДО | План ПОСЛЕ | Время ДО | Время ПОСЛЕ | Ускорение | Buffers ДО $\to$ ПОСЛЕ |
| :-: | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| B1 | История ГИС скважины | Seq Scan (отброшено 11 178) | Index Scan `ix_work_order_well` | 0.974 мс | 0.122 мс | **$8.0\times$** | $295 \to 6$ ($49\times$) |
| B2 | Брак по методу МБК | Seq Scan (отброшено 130 776) | Bitmap Heap + составной | 7.597 мс | 0.387 мс | **$19.6\times$** | $1524 \to 224$ ($6.8\times$) |
| B3 | Брак бригады за 2026 | Seq Scan (отброшено 22 734) | Bitmap Heap + частичный | 2.837 мс | 0.113 мс | **$25.1\times$** | $737 \to 28$ ($26\times$) |
| B4 | Рейсы за неделю июня 2025 | Seq Scan (отброшено 22 701) | Bitmap Heap `lossy=64` + BRIN | 2.218 мс | 0.324 мс | **$6.8\times$** | $735 \to 66$ ($11\times$) |
| B5 | Поиск «прихват» в ОТК | Seq Scan + `to_tsvector` | Bitmap Heap + GIN | 46.240 мс | 0.366 мс | **$126.3\times$** | $735 \to 282$ ($2.6\times$) |
| | **Итого** | | | **59.866 мс** | **1.312 мс** | **$45.6\times$** | |

### 7.4 Что объясняет ускорение

- **B1, B3** — сокращение чтения: 6 и 28 страниц вместо 295 и 737.
- **B2** — сокращение CPU: buffers упали в $6.8\times$, время в $19.6\times$; Seq Scan проверял условие для 130 776 отброшенных строк.
- **B5** — сокращение вычислений: buffers всего в $2.6\times$, время в $126\times$. Базовый план вызывал `to_tsvector('russian', …)` для каждой строки; GIN хранит уже разобранный `tsvector`.
- **B4** — природа BRIN: `Heap Blocks lossy=64`, `Rows Removed by Index Recheck=1916`. Индекс отображает диапазоны страниц; читает 64 страницы и перепроверяет 1 976 строк, чтобы вернуть 60.

### 7.5 Контрольные опыты

**Опыт 1. BRIN против B-tree** на одном поле (неделя июня 2025, 60 строк):

| Индекс | Размер | План | Время | Buffers |
| :--- | :--- | :--- | :--- | :--- |
| `ix_run_started_btree` | 464 kB | Index Scan | 0.079 мс | 5 |
| `ix_run_started_brin` | 24 kB | Bitmap Heap, `lossy=64` | 0.324 мс | 66 |

BRIN меньше в **$19.3\times$**, но медленнее в $4.1\times$ и читает в $13\times$ больше страниц. **Вывод:** BRIN — компромисс «размер против точности» для больших append-only журналов. На 22 тыс. строк B-tree объективно лучше; BRIN оправдан при миллионах строк.

**Опыт 2 (отрицательный контроль).** `corr(run_id, cost_rub) = 0.00074`. BRIN по `cost_rub`: планировщик **отверг** индекс $\to$ Seq Scan, 3.957 мс, 735 страниц. Диапазоны min/max перекрываются на всех страницах. **Вывод:** применимость BRIN определяется физической упорядоченностью, а не типом данных.

### 7.6 Когда индекс не нужен

| Таблица / поле | Причина |
| :--- | :--- |
| `planned_method.order_id` | Левый префикс PK `(order_id, method_id)` покрывает точечный доступ; в Q1 планировщик обоснованно выбирает Hash Join |
| `logging_run.order_id` | Покрыт `UNIQUE (order_id, run_no)` |
| Справочники (12, 6, 18, 5 строк) | Seq Scan дешевле индексного доступа (1 страница, cost 1.15) |
| `cost_rub` | BRIN отвергнут планировщиком (опыт 2) |

### 7.7 Ограничения замеров

- Все чтения — `shared hit`, данные в памяти; замеры CPU-bound.
- Времена после индексации $< 0.4$ мс, сопоставимы с шумом. Устойчивая метрика — **buffers**.
- `Planning Time` иногда превышает `Execution Time` (B3: 0.216 против 0.113 мс).
- Оценка селективности полнотекстового предиката занижена: ожидалось 26 строк, фактически 330.
- Эффективность BRIN зависит от попадания диапазона в границы page-range.

---

## 8. Сложные бизнес-запросы

Файл: `queries/10_business_queries.sql`. Результаты: `report_business_Q/`.

| Запрос | Бизнес-вопрос | Ключевые фичи SQL | Результат |
| :--- | :--- | :--- | :--- |
| **Q1** | Выполнение программы ГИС 2025–2026 | 6 CTE, `FILTER`, `ROLLUP`, `GROUPING()` | 3 050 заказов; полный комплекс 2 261 (74.1 %), в срок 2 245 (73.6 %), одновременно 1 674 (**54.9 %**) |
| **Q2** | Рейтинг подрядчиков по месторождениям | `RANK()`, `AVG() OVER`, `SUM() OVER` (3 оконные функции) | Тверьгеофизика — худший по браку на всех месторождениях (9.2–13.5 %) |
| **Q3** | Очередь скважин на планирование ГИС | **2 коррелированных подзапроса**, `count(*) OVER()`, `NULLS FIRST` | **45 скважин** действующего фонда в очереди |
| **Q4a** | Динамика руб./м по месяцам | CTE, `LAG(1)`, `LAG(12)`, скользящее среднее `ROWS BETWEEN` | 2026: 169.5–178.6 руб./м; декабрь неполный |
| **Q4b** | Удельная стоимость по подрядчикам и месторождениям | `GROUPING SETS` — три среза одним проходом | Итого: **174.28 руб./м** (2 787 рейсов, 705.23 млн руб.) |
| **Q5** | Метрологическая готовность парка | CTE, `FILTER`, `RANK`, `SUM OVER` | 21 прибор в зоне внимания; **20 рейсов-нарушений** на 4 приборах |

### Производительность запросов

| Запрос | Время | Buffers | Комментарий |
| :--- | :--- | :--- | :--- |
| Q1 | 70.2 мс | 3 599 | 6 CTE, ROLLUP по 3 050 заказам |
| Q3 | 131.4 мс | 113 245 | 2 223 вызова коррелированных подзапросов; `ix_work_order_well` удерживает каждый вызов на 0.044 мс |

### Ключевая находка (Q5)

20 рейсов выполнены приборами с **истёкшей поверкой**:

| Прибор | Подрядчик | Просрочка | Рейсов после даты поверки |
| :--- | :--- | :--- | :--- |
| ИСУ-1 Z0037 | ТНГ-Групп | 59 дней | 9 |
| АК-С Z0001 | ТНГ-Групп | 55 дней | 1 |
| ИСУ-1 Z0038 | Тверьгеофизика | 48 дней | 9 |
| АК-С Z0002 | Тверьгеофизика | 44 дня | 1 |

---

## 9. PL/pgSQL-функция

Файл: `ddl/11_function.sql` · Тесты: `queries/12_function_tests.sql`

### `gis.f_contractor_quality(p_contractor_id, p_date_from, p_date_to)`

Интегральный показатель качества подрядчика за период. Вырастает из бизнес-вопроса №2 и запроса Q2.

**Формула рейтинга:**

$$\text{quality score} = 100 - 2 \times \text{доля брака (\\%)} - 5 \times \text{НПВ на 1000 м} - 1 \times \text{доля повторных (\\%)}$$

### Обработка граничных случаев

| Случай | Реализация | Тест |
| :--- | :--- | :--- |
| Все параметры обязательны | `RAISE EXCEPTION 'Все три параметра обязательны: получен NULL'` | T9 |
| Инверсия дат | `RAISE EXCEPTION 'Некорректный период: дата начала % позже даты окончания %'` | T8 |
| Подрядчик не найден | `RAISE EXCEPTION 'Подрядчик с contractor_id=% не найден'` | T7 |
| Нет рейсов в периоде | `runs_total=0`, доли и рейтинг `NULL`, вердикт «Нет данных для оценки» | T3, T4 |
| Только рейсы «В работе» | `nullif(v_finished, 0)` $\to$ `NULL` вместо деления на ноль | T6 |
| NULL-стоимости | `avg(cost_rub)` игнорирует NULL: неоплачиваемые рейсы не искажают среднюю | T1 |
| Малая выборка | Приписка `(выборка мала: N завершённых рейсов)` при `v_finished < 100` | T5 |

### Тестовые вызовы (10 тестов)

| Тест | Описание | Ожидание |
| :--- | :--- | :--- |
| T1 | ТНГ-Групп, 2025–2026 | Полная строка метрик, качество ~80 |
| T2 | Тверьгеофизика | Минимальный `quality_score`, вердикт «Требует контроля» или ниже |
| T3 | Печора (нет рейсов) | `runs_total=0`, всё `NULL`, нет деления на ноль |
| T4 | ТНГ-Групп, 2018 (пустой период) | То же, что T3 |
| T5 | Когалым, 2 недели | Приписка «выборка мала» |
| T6 | ТНГ-Групп, 06.12.2026 (только WIP) | `runs_finished=0`, `quality_score=NULL` |
| T7 | `contractor_id=999` | Исключение «не найден» |
| T8 | Инверсия дат | Исключение «Некорректный период» |
| T9 | `NULL` параметр | Исключение «получен NULL» |
| T10 | Рейтинг всех 6 подрядчиков | 6 строк; Печора с `NULL` (`NULLS LAST`) |

---

## 10. Витрина данных Кимбалла

Файлы: `mart/13_mart_ddl.sql`, `mart/14_mart_populate.sql`, `mart/15_mart_queries.sql`

### Архитектура

```text
mart.fact_logging_run          ← факт: один рейс = одна строка
  ├── mart.dim_well            ← SCD-2: история назначения/статуса скважины
  ├── mart.dim_date            ← 2019–2027, естественный ключ YYYYMMDD
  └── mart.dim_contractor      ← SCD-1: текущее состояние + ёмкостные атрибуты
```

### Таблица фактов

`fact_logging_run`: 22 761 строка. Меры: `recorded_m`, `npt_hours`, `cost_rub`, `duration_hours`, `curves_count`. Флаги: `is_defect`, `is_partial`, `is_wip`, `is_repeat`. Вырожденное измерение: `order_no`.

### SCD-2 в `dim_well`

| Аспект | Реализация |
| :--- | :--- |
| Версии | Бурение $\to$ эксплуатация $\to$ [ПНП (перевод в нагнетание)] $\to$ [поздний переход (бездействие/консервация/ликвидация)] |
| Интервалы | `effective_from`, `effective_to` (замкнуты), `is_current = (effective_to = '9999-12-31')` |
| Защита от пересечения | `EXCLUDE USING gist (well_id WITH =, daterange(...) WITH &&)` + расширение `btree_gist` |
| Валидация при загрузке | `DO $$ ... RAISE EXCEPTION` если версии пересекаются или неупорядочены |
| Атрибуция фактов | Рейс уходит в версию, действовавшую на `started_at::date` (temporal join) |

### Проверки целостности витрины (`15_mart_queries.sql`)

| Проверка | Результат |
| :--- | :--- |
| М1. Строки и суммы мер = OLTP | `fact_rows = oltp_rows`, `fact_meters = oltp_meters`, `fact_cost = oltp_cost` |
| М2. Версии скважин | 1–4 версии, ~98.7 % многоверсионных |
| М3. Точка во времени | Фонд на 01.01.2023 отличается от текущего |
| М4. Атрибуция бурения | Рейсы в версии «В бурении» = в точности рейсы 12 скважин, не введённых в эксплуатацию |
| М5. Пример ПНП | 3 версии + рейсы почти в каждой |
| М6. Бизнес-агрегат | Стоимость и брак по месторождениям и годам на витрине |

---

## 11. Воспроизводимый запуск (Docker)

### Быстрый старт

```bash
git clone https://github.com/KSA777ksa/gis-database-coursework.git && cd gis-database-coursework
docker compose up -d
```

Контейнер поднимает PostgreSQL 15, **автоматически** выполняет все скрипты при первом старте (том пуст). Повторный `docker compose up` использует существующий том — данные не перегенерируются.

### Подключение к БД

```bash
psql -h localhost -p 5430 -U postgres -d gis_db
```

| Параметр | Значение |
| :--- | :--- |
| Порт | `5430` (хост) $\to$ `5432` (контейнер) |
| Пользователь / пароль | `postgres` / `password` |
| База | `gis_db` |
| `search_path` | `gis, mart, public` |
| Часовой пояс | `Asia/Yekaterinburg` (UTC+5) |

### Порядок скриптов

`init_scripts/init.sh` вызывает `psql` для каждого файла строго в порядке:

```text
1.  ddl/00_database_settings.sql      ← timezone, search_path, схемы
2.  ddl/01_schema_tables.sql          ← 12 таблиц + ограничения + комментарии
3.  data/02_seed_reference.sql        ← справочники и фонд (900 скважин)
4.  data/03_generate_events.sql       ← событийный контур (~130k кривых)
5.  data/04_operational_tail.sql      ← оперативный хвост (10 WIP-рейсов)
6.  ddl/06_indexes.sql                ← 5 индексов + ANALYZE
7.  ddl/11_function.sql               ← PL/pgSQL-функция
8.  mart/13_mart_ddl.sql              ← витрина: DDL
9.  mart/14_mart_populate.sql         ← витрина: загрузка (SCD-2)
10. data/05_quality_checks.sql        ← 14 проверок качества
```

### Структура репозитория

```text
├── ddl/                          # DDL: таблицы, индексы, функция
│   ├── 00_database_settings.sql
│   ├── 01_schema_tables.sql
│   ├── 06_indexes.sql
│   └── 11_function.sql
├── data/                         # Генерация данных + протокол контроля качества
│   ├── 02_seed_reference.sql
│   ├── 03_generate_events.sql
│   ├── 04_operational_tail.sql
│   └── 05_quality_checks.sql
├── queries/                      # Бизнес-запросы, бенчмарки, тесты функции
│   ├── 07_bench_queries.sql
│   ├── 08_index_metrics.sql
│   ├── 09_index_experiments.sql
│   ├── 10_business_queries.sql
│   └── 12_function_tests.sql
├── queries_checks/               # Проверки схемы, данных, EXPLAIN, нормализация
│   ├── 00–06_schema_checks.sql
│   ├── 09_explain_Q1.sql / Q3.sql
│   ├── 011_check_for_Q1.sql / 012_check_for_Q5.sql
│   ├── 013_mart_diagnostics.sql
│   └── 014_normalization_demo.sql
├── queries_utility/              # Служебные скрипты
│   └── 06a_indexes_drop.sql
├── mart/                         # Витрина Кимбалла
│   ├── 13_mart_ddl.sql
│   ├── 14_mart_populate.sql
│   └── 15_mart_queries.sql
├── init_scripts/
│   └── init.sh                   # Точка входа контейнера
├── raw_normalization_demo_data_csv/
│   └── raw_gis_journal.csv       # Исходные данные для демонстрации 0НФ
├── report_business_Q/            # Результаты запросов + EXPLAIN (md)
├── report_indexes/               # EXPLAIN до/после, опыты, метрики (txt)
├── docker-compose.yml
└── README.md
```