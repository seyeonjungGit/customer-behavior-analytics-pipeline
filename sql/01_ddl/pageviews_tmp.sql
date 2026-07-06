USE data_solution_challenge;

CREATE TABLE IF NOT EXISTS pageviews_tmp (
    user_id VARCHAR(36),
    url VARCHAR(255),
    user_agent VARCHAR(512),
    timestamp VARCHAR(20)
);
