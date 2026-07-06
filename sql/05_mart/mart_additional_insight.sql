-- ============================================================
-- mart_additional_insight
-- 그레인: 1 row = 1 pageview
-- 목적: 직군(job_function) x 방문 콘텐츠 성격(domain_category) 교차 분석
--       + operating_system / day_of_week / hour_of_day 를 탐색용 필터 축으로 제공
-- ============================================================

DROP TABLE IF EXISTS mart_additional_insight;

CREATE TABLE mart_additional_insight AS

WITH base AS (
    -- Step 1: pageviews + customers 를 user_id 로 결합
    -- customers 테이블은 이미 DA 파트에서 job_title LIKE '%Sales%' 인 레코드가 제외된 상태.
    -- 그 유저들의 pageview 도 이 마트에서는 자연스럽게 제외되도록 INNER JOIN 사용.
    SELECT
        p.user_id,
        c.job_title,
        p.url,
        p.operating_system,
        p.timestamp
    FROM pageviews p
    INNER JOIN customers c
        ON p.user_id = c.user_id
),

with_job_function AS (
    -- Step 2: job_title -> job_function
    -- 주의: CASE WHEN 은 위에서부터 먼저 매칭되는 조건이 우선 적용됨.
    -- 좁고 구체적인 패턴(Sales-adjacent, Marketing 등)을 먼저, 넓은 패턴(Management)을 나중에 배치.
    SELECT
        b.*,
        CASE
            WHEN job_title LIKE '%Account Executive%' THEN 'Sales-adjacent'
            WHEN job_title LIKE '%Marketing%' OR job_title LIKE '%Media Planner%' THEN 'Marketing'
            WHEN job_title LIKE '%Editor%' OR job_title LIKE '%Writer%' THEN 'Editorial/Writing'
            WHEN job_title LIKE '%Professor%' OR job_title LIKE '%Teacher%' THEN 'Academic'
            WHEN job_title LIKE '%Pharmacist%' OR job_title LIKE '%Nurse%'
                 OR job_title LIKE '%Dental%' OR job_title LIKE '%Clinical%'
                 OR job_title LIKE '%Therapy%' OR job_title LIKE '%Health Coach%' THEN 'Healthcare'
            WHEN job_title LIKE '%Statistician%' OR job_title LIKE '%Actuary%'
                 OR job_title LIKE '%Scientist%' OR job_title LIKE '%Research%'
                 OR job_title LIKE '%Geologist%' THEN 'Data & Research'
            WHEN job_title LIKE '%Engineer%' OR job_title LIKE '%Developer%'
                 OR job_title LIKE '%Systems Analyst%' OR job_title LIKE '%Circuit Design%' THEN 'Engineering'
            WHEN job_title LIKE '%Account%' OR job_title LIKE '%Auditor%'
                 OR job_title LIKE '%Budget%' OR job_title LIKE '%Compensation%'
                 OR job_title LIKE '%Payment%' THEN 'Finance & Accounting'
            WHEN job_title LIKE '%Specialist%' OR job_title LIKE '%Coordinator%'
                 OR job_title LIKE '%Coordiator%' OR job_title LIKE '%Chemist%'
                 OR job_title LIKE '%GIS Technical Architect%' OR job_title LIKE '%Environmental%' THEN 'Operations/Specialist'
            WHEN job_title LIKE '%Assistant%' OR job_title LIKE '%Technician%'
                 OR job_title LIKE '%Support%' OR job_title LIKE '%Recruiter%'
                 OR job_title LIKE '%Librarian%' THEN 'Admin & Support'
            WHEN job_title LIKE '%Manager%' OR job_title LIKE '%Director%'
                 OR job_title LIKE '%VP%' OR job_title LIKE '%Executive%' THEN 'Management & Executive'
            ELSE 'Other'
        END AS job_function
    FROM base b
),

with_domain AS (
    -- Step 3-1: url -> domain 추출
    -- 예: http://cnn.com/lorem/ipsum.html -> cnn.com
    SELECT
        w.*,
        SUBSTRING_INDEX(
            SUBSTRING_INDEX(url, '://', -1),
            '/', 1
        ) AS domain
    FROM with_job_function w
),

