USE data_solution_challenge;

DROP TABLE IF EXISTS pageviews;

CREATE TABLE pageviews AS
SELECT
    user_id,
    url,
    user_agent,
    timestamp,
    CASE
        WHEN user_agent LIKE '%Windows%' THEN 'Windows'
        WHEN user_agent LIKE '%Mac%' THEN 'Macintosh'
        WHEN user_agent LIKE '%Linux%' THEN 'Linux'
        ELSE 'Other'
    END AS operating_system
FROM pageviews_tmp
WHERE user_id != 'user_id';