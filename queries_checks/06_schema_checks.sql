SELECT t.tool_model, t.serial_no, t.tool_kind, c.contractor_name,
       count(*) AS runs, round(count(*)/8.0) AS per_year
FROM logging_run r
JOIN logging_tool t ON t.tool_id = r.tool_id
JOIN contractor c   ON c.contractor_id = t.contractor_id
GROUP BY 1,2,3,4 ORDER BY 5 DESC LIMIT 8;