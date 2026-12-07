SELECT c.contractor_name, count(*) AS runs,
       round(100.0*count(*)/sum(count(*)) OVER (), 1) AS share_pct
FROM logging_run r JOIN crew cr ON cr.crew_id=r.crew_id JOIN contractor c ON c.contractor_id=cr.contractor_id
GROUP BY 1 ORDER BY 2 DESC;