SELECT count(*) AS runs_after_calibration
FROM gis.logging_run r JOIN gis.logging_tool t ON t.tool_id = r.tool_id
WHERE r.started_at::date > t.calibration_due_date;