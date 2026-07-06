USE data_solution_challenge;

SELECT
    COUNT(*) AS total_pageviews
FROM pageviews p
LEFT JOIN customers c
    ON p.user_id = c.user_id
WHERE p.operating_system = 'Windows'
   OR c.job_title LIKE '%Engineer%';