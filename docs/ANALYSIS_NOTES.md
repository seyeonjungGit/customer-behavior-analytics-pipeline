# 추가 인사이트 마트 설계 노트

`data_pipeline.dig`가 만드는 기본 분석은 "무슨 일이 있었나(what happened)"를 보여주는 **전체 트래픽 관점**의 지표입니다. `additional_insight_mart.dig`는 여기서 한 단계 더 나아가 "누구에게 집중해야 하나(who matters)"를 보여주는 **고객 행동 관점**의 마트를 목표로 설계했습니다.

## 목차

- [1. 문제 정의](#1-문제-정의)
- [2. 탐색 과정](#2-탐색-과정)
- [3. 마트 스키마](#3-마트-스키마)
- [4. job_function 매핑 근거](#4-job_function-매핑-근거)
- [5. domain_category 매핑 근거](#5-domain_category-매핑-근거)
- [6. 대시보드 차트 설계 및 구현](#6-대시보드-차트-설계-및-구현)
- [7. 핵심 인사이트 요약](#7-핵심-인사이트-요약)

---

## 1. 문제 정의

가정한 시나리오는 B2B SaaS입니다.

- 회사는 이미 사용자 로그(`customers`, `pageviews`)를 보유하고 있다.
- 누가, 언제, 무엇을 보는지는 알지만, **어떤 고객군이 핵심 사용자인지**는 모른다.
- 기존 대시보드(고객 요청 기준)는 "전체 트래픽이 어떻게 움직이는가"라는 **운영 관점**의 질문(월별 트렌드, 피크타임, OS별 유저수)에만 답한다. 이것만으로는 "어떤 사용자가 어떤 콘텐츠에 관심 있는가"를 알 수 없어 콘텐츠 전략·타겟팅 같은 의사결정에는 쓸 수 없다.

두 데이터셋의 역할은 다음과 같이 나뉩니다.

| 데이터셋 | 내용 | 답하는 질문 |
|---|---|---|
| `customers` | `user_id`, `job_title` 등 고객 속성 | 고객은 누구인가? |
| `pageviews` | 방문 시각, URL, OS 등 행동 데이터 | 고객은 어떻게 행동하는가? |

이 둘을 `user_id`로 결합해야 "**어떤 고객이 어떤 행동을 하는가**"에 답할 수 있습니다 → `mart_additional_insight`.

## 2. 탐색 과정

최종적으로 `job_function × domain_category`를 메인 축으로 정하기까지, 몇 가지 다른 가설을 먼저 검증하고 기각했습니다. 결과가 나온 과정을 그대로 남깁니다.

1. **방문 빈도(참여도) 기반 세그먼트**: 유저를 방문 일수 기준으로 "자주 쓰는 고객 / 거의 안 쓰는 고객"으로 나누려 했으나, 실제 데이터를 확인해보니 유저별 방문일수(`visit_date_dcnt`)가 9~11일 사이로 거의 균일해서 유의미한 세그멘테이션이 불가능했습니다.
2. **OS × 직군, 요일 × 콘텐츠, OS × 콘텐츠** 조합도 함께 검증했지만, 표본이 작아 편차가 노이즈 수준이었습니다.
3. **직군(job_function) × 방문 콘텐츠 성격(domain_category)** 조합에서만 상대적으로 뚜렷한 편차(직군별 카테고리 비중이 갈리는 패턴)를 확인해, 이것을 메인 인사이트 축으로 채택했습니다.

이 과정에서 검토했지만 최종 스키마에서 **제외한 컬럼**이 있습니다.

- `engagement_segment`(방문일수 기반 참여도 세그먼트): 위 1번 이유로 의미 있는 분리가 되지 않아 제외했습니다.

> "확실한 진실"이 아니라 "파일럿 규모 데이터에서 관찰된 패턴이며, 실제 운영 데이터로 재검증이 필요하다"는 톤을 유지하는 것이 정직합니다. 직군당 표본이 10~180 pageview 수준이라 통계적으로 견고하다고 보기는 어렵습니다.

## 3. 마트 스키마

![Data Mart Structure](images/mart-structure.svg)

**그레인**: 1 row = 1 pageview (집계하지 않고 원본 grain을 유지 — Superset에서 자유롭게 교차필터링하기 위해)

| 컬럼명 | 원본/파생 | 산출 로직 |
|---|---|---|
| `user_id` | 원본 (pageviews) | 그대로 |
| `job_title` | 원본 (customers, JOIN) | 그대로 |
| `job_function` | 파생 | job_title 키워드 매칭 → 12개 그룹 ([4장](#4-job_function-매핑-근거) 참고) |
| `url` | 원본 (pageviews) | 그대로 |
| `domain` | 파생 | url에서 `://` 다음 `/` 전까지 추출 |
| `domain_category` | 파생 | domain 매칭 → 8개 그룹 ([5장](#5-domain_category-매핑-근거) 참고) |
| `operating_system` | 원본 (pageviews, DA 파트 산출물) | Windows / Macintosh / Linux / Other |
| `timestamp` | 원본 (pageviews) | Unix epoch 문자열 (요구사항에 따라 VARCHAR 유지) |
| `datetime_kst` | 파생 | timestamp(UTC epoch) → KST(+9h) 변환 |
| `visit_date_kst` | 파생 | `datetime_kst`의 날짜 부분 |
| `day_of_week` | 파생 | `datetime_kst` 기준 요일 3글자 약어(Mon~Sun) |
| `day_of_week_num` | 파생 | `datetime_kst` 기준 요일 번호(0=Mon ~ 6=Sun, `WEEKDAY()`) — 요일 정렬용 |
| `hour_of_day` | 파생 | `datetime_kst` 기준 시(0~23) |

컬럼 역할 구분(대시보드 설계 시 기준):

- **메인 인사이트 축**: `job_function` × `domain_category`
- **교차필터링용 보조 축**: `operating_system`, `day_of_week`(정렬은 `day_of_week_num`), `hour_of_day`

실제 SQL 구현은 [sql/05_mart/mart_additional_insight.sql](../sql/05_mart/mart_additional_insight.sql)을 참고하세요.

## 4. job_function 매핑 근거

`job_title`에는 `I`/`II`/`III`/`IV` 같은 레벨 표기가 섞여 있어, 레벨은 무시하고 핵심 직무 키워드로 그룹핑했습니다. `CASE WHEN`은 좁고 구체적인 패턴을 먼저, 넓은 패턴(Management 등)을 나중에 두어야 오매칭을 피할 수 있습니다.

| job_function | 매칭 키워드 | job_title 예시 |
|---|---|---|
| Sales-adjacent | `Account Executive` | Account Executive |
| Marketing | `Marketing`, `Media Planner` | Marketing Manager, Assistant Media Planner |
| Editorial/Writing | `Editor`, `Writer` | Senior Editor, Technical Writer |
| Academic | `Professor`, `Teacher` | Professor, Associate Professor |
| Healthcare | `Pharmacist`, `Nurse`, `Dental`, `Clinical`, `Therapy`, `Health Coach` | Pharmacist, Dental Hygienist, Health Coach |
| Data & Research | `Statistician`, `Actuary`, `Scientist`, `Research`, `Geologist` | Biostatistician, Staff Scientist, Geologist |
| Engineering | `Engineer`, `Developer`, `Systems Analyst`, `Circuit Design` | Software Engineer, Web Developer |
| Finance & Accounting | `Account`, `Auditor`, `Budget`, `Compensation`, `Payment` | Tax Accountant, Internal Auditor |
| Operations/Specialist | `Specialist`, `Coordinator`(오타 `Coordiator` 포함), `Chemist`, `GIS Technical Architect`, `Environmental` | Automation Specialist, Food Chemist |
| Admin & Support | `Assistant`, `Technician`, `Support`, `Recruiter`, `Librarian` | Legal Assistant, Desktop Support Technician |
| Management & Executive | `Manager`, `Director`, `VP`, `Executive` | Project Manager, VP Marketing |
| Other | (위에 해당 없음) | — |

이 순서(Sales-adjacent → Marketing → Editorial/Writing → Academic → Healthcare → Data & Research → Engineering → Finance & Accounting → Operations/Specialist → Admin & Support → Management & Executive → Other)대로 `CASE WHEN`을 쌓아야 "Marketing Manager"가 Management로 먼저 잡혀버리는 것 같은 오매칭을 막을 수 있습니다.

## 5. domain_category 매핑 근거

**패턴(TLD)으로 자동 매칭되는 것** — 하드코딩 불필요:

- `Government`: `.gov`, `.mil` 포함 도메인 전부 (`whitehouse.gov`, `army.mil`, `gov.uk` 등) + 스위스 연방정부 도메인 `admin.ch`은 예외로 하드코딩
- `Education`: `.edu`, `ac.uk` 포함 도메인 전부

**개별 도메인 하드코딩이 필요한 것**:

| domain_category | 대표 도메인 |
|---|---|
| News/Media | cnn.com, bbc.co.uk, nytimes.com, reuters.com, forbes.com, bloomberg.com, theguardian.com, techcrunch.com 등 |
| Social Media | facebook.com, twitter.com, instagram.com, linkedin.com, tumblr.com, vk.com, weibo.com 등 |
| E-commerce | amazon.\*, ebay.\*, etsy.com, alibaba.com, walmart.com, booking.com 등 |
| Dev/Tech | github.com, apache.org, mozilla.org, microsoft.com, apple.com, oracle.com 등 |
| Search/Portal | google.\*, bing.com, yahoo.com, naver.com, yandex.ru 등 |

나머지(개인 블로그 플랫폼, 파일 공유, 소규모/미분류 사이트 등)는 전부 `Other`로 묶습니다. 이때 **행을 드롭하지 않고 `Other`로 유지**하는 것이 중요합니다 — 만약 미분류 도메인 방문 기록을 지워버리면 그 유저의 전체 pageview 수 자체가 왜곡됩니다(예: 10번 방문 중 6번이 미분류 도메인이면, 드롭 시 4번만 남아 "활동이 적은 유저"로 잘못 보임). 분류가 안 될 뿐 방문 자체는 실재하는 데이터이기 때문입니다.

## 6. 대시보드 차트 설계 및 구현

**대시보드**: Customer Behavior Insight — 직군별 콘텐츠 소비 패턴 (Superset, `mart_additional_insight` 기반)

설계했던 7개 차트를 그대로 Superset에 구현했습니다. 차트마다 "왜 만들었는가 → 무슨 질문에 답하는가 → 어떤 의사결정으로 이어지는가" 순서로 정리하고, 실제 화면에서 관찰된 수치를 남깁니다.

### 1. job_function × domain_category 비중 (메인 앵커 차트)

![job_function x domain_category 비중](images/mart-job-function-x-domain-category.png)

- **왜**: 직군마다 소비하는 콘텐츠 성격이 다른지 한눈에 비교하기 위해
- **질문**: 어떤 직군이 어떤 카테고리에 상대적으로 더 쏠려 있는가?
- **의사결정**: Editorial/Writing은 Government 비중이, Sales-adjacent는 News/Media 비중이 다른 직군 대비 눈에 띄게 높음 → 직군별로 콘텐츠·캠페인 메시지를 다르게 설계할 근거 ([7장](#7-핵심-인사이트-요약)의 42.1%/48.0% 수치가 이 차트의 근거)

### 2. job_function별 pageview 수

![job_function별 pageview 수](images/mart-job-function-pageview-count.png)

- **왜**: 차트1의 비중이 몇 건을 근거로 한 숫자인지 표본 크기를 투명하게 공개하기 위해
- **질문**: 이 직군의 관찰치가 믿을 만한 크기인가?
- **실측**: Engineering 182건 > Finance & Accounting 122건 > Healthcare 121건 > Operations/Specialist 111건 > ... > Editorial/Writing 40건 > Sales-adjacent 10건
- **의사결정**: Sales-adjacent(10건), Editorial/Writing(40건)처럼 표본이 작은 직군은 차트1의 비중을 "확정적 결론"이 아니라 "경향성 참고용"으로만 써야 함

### 3. domain_category 전체 분포

![domain_category 전체 분포](images/mart-domain-category-distribution.png)

- **왜**: 전체 pageview가 어떤 콘텐츠 카테고리로 흩어져 있는지 개요 파악
- **질문**: 전체적으로 어떤 콘텐츠 카테고리 소비가 가장 큰가?
- **실측**: `Other` 548건(57.68%)이 압도적이고, 분류된 것 중에서는 News/Media 113건(11.90%) > Dev/Tech 63건(6.63%) > Education 57건(6.00%) > Government 55건(5.79%) > Search/Portal 46건(4.84%) > E-commerce 40건(4.21%) > Social Media 28건(2.95%) 순. 합계 950건은 `mart_row_cnt`(950)와 정확히 일치.
- **의사결정 예시**: 분류 가능한 콘텐츠 중에서는 News/Media 비중이 가장 크므로, 뉴스/미디어 파트너십이 우선순위 후보

### 4. operating_system × job_function

![operating_system x job_function](images/mart-os-x-job-function.png)

- **왜**: 직군별 플랫폼 사용 경향 확인
- **질문**: 특정 직군이 특정 OS에 쏠려 있는가?
- **의사결정**: 직군별 OS 비중 편차가 있는 만큼, QA/호환성 투자를 그 직군이 많이 쓰는 OS에 맞춰 우선순위화하는 근거로 사용

### 5. day_of_week별 pageview 수

![day_of_week별 pageview 수](images/mart-day-of-week.png)

- **왜**: 요일별 트래픽 패턴 확인
- **질문**: 어느 요일에 방문이 몰리는가?
- **실측**: Sat 168건이 가장 높고 Wed 119건 / Sun 117건이 가장 낮음, 나머지 요일(Mon 126, Tue 146, Thu 137, Fri 137)은 비교적 고른 분포
- **의사결정**: 콘텐츠·알림 발송을 트래픽이 몰리는 토요일에 맞추거나, 반대로 낮은 요일에 프로모션을 배치하는 타이밍 전략에 참고

### 6. hour_of_day별 pageview 수

![hour_of_day별 pageview 수](images/mart-hour-of-day.png)

- **왜**: 하루 중 방문이 몰리는 시간대 확인
- **질문**: 몇 시에 트래픽이 몰리는가?
- **실측**: 4~5시(48~49건), 17시(48건), 22시(46건)에 국지적 피크가 있지만 전체적으로 뚜렷한 단일 피크 없이 완만하게 분산됨
- **의사결정**: 단일 피크가 없다는 것 자체가 인사이트 — 사용자가 여러 시간대(지역)에 분산되어 있을 가능성을 시사하며, 서버 용량 계획을 특정 시간대에 몰아서 세울 필요는 적다는 판단 근거

### 7. 상세 드릴다운 테이블

![상세 테이블](images/mart-detail-table.png)

- **왜**: 위 차트에서 필터를 걸었을 때 구체적으로 어떤 사용자·행이 해당하는지 확인
- **질문**: 이 세그먼트에 정확히 누가 포함되는가?
- **의사결정**: 특정 세그먼트(예: Government 콘텐츠를 많이 보는 Editorial/Writing 직군)를 클릭했을 때 실제 `user_id`/`job_title`까지 drill-down해서 검증 가능

### 교차필터링 연결 방식

두 가지를 함께 사용합니다.

1. 차트 클릭 기반 필터: 차트1의 특정 막대를 클릭하면 차트2~7이 해당 `job_function`/`domain_category` 조합으로 자동 필터링 (Superset native Cross-Filtering)
2. 대시보드 상단 필터박스: `job_function`, `domain_category`, `operating_system`, `day_of_week`를 드롭다운으로 고정 배치

이 구성으로 "메인 인사이트(1) + 표본 크기 투명 공개(2) + 탐색용 보조축(4~6) + 디테일 확인(7)" 구조가 완성됩니다.

## 7. 핵심 인사이트 요약

> 아래 수치는 이 저장소의 `mart_additional_insight`를 실제로 생성해 검증한 값입니다. **미분류(`Other`) 도메인은 "콘텐츠 성격을 알 수 없는 방문"이라 분모에서 제외**하고, 분류에 성공한 카테고리들 사이에서의 비중으로 계산했습니다 (예: Editorial/Writing 총 40건 중 `Other` 21건을 제외한 19건 중 Government 8건 → 8/19 ≈ 42.1%).

### 발견: 직군마다 소비하는 콘텐츠 성격이 갈린다

직군에 따라 관심 콘텐츠의 성격이 다르게 나타났다. 특히 Editorial/Writing 직군은 (미분류 제외 기준) 정부(Government) 관련 콘텐츠 소비 비중이 약 42.1%로 다른 직군 대비 뚜렷하게 높았고, Data & Research 직군은 News/Media 콘텐츠 비중이 약 48.0%로 가장 높았다. 직군별로 차별화된 콘텐츠 전략이 필요함을 시사하는 패턴이다.

### 근거: 두 테이블을 결합한 팩트 테이블로 재설계

`customers`의 `job_title`을 12개 `job_function`으로 그룹핑하고, `pageviews`의 `url`을 도메인 단위로 파싱해 8개 `domain_category`(Government/Education/News-Media 등)로 재분류했다. 1 row = 1 pageview 그레인을 유지한 팩트 테이블로 마트를 설계해 Superset에서 자유롭게 교차필터링이 가능하게 했다. 메인 차트(100% Stacked Bar)는 직군별 콘텐츠 구성 비율을, 보조 차트(OS/요일/시간대)는 세부 패턴 탐색을 지원한다. 탐색 과정에서 처음엔 방문 빈도 기반 참여도 세그먼트를 시도했으나 유저별 방문일수가 9~11일로 편차가 거의 없어 무의미함을 확인했고([2장](#2-탐색-과정)), 이후 "콘텐츠 구성" 관점으로 전환했다.

### 시사점: 세그먼트 타겟팅에 활용 가능하지만, 검증은 아직 남아있다

직군별 콘텐츠 선호가 확인되면 콘텐츠·광고 타겟팅을 직군 세그먼트별로 차별화할 수 있다. 예를 들어 Editorial/Writing 대상 캠페인은 정책·공공 관련 메시지가, Data & Research 대상은 뉴스/미디어 파트너십이 효과적일 수 있다는 가설을 세울 수 있다. 다만 현재 파일럿 데이터(직군당 10~180 pageview)는 방향성 확인 수준이며, 실제 운영 데이터로 검증이 필요하다.
