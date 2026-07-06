WITH gov_users AS (
    SELECT DISTINCT
        user_id
    FROM pageviews
    WHERE url LIKE '%.gov%'
),
base AS (
    SELECT
        p.user_id,
        p.url,
        FROM_UNIXTIME(CAST(p.timestamp AS UNSIGNED)) AS timestamp_utc,
        ROW_NUMBER() OVER (
            PARTITION BY p.user_id
            ORDER BY FROM_UNIXTIME(CAST(p.timestamp AS UNSIGNED)) DESC, p.url DESC
        ) AS rn
    FROM pageviews p
    JOIN gov_users g
        ON p.user_id = g.user_id
),
user_pageview_stats AS (
    SELECT
        user_id,
        COUNT(*) AS pageview_cnt,
        COUNT(DISTINCT DATE(timestamp_utc)) AS visit_date_dcnt,
        DATE_ADD(MAX(timestamp_utc), INTERVAL 9 HOUR) AS datetime_kst_last,
        DATE_ADD(MIN(timestamp_utc), INTERVAL 9 HOUR) AS datetime_kst_first
    FROM base
    GROUP BY user_id
),
last_pages AS (
    SELECT
        user_id,
        MAX(CASE WHEN rn = 1 THEN url END) AS url_last_pageview,
        MAX(CASE WHEN rn = 2 THEN url END) AS url_before_last_pageview
    FROM base
    GROUP BY user_id
)
SELECT
    s.user_id,
    s.pageview_cnt,
    s.visit_date_dcnt,
    s.datetime_kst_last,
    s.datetime_kst_first,
    l.url_last_pageview,
    l.url_before_last_pageview
FROM user_pageview_stats s
JOIN last_pages l
    ON s.user_id = l.user_id
ORDER BY s.pageview_cnt DESC, s.user_id ASC
LIMIT 10;