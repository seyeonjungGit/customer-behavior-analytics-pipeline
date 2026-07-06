USE data_solution_challenge;

DROP TABLE IF EXISTS customers;

CREATE TABLE customers AS
SELECT
    user_id,
    first_name,
    last_name,
    job_title
FROM customers_tmp
WHERE job_title NOT LIKE '%Sales%'
  AND user_id != 'user_id';