# Customer Behavior Analytics Pipeline

## 목차

- [1. 프로젝트 개요](#프로젝트-개요)
- [2. 아키텍처](#아키텍처)
- [3. 프로젝트 구조](#프로젝트-구조)
- [4. 실행 환경](#실행-환경)
- [5. 사전 준비](#사전-준비)
  - [5.1 MySQL / Docker Network 실행](#1-mysql--docker-network-실행)
  - [5.2 Embulk Wrapper Script 설정](#2-embulk-wrapper-script-설정)
  - [5.3 Digdag 실행 환경](#3-digdag-실행-환경)
- [6. Workflow 실행](#workflow-실행)
- [7. Workflow 수행 순서](#workflow-수행-순서)
- [8. Superset 대시보드 연결](#superset-대시보드-연결)
- [9. Troubleshooting](#troubleshooting)
- [10. 구현 특징](#구현-특징)
- [11. 참고 사항](#참고-사항)

---

## 프로젝트 개요

본 프로젝트는 CSV 원본 데이터를 적재하여 MySQL에서 전처리·분석하고, 파생 데이터마트를 만든 뒤 Superset으로 시각화하는 **End-to-End 데이터 파이프라인**입니다.(2026.07.02~2026.07.06 수행)

두 단계로 구성되어 있습니다.

1. **기본 파이프라인** (`data_pipeline.dig`) — Digdag로 오케스트레이션하여 Embulk로 CSV를 MySQL에 적재하고, SQL로 전처리 및 기본 분석을 수행합니다.
2. **추가 인사이트 마트** (`additional_insight_mart.dig`) — 1단계 결과(`customers`, `pageviews`)를 `user_id`로 결합하여 직군(job_function) × 방문 콘텐츠(domain_category) × 시간대 축을 가진 `mart_additional_insight` 테이블을 생성하고, 이를 Superset 대시보드의 데이터 소스로 사용합니다.

두 워크플로우는 `run_all.dig` 하나로 순서대로 실행할 수 있습니다.

설계 배경과 대시보드 기획 의도는 [docs/ANALYSIS_NOTES.md](docs/ANALYSIS_NOTES.md)에, 개발 환경·Embulk·SQL 관련 기술 배경은 [docs/TECH_NOTES.md](docs/TECH_NOTES.md)에 정리했습니다.

---

## 아키텍처

![System Architecture](docs/images/architecture.svg)

*(FigJam으로 생성됨 — [원본 파일에서 직접 수정하기](https://www.figma.com/board/JJx7w7u8traqpRSxfzxTjd))*

CSV를 Embulk가 MySQL(Docker)에 적재하고, Digdag(`data_pipeline.dig` → `additional_insight_mart.dig`)가 DDL·Transform·Mart SQL 실행을 오케스트레이션합니다. MySQL과 Superset은 같은 Docker network(`infra_network`)로 연결되어 있고, Superset이 `customers`/`pageviews`/`mart_additional_insight`를 읽어 대시보드를 구성합니다.

<details>
<summary>텍스트 버전 (다이어그램이 안 보일 때)</summary>

```text
CSV
 │
 ▼
Embulk  ──────────────┐
 │                     │  data_pipeline.dig
 ▼                     │  (ddl → cleanup → ingest → transform → analysis)
MySQL (Docker) ◄───────┘
 │
 │  additional_insight_mart.dig
 ▼  (customers + pageviews → mart_additional_insight)
MySQL (mart_additional_insight)
 │
 ▼
Superset (Docker)
 │
 ▼
Dashboard
```

</details>

---

## 프로젝트 구조

```text
.
├── data/                         # 원본 CSV
│   ├── customers_1.csv
│   ├── customers_2.csv
│   ├── pageviews_1.csv
│   └── pageviews_2.csv
│
├── embulk/                       # CSV -> MySQL 적재 설정
│   ├── customers_1.yml
│   ├── customers_2.yml
│   ├── pageviews_1.yml
│   └── pageviews_2.yml
│
├── sql/
│   ├── 01_ddl/                   # 임시 테이블 생성
│   ├── 02_cleanup/               # 임시 테이블 초기화
│   ├── 03_transform/             # customers / pageviews 정제
│   ├── 04_analysis/              # 기본 분석 쿼리
│   └── 05_mart/                  # 추가 인사이트 마트
│
├── docker/
│   ├── mysql-compose.yml
│   ├── superset-compose.yml
│   ├── Dockerfile                # Superset 드라이버 이미지
│   ├── superset_config.py
│   └── .env.example              # SUPERSET_SECRET_KEY 등 (복사해서 .env로 사용)
│
├── scripts/
│   ├── 00_setup_network.sh       # infra_network 생성 (idempotent)
│   └── 01_setup_superset.sh      # superset db upgrade / admin 계정 생성 / init
│
├── docs/
│   ├── ANALYSIS_NOTES.md         # 마트 설계 배경 및 대시보드 기획 노트
│   ├── TECH_NOTES.md             # 개발 환경 / Embulk / SQL 기술 노트
│   └── images/
│       ├── architecture.svg              # 시스템 아키텍처 다이어그램 (FigJam)
│       ├── mart-structure.svg            # 데이터 마트 구조 다이어그램 (FigJam)
│       ├── dashboard-customer-requested.png   # 기본 대시보드 스크린샷
│       └── mart-*.png                    # 추가 인사이트 대시보드 차트별 스크린샷
│
├── data_pipeline.dig             # 1단계: 적재 + 전처리 + 분석
├── additional_insight_mart.dig   # 2단계: 추가 인사이트 마트 생성
├── run_all.dig                   # 1, 2단계를 순서대로 실행하는 마스터 워크플로우
└── logs/
```

---

## 실행 환경

- Ubuntu (WSL2)
- Docker / Docker Compose
- MySQL 8.0 (Docker)
- Java 11 (Digdag 전용) / Superset 컨테이너는 Java 불필요
- Digdag 0.10.5
- Embulk
- Apache Superset 6.0.0 (Docker)

---

## 사전 준비

### 1. MySQL / Docker Network 실행

MySQL과 Superset 컨테이너는 서로 다른 compose 파일로 실행되므로, 먼저 공용 external network를 만들고 MySQL을 띄웁니다.

```bash
./scripts/00_setup_network.sh
docker compose -f docker/mysql-compose.yml up -d
```

### 2. Embulk Wrapper Script 설정

```bash
vi ~/bin/embulk
```

```bash
#!/bin/bash
exec java -jar "$HOME/bin/embulk.jar" "$@"
```

```bash
chmod +x ~/bin/embulk
export PATH="$HOME/bin:$PATH"   # ~/.bashrc 에 등록
embulk --version
```

> `embulk/*.yml`의 `driver_path`는 `~/jdbc/mysql-connector-j-8.4.0.jar` 절대경로를 참조합니다. 이 Embulk 버전은 설정 파일 내 환경변수 치환을 지원하지 않으므로, 아래 [Troubleshooting](#troubleshooting) 안내에 따라 정확히 이 경로에 드라이버를 받아두어야 합니다.

### 3. Digdag 실행 환경

Digdag 0.10.5는 Java 11에서만 정상 동작합니다.

```bash
export JAVA_HOME=/usr/lib/jvm/java-11-openjdk-amd64
export PATH="$JAVA_HOME/bin:$HOME/bin:$PATH"

java -version
digdag --version
```

---

## Workflow 실행

프로젝트 루트(이 README가 있는 위치)에서 실행합니다. Embulk와 SQL 파일의 상대 경로가 이 위치를 기준으로 하기 때문입니다.

전체 파이프라인(적재 → 분석 → 마트 생성)을 한 번에 실행:

```bash
digdag run run_all.dig --rerun 2>&1 | tee logs/end_to_end_run.log
```

단계별로 나눠서 실행하고 싶다면:

```bash
digdag run data_pipeline.dig --rerun
digdag run additional_insight_mart.dig --rerun
```

> `--rerun`은 세션은 유지한 채 이미 성공한 태스크도 다시 실행합니다. SQL이나 embulk 설정을 고치고 같은 날 다시 확인하고 싶을 때는 이 옵션이 필요합니다 (없으면 Digdag가 성공한 태스크를 `Skipped`로 건너뜁니다). 아예 새 세션으로 취급하고 싶다면 `--session "yyyy-MM-dd HH:mm:ss"`를 대신 사용하세요. 자세한 차이는 [docs/TECH_NOTES.md](docs/TECH_NOTES.md#8-자주-쓰는-명령어) 참고.

---

## Workflow 수행 순서

### 1단계 — `data_pipeline.dig`

1. **DDL**: `customers_tmp`, `pageviews_tmp` 생성
2. **Cleanup**: 임시 테이블 TRUNCATE (재실행 시 중복 적재 방지)
3. **Ingest**: Embulk로 4개 CSV를 임시 테이블에 적재
4. **Transform**:
   - `customers`: `job_title`에 "Sales" 포함된 레코드 제외
   - `pageviews`: `user_agent` 기반 `operating_system`(Windows/Macintosh/Linux/Other) 컬럼 생성
5. **Analysis**:
   - Windows 사용자 또는 직함에 Engineer가 포함된 사용자의 총 페이지뷰 수
   - `.gov` 도메인 방문자 중 페이지뷰 수 상위 10명

### 2단계 — `additional_insight_mart.dig`

`customers` × `pageviews`를 `user_id`로 결합하여 `mart_additional_insight` 테이블을 생성합니다.

- `job_title` → `job_function`(Engineering, Marketing, Management & Executive 등)으로 그룹화
- `url` → `domain` → `domain_category`(Government, News/Media, Social Media, E-commerce, Dev/Tech, Search/Portal 등)로 분류
- `timestamp`(UTC epoch) → KST 변환 후 `day_of_week`, `hour_of_day` 파생
- 생성 후 row count 및 `job_function x domain_category` 미리보기를 출력하여 검증

설계 배경은 [docs/ANALYSIS_NOTES.md](docs/ANALYSIS_NOTES.md) 참고.

---

## Superset 대시보드 연결

MySQL(`data-solution-mysql`)과 Superset(`superset-light`)은 공용 `infra_network`로 연결되어 있어야 합니다. `scripts/00_setup_network.sh`로 네트워크를 먼저 만들어 두면 됩니다.

`docker/.env`는 필수입니다. `docker/superset_config.py`가 `SUPERSET_SECRET_KEY`를 환경변수에서 읽어 Superset의 `SECRET_KEY`로 사용하므로, 이 값이 없으면 컨테이너가 기동에 실패합니다. `scripts/01_setup_superset.sh`도 같은 파일에서 `SUPERSET_ADMIN_USER`/`SUPERSET_ADMIN_PASSWORD`를 읽어 관리자 계정을 생성합니다.

```bash
cp docker/.env.example docker/.env
# docker/.env를 열어 SUPERSET_SECRET_KEY를 무작위 문자열로 교체 (예: openssl rand -base64 42)

docker compose -f docker/superset-compose.yml up -d --build

# 최초 1회만 실행 (계정/메타DB 초기화, superset_home 볼륨에 영구 저장됨)
./scripts/01_setup_superset.sh
```

접속: [http://localhost:8088](http://localhost:8088)

Database 연결 시 Connection URI:

```text
mysql+pymysql://root:root@data-solution-mysql:3306/data_solution_challenge
```

이후 **Datasets → + Dataset**에서 `data_solution_challenge` 스키마의 `customers`, `pageviews`, `mart_additional_insight` 테이블을 등록하고 차트/대시보드를 구성하면 됩니다.

### 대시보드

`data_pipeline.dig`가 만드는 `customers`/`pageviews`를 바로 연결한 **Customer-Requested Insight** 대시보드입니다. 총 Pageviews, Distinct Users, 월별 추이, 시간대별 Pageviews, OS별 유저 분포처럼 "전체 트래픽이 어떻게 움직이는가"를 보여주는 운영 관점의 대시보드입니다.

![Customer-Requested Insight dashboard](docs/images/dashboard-customer-requested.png)

`mart_additional_insight` 기반의 직군별 콘텐츠 소비 패턴 대시보드(**Customer Behavior Insight**)는 설계 배경과 차트별 캡션까지 [docs/ANALYSIS_NOTES.md](docs/ANALYSIS_NOTES.md#6-대시보드-차트-설계-및-구현)에 정리했습니다.

---

## Troubleshooting

### 1. MySQL 8 인증 오류 (`caching_sha2_password`)

Embulk 기본 JDBC Driver(5.1.x)는 MySQL 8 기본 인증 방식을 지원하지 않습니다. 최신 드라이버를 받아 절대경로로 지정합니다.

```bash
mkdir -p ~/jdbc
cd ~/jdbc
wget https://repo1.maven.org/maven2/com/mysql/mysql-connector-j/8.4.0/mysql-connector-j-8.4.0.jar
```

```yaml
driver_path: ${HOME 경로 입력}/jdbc/mysql-connector-j-8.4.0.jar
options:
  allowPublicKeyRetrieval: true
  useSSL: false
```

### 2. Digdag Java 실행 오류 (`Unrecognized VM option 'AggressiveOpts'`)

Digdag 공식 문서 기준 지원 Java는 Java 8 또는 11입니다. Digdag 실행 파일 안의 `-XX:+AggressiveOpts` 옵션은 Java 11에서 deprecated되었다가 Java 17 이상에서 완전히 제거되어, Java 17 이상 환경에서 실행하면 위 오류가 발생합니다. Java 11을 별도 설치하고 Digdag 전용 Wrapper Script를 사용합니다.

```bash
sudo apt update
sudo apt install -y openjdk-11-jre

# 설치된 경로 확인 (보통 java-11-openjdk-amd64)
ls /usr/lib/jvm
```

```bash
cat > ~/bin/digdag11 <<'EOF'
#!/bin/bash
export JAVA_HOME=/usr/lib/jvm/java-11-openjdk-amd64
export PATH="$JAVA_HOME/bin:$PATH"
exec ~/bin/digdag "$@"
EOF
chmod +x ~/bin/digdag11
```

```bash
digdag11 --version
digdag11 run run_all.dig --rerun
```

시스템 전체 기본 Java를 11로 바꾸는 대신 이렇게 Digdag 실행에만 국한된 wrapper를 쓰는 이유는, 다른 도구(예: Superset 관련 스크립트)가 의존할 수 있는 시스템 기본 Java 버전을 건드리지 않기 위해서입니다.

### 3. Superset ↔ MySQL 연결 실패

증상: `Could not load database driver: MySQLEngineSpec`, `ModuleNotFoundError: No module named 'pymysql'`, 또는 Database 목록에 MySQL이 안 보임.

원인은 보통 다음 세 가지 중 하나입니다.

1. Superset 컨테이너와 MySQL 컨테이너가 서로 다른 Docker Network에 있음 → 둘 다 `infra_network`를 사용해야 함
2. Superset 이미지에 `pymysql` / `mysqlclient` 드라이버가 없음 → 이 프로젝트의 `docker/Dockerfile`이 빌드 시점에 설치하도록 구성되어 있음
3. 드라이버를 Superset이 실제 사용하는 Python venv(`/app/.venv/bin/python`)가 아닌 다른 경로에 설치함

Database 연결과 SQL Lab 조회까지는 되는데 **Chart 렌더링만** `ModuleNotFoundError: No module named 'MySQLdb'`로 실패한다면, `pymysql`(연결용)과 `mysqlclient`(Superset 내부 컬럼 타입 매핑용)는 서로 대체재가 아니라 둘 다 필요하기 때문입니다. 이 프로젝트의 Dockerfile은 둘 다 설치하지만, 원인이 궁금하면 [docs/TECH_NOTES.md](docs/TECH_NOTES.md#6-superset-설치와-트러블슈팅)에 정리했습니다.

연결 테스트:

```bash
docker exec -it superset-light python -c "import pymysql; print(pymysql.__file__)"
docker network ls
docker inspect superset-light --format '{{json .NetworkSettings.Networks}}'
docker inspect data-solution-mysql --format '{{json .NetworkSettings.Networks}}'
```

Dataset 화면에서 Schema/Table이 안 보이면 먼저 SQL Lab에서 연결이 정상인지 확인합니다.

```sql
SHOW TABLES;
```

---

## 구현 특징

- Digdag로 적재부터 마트 생성까지 End-to-End Workflow를 자동화하고, `run_all.dig`로 두 단계를 하나의 명령으로 재현할 수 있도록 구성했습니다.
- Embulk로 여러 CSV 파일을 MySQL에 자동 적재하도록 구성했습니다.
- SQL을 DDL → Cleanup → Transform → Analysis → Mart 단계로 분리해 유지보수성을 높였습니다.
- CTE와 Window Function을 활용해 분석 SQL과 마트 생성 SQL을 구현했습니다.
- MySQL과 Superset을 별도 Docker Compose로 분리하고 external network로 연결해, 리소스가 제한된 환경(8GB RAM)에서도 가볍게 구동할 수 있도록 구성했습니다.

---

## 참고 사항

- Timestamp 컬럼은 원본 요구사항에 따라 VARCHAR 타입으로 적재합니다.
- 데이터 전처리·분석·마트 생성은 모두 SQL로 수행되며 Digdag Workflow에서 자동 실행됩니다.
- 실행 결과는 콘솔과 `logs/end_to_end_run.log`에서 확인할 수 있습니다.
- `docker/.env`는 비밀값을 담고 있어 Git에 커밋하지 않습니다(`.gitignore` 처리). 대신 `docker/.env.example`을 복사해서 사용하세요.
