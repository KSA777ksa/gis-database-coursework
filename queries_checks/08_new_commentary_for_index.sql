COMMENT ON INDEX gis.ix_run_defect_crew_time IS
    'Частичный составной B-tree: 2 978 из 22 761 (13.1%) — только брак и частичная приёмка; разбор по бригаде и периоду';

COMMENT ON INDEX gis.ix_run_defect_crew_time IS
    'Частичный составной B-tree по (crew_id, started_at): в индекс входят только рейсы со статусом Брак или Принят частично; оперативный разбор качества по бригаде и периоду';