with_domain_category AS (
    -- Step 3-2: domain -> domain_category
    -- Government/Education 은 TLD 패턴으로, 나머지는 하드코딩 리스트로 매칭.
    SELECT
        d.*,
        CASE
            WHEN domain LIKE '%.gov%' OR domain LIKE '%.mil%' OR domain LIKE '%admin.ch%' THEN 'Government'
            WHEN domain LIKE '%.edu%' OR domain LIKE '%ac.uk%' THEN 'Education'
            WHEN domain IN (
                'cnn.com','bbc.co.uk','nytimes.com','reuters.com','forbes.com','bloomberg.com',
                'businessinsider.com','businessweek.com','washingtonpost.com','latimes.com',
                'usatoday.com','npr.org','economist.com','wired.com','techcrunch.com',
                'arstechnica.com','engadget.com','mashable.com','huffingtonpost.com',
                'theguardian.com','guardian.co.uk','telegraph.co.uk','thetimes.co.uk',
                'dailymail.co.uk','independent.co.uk','foxnews.com','cbsnews.com','nbcnews.com',
                'cnbc.com','marketwatch.com','time.com','newyorker.com','theatlantic.com',
                'slate.com','salon.com','chicagotribune.com','boston.com','seattletimes.com',
                'nydailynews.com','nymag.com','usnews.com','theglobeandmail.com','spiegel.de',
                'ft.com','scientificamerican.com','nature.com','businesswire.com','prnewswire.com',
                'prweb.com','sbwire.com','patch.com','pbs.org'
            ) THEN 'News/Media'
            WHEN domain IN (
                'facebook.com','twitter.com','instagram.com','linkedin.com','myspace.com',
                'tumblr.com','vk.com','weibo.com','xing.com','disqus.com','ning.com',
                'multiply.com','skyrock.com','netlog.com'
            ) THEN 'Social Media'
            WHEN domain IN (
                'amazon.com','amazon.co.jp','amazon.co.uk','amazon.de','alibaba.com','taobao.com',
                '1688.com','ebay.com','ebay.co.uk','etsy.com','walmart.com','booking.com',
                'kickstarter.com','indiegogo.com','cafepress.com','bigcartel.com','shutterfly.com',
                'vistaprint.com','rakuten.co.jp','marriott.com','ihg.com'
            ) THEN 'E-commerce'
            WHEN domain IN (
                'github.com','github.io','apache.org','mozilla.com','mozilla.org','w3.org',
                'drupal.org','joomla.org','gnu.org','php.net','mysql.com','oracle.com','ibm.com',
                'microsoft.com','apple.com','adobe.com','dell.com','hp.com','intel.com',
                'symantec.com','skype.com','cloudflare.com','dropbox.com','opera.com',
                'netscape.com','opensource.org','java.com'
            ) THEN 'Dev/Tech'
            WHEN domain IN (
                'google.com','google.co.uk','google.de','google.fr','google.it','google.pl',
                'google.ru','google.com.au','google.com.br','google.com.hk','google.ca',
                'google.cn','google.co.jp','bing.com','yahoo.com','naver.com','yandex.ru',
                'ask.com','aol.com','about.com','alexa.com','hao123.com','sogou.com'
            ) THEN 'Search/Portal'
            ELSE 'Other'
        END AS domain_category
    FROM with_domain d
),

with_datetime AS (
    -- Step 4: timestamp(string, unix epoch, UTC 기준) -> KST datetime -> day_of_week, hour_of_day
    SELECT
        c.*,
        CONVERT_TZ(
            FROM_UNIXTIME(CAST(timestamp AS UNSIGNED)),
            '+00:00', '+09:00'
        ) AS datetime_kst,
        LEFT(
            DAYNAME(
                CONVERT_TZ(FROM_UNIXTIME(CAST(timestamp AS UNSIGNED)), '+00:00', '+09:00')
            ), 3
        ) AS day_of_week,
	WEEKDAY(
            CONVERT_TZ(FROM_UNIXTIME(CAST(timestamp AS UNSIGNED)), '+00:00', '+09:00')
        ) AS day_of_week_num,
        HOUR(
            CONVERT_TZ(FROM_UNIXTIME(CAST(timestamp AS UNSIGNED)), '+00:00', '+09:00')
        ) AS hour_of_day
    FROM with_domain_category c
)

SELECT
    user_id,
    job_title,
    job_function,
    url,
    domain,
    domain_category,
    operating_system,
    timestamp,
    datetime_kst,
    DATE(datetime_kst) AS visit_date_kst,
    day_of_week,
    day_of_week_num, 
    hour_of_day
FROM with_datetime;
