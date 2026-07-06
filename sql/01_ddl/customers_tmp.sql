USE data_solution_challenge;

CREATE TABLE IF NOT EXISTS customers_tmp (
    user_id VARCHAR(36),
    first_name VARCHAR(100),
    last_name VARCHAR(100),
    job_title VARCHAR(255)
);