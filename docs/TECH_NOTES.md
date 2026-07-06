# 기술 노트: 개발 환경, Embulk, SQL

이 문서는 파이프라인을 구성하면서 정리한 배경 지식과 설계 결정을 담고 있습니다. 실행 방법은 [README.md](../README.md), 마트 설계 배경은 [ANALYSIS_NOTES.md](ANALYSIS_NOTES.md)를 참고하세요.

## 목차

- [1. 개발 환경 아키텍처](#1-개발-환경-아키텍처)
- [2. Docker Mount의 종류](#2-docker-mount의-종류)
- [3. Embulk란](#3-embulk란)
- [4. Embulk 설정 작성 흐름](#4-embulk-설정-작성-흐름)
- [5. MySQL 8 인증 문제: 근본 원인과 대안](#5-mysql-8-인증-문제-근본-원인과-대안)
- [6. Superset 설치와 트러블슈팅](#6-superset-설치와-트러블슈팅)
- [7. 설계 결정: DROP+CREATE vs UPSERT](#7-설계-결정-dropcreate-vs-upsert)
- [8. 자주 쓰는 명령어](#8-자주-쓰는-명령어)

---

## 1. 개발 환경 아키텍처

Windows 10 + WSL2 기반으로 개발했습니다. 개발 도구(Java, Digdag, Embulk, Python)는 WSL2(Ubuntu)에서, 컨테이너는 Docker Desktop이 관리하는 별도의 경량 리눅스(docker-desktop VM) 위에서 실행됩니다.

```text
Windows 10
│
├── Git
├── Docker Desktop
│        ├── MySQL
│        ├── Redis
│        └── 기타 Container
├── Windows Terminal
├── WSL2 플랫폼
│   ├── Ubuntu (개발용 리눅스)
│   │      ├── Java
│   │      ├── Digdag
│   │      ├── Embulk
│   │      └── Python
│   └── docker-desktop (Docker Engine 전용 리눅스)
│          └── Docker Engine
│              ├── Volume (mysql_data, redis_data, ...)
│              └── Container (MySQL, Redis, ...)
└── VS Code (Remote - WSL)
```

MySQL 컨테이너와 호스트 사이의 데이터 흐름은 다음과 같습니다.

```text
Windows(localhost:3306)
        │  ports: "3306:3306"
        ▼
MySQL Container
  root / root, DB = data_solution_challenge
  /var/lib/mysql
        │  mysql_data Volume
        ▼
Docker Volume (영구 저장)
```

## 2. Docker Mount의 종류

| 종류 | 저장 위치 | 용도 |
|---|---|---|
| bind mount | 사용자 지정 호스트 경로 | 소스코드, 설정 파일 |
| volume mount | Docker 전용 저장소 | DB, Redis 등 영구 데이터 |
| tmpfs mount | 메모리 | 임시 데이터, 캐시 |

이 프로젝트에서는 `mysql-compose.yml`의 `mysql_data`(volume mount, 영구 데이터)와 `superset-compose.yml`의 `superset_config.py` 바인드 마운트(설정 파일)를 각각의 용도에 맞게 사용합니다.

```bash
docker volume ls
docker exec -it data-solution-mysql mysql -uroot -proot
```

## 3. Embulk란

[Embulk](https://www.embulk.org/)는 서로 다른 데이터 시스템 간의 ETL(Extract, Transform, Load)을 수행하는 파이프라인 도구입니다.

- Embulk Core는 Java로 작성되어 있습니다.
- input/parser/filter/output 플러그인은 RubyGem 기반으로 관리됩니다.
- 플러그인을 `embulk gem install`로 설치하려면 Java 위에서 동작하는 Ruby 런타임인 JRuby가 필요합니다.

```text
Java
  │
  ▼
Embulk Core (ETL 엔진)
  │
  ├── input plugin
  ├── parser plugin
  ├── filter plugin
  └── output plugin
          │
          ▼
      RubyGem으로 관리 (JRuby 필요)
```

이 프로젝트는 CSV를 MySQL로 적재하기 위해 `embulk-output-mysql` 플러그인을 사용합니다.

## 4. Embulk 설정 작성 흐름

공식 문서가 권장하는 흐름은 다음과 같습니다.

```text
CSV → seed.yml 작성 → guess → config.yml 생성 → preview → run → MySQL
```

이 프로젝트에서는 `guess`를 사용하지 않고 `config.yml`(= `embulk/*.yml`)을 직접 작성했습니다. CSV 컬럼 구조가 이미 명확하고, 컬럼 길이/타입을 직접 지정하는 편이 더 정확하기 때문입니다. 실무에서도 `guess`는 초기 데이터 구조 파악을 위한 보조 수단으로만 쓰이고, 설정 파일은 대부분 직접 관리합니다.

컬럼 길이는 실제 CSV를 스캔해서 결정했습니다.

```bash
python3 - <<'PY'
import csv

files = {
    "customers": ["data/customers_1.csv", "data/customers_2.csv"],
    "pageviews": ["data/pageviews_1.csv", "data/pageviews_2.csv"],
}

for table, paths in files.items():
    max_len = {}
    row_count = 0
    for path in paths:
        with open(path, newline="", encoding="utf-8-sig") as f:
            reader = csv.DictReader(f)
            for row in reader:
                row_count += 1
                for col, val in row.items():
                    max_len[col] = max(max_len.get(col, 0), len(val or ""))
    print(f"\n[{table}] rows = {row_count}")
    for col, length in max_len.items():
        print(f"{col}: {length}")
PY
```

결과 (이 저장소의 `data/` 기준으로 재확인함):

```text
[customers] rows = 99
user_id: 36
first_name: 10
last_name: 12
job_title: 30

[pageviews] rows = 1000
user_id: 36
url: 82
user_agent: 244
timestamp: 10
```

`sql/01_ddl/*.sql`의 `VARCHAR` 길이는 이 값에 여유를 두어 정했습니다 (예: `user_agent VARCHAR(512)`).

설정을 다 쓴 뒤에는 `run` 전에 `preview`로 파싱 결과를 먼저 확인합니다.

```bash
embulk preview embulk/customers_1.yml
```

## 5. MySQL 8 인증 문제: 근본 원인과 대안

README의 Troubleshooting에 있는 `caching_sha2_password` / `Public Key Retrieval` 에러가 왜 발생했고, 어떤 대안 중에 왜 지금 방식을 골랐는지 정리합니다.

### 원인

`embulk-output-mysql` 플러그인은 기본적으로 MySQL Connector/J 5.1.44를 내장 드라이버로 사용합니다. 반면 이 프로젝트의 MySQL은 8.0이고, 기본 인증 방식이 `caching_sha2_password`로 바뀌어 있습니다. 5.1.x 드라이버는 이 인증 방식을 모릅니다.

호스트에서 흔히 쓰는 `mysql -uroot -proot` CLI는 최신 클라이언트를 쓰기 때문에 접속되지만, Embulk 내부 JDBC 드라이버는 구버전이라 접속에 실패하는 차이가 여기서 생깁니다.

```text
mysql CLI → 최신 클라이언트 → 접속 성공
Embulk    → JDBC 5.1.44     → 접속 실패
```

인증 방식은 컨테이너 안에서 직접 확인할 수 있습니다.

```sql
SELECT user, host, plugin FROM mysql.user;
```

### 검토한 대안

| 방법 | 내용 | 장점 | 단점 |
|---|---|---|---|
| A. 인증 방식 변경 | `ALTER USER 'root'@'%' IDENTIFIED WITH mysql_native_password BY 'root';` | 가장 간단, Embulk 설정 그대로 사용 | MySQL 8 기본 보안 방식을 서버 쪽에서 낮추는 것 |
| B. JDBC 드라이버 교체 (채택) | `driver_path`로 MySQL Connector/J 8.4.0 지정 | MySQL 8 기본 인증 방식을 그대로 유지, 서버 설정 변경 불필요 | Embulk 설정에 `driver_path` 한 줄 추가 필요 |

이 프로젝트는 B를 선택했습니다. 서버의 인증 방식을 낮추기보다 클라이언트(드라이버)를 최신 버전으로 맞추는 쪽이 MySQL 8 기본 보안 설정을 유지할 수 있고, 실무에서도 더 일반적인 해법이기 때문입니다.

### 이어서 발생한 에러: Public Key Retrieval is not allowed

드라이버를 8.4.0으로 교체하면 인증 플러그인 문제는 해결되지만, `caching_sha2_password`는 인증 시 서버의 공개키로 비밀번호를 암호화해서 보내야 합니다. JDBC 기본 설정은 이 공개키 조회를 막아두기 때문에 `Public Key Retrieval is not allowed` 에러가 이어서 발생합니다. `allowPublicKeyRetrieval: true`로 조회를 허용하면 해결됩니다.

로컬 개발 환경에서는 이 옵션으로 충분하지만, 운영 환경에서는 공개키 조회를 열어두는 대신 `useSSL: true` + 인증서 기반 연결로 전환하는 것이 더 안전합니다.

## 6. Superset 설치와 트러블슈팅

### 왜 `image:` 대신 `build:`인가

공식 `apache/superset:6.0.0` 이미지에는 MySQL 드라이버(`pymysql`, `mysqlclient`)가 포함되어 있지 않습니다. `docker exec`로 컨테이너 내부에 직접 설치하는 방법도 가능하지만, 컨테이너를 재생성(`down`/`up`, `--force-recreate`)하면 그 상태가 초기화됩니다. 그래서 `docker/Dockerfile`로 이미지 자체에 드라이버를 포함시켜, 컨테이너를 몇 번을 지우고 다시 만들어도(볼륨을 `down -v`로 지워도) 드라이버는 이미지 레이어에 남아있도록 구성했습니다.

### `pymysql`과 `mysqlclient`, 왜 둘 다 필요한가

두 패키지는 서로 대체재가 아니라 **역할이 다릅니다**.

- `pymysql`: Superset이 SQLAlchemy 연결 문자열(`mysql+pymysql://...`)로 MySQL에 접속할 때 쓰는 드라이버
- `mysqlclient`(`MySQLdb`): Superset 내부의 컬럼 타입 매핑 로직(`superset/db_engine_specs/mysql.py`)이 직접 `import MySQLdb`로 불러다 쓰는 별도 드라이버

`pymysql`만 설치하면 Database 연결과 SQL Lab 조회까지는 되지만, Chart를 그리려고 하면 아래 에러로 실패합니다.

```text
File "/app/superset/db_engine_specs/mysql.py", line 245, in get_datatype
    import MySQLdb
ModuleNotFoundError: No module named 'MySQLdb'
```

그래서 `docker/Dockerfile`은 `mysqlclient`(C 확장 모듈이라 `build-essential`, `default-libmysqlclient-dev`, `pkg-config` 빌드 의존성이 먼저 필요합니다)와 `pymysql`을 둘 다 설치하도록 구성되어 있습니다. 둘 다 갖춰야 Database 연결 → SQL Lab 조회 → Chart 렌더링까지 전체 파이프라인이 정상 동작합니다.

두 드라이버는 Superset이 실제로 사용하는 venv(`/app/.venv/bin/python`)에 설치해야 합니다. `pip install`을 아무 경로에나 하면(예: user local 경로) Superset 프로세스에서는 안 보입니다.

```bash
docker exec -it superset-light which python
docker exec -it superset-light python -c "import sys; print(sys.executable)"
# /app/.venv/bin/python 이어야 정상
```

### Docker Network가 분리되어 있던 문제

MySQL과 Superset을 서로 다른 compose 파일로 띄우면 기본적으로 서로 다른 bridge network에 속해 컨테이너 이름으로 서로를 찾지 못합니다. 증상은 다음과 같습니다.

```text
Could not load database driver: MySQLEngineSpec
ModuleNotFoundError: No module named 'pymysql'
```

(또는 Database 선택 목록에 MySQL 자체가 안 보임)

두 컨테이너의 네트워크를 확인하고

```bash
docker inspect data-solution-mysql --format '{{json .NetworkSettings.Networks}}'
docker inspect superset-light --format '{{json .NetworkSettings.Networks}}'
```

둘 다 같은 external network(`infra_network`)를 쓰도록 맞추면 해결됩니다. 이 프로젝트의 `docker/mysql-compose.yml`, `docker/superset-compose.yml`은 처음부터 `infra_network`를 공유하도록 구성되어 있습니다 (`scripts/00_setup_network.sh`로 네트워크를 먼저 만들어야 합니다).

연결이 되는지는 컨테이너 내부에서 직접 테스트할 수 있습니다.

```bash
docker exec -i superset-light python - <<'PY'
import pymysql
from sqlalchemy import create_engine, text

engine = create_engine("mysql+pymysql://root:root@data-solution-mysql:3306/data_solution_challenge")
with engine.connect() as conn:
    print(conn.execute(text("SELECT 1")).scalar())
PY
```

`1`이 출력되면 정상입니다. 이 문제의 핵심은 Superset UI 자체의 결함이 아니라 **Docker Network 분리 + Python venv 드라이버 설치 경로** 문제였습니다 — `localhost`가 아니라 컨테이너 이름(`data-solution-mysql`)으로 접근해야 하고, 드라이버는 Superset이 실제 쓰는 `/app/.venv`에 설치해야 합니다.

### Dataset 화면에 Schema/Table이 안 보일 때

먼저 SQL Lab에서 연결 자체가 정상인지 확인합니다.

```sql
SHOW TABLES;
```

여기서 테이블 목록이 나오는데 Dataset 생성 화면에서만 안 보인다면 브라우저 캐시/권한 문제일 가능성이 높고, 여기서도 실패한다면 위의 네트워크/드라이버 문제로 되돌아가서 확인해야 합니다.

## 7. 설계 결정: DROP+CREATE vs UPSERT

전처리 단계(`sql/03_transform/`)를 설계할 때 두 가지 방식을 검토했습니다.

- **UPSERT 방식**: `customers`/`pageviews`에 PRIMARY KEY를 두고 `INSERT ... ON DUPLICATE KEY UPDATE`로 증분 반영. 운영 중인 테이블에 계속 새 데이터를 누적시키는 실무 시스템에 적합합니다.
- **DROP + CREATE TABLE AS SELECT 방식 (채택)**: 매 실행마다 `tmp` 테이블을 TRUNCATE하고 Embulk로 전체 재적재한 뒤, `customers`/`pageviews`를 완전히 다시 만듭니다.

이 프로젝트는 후자를 선택했습니다. 원본 CSV가 배치로 통째로 주어지는 과제 성격상 "몇 번을 실행해도 같은 결과"라는 멱등성을 가장 단순하게 보장할 수 있고, PRIMARY KEY 충돌이나 부분 업데이트를 고려할 필요가 없기 때문입니다. 실시간으로 계속 쌓이는 로그를 다루는 시스템이라면 UPSERT 방식이 더 적합합니다.


## 8. 자주 쓰는 명령어

```bash
# MySQL 컨테이너에 인터랙티브 셸로 접속
docker exec -it data-solution-mysql mysql -uroot -proot

# Docker 볼륨 목록 확인
docker volume ls
```

**`digdag run ... --rerun` vs `--session`**

- `--session <날짜/시간>`: "오늘은 새 세션이야"라고 세션 자체를 새로 만드는 방식입니다. 실행 기록도 별도 세션으로 쌓입니다.
- `--rerun`: 세션은 그대로 유지하면서 "이미 성공한 태스크도 무시하고 다시 실행해라"라고 명시적으로 지시합니다.

SQL을 수정한 뒤 같은 날 다시 실행해서 결과를 확인하고 싶을 때는 `--rerun`이 더 간단합니다. 이 옵션이 없으면 Digdag는 이미 성공한 태스크를 `Skipped`로 건너뛰기 때문에, 이 저장소의 모든 실행 예시(README, scripts)는 `--rerun`을 기본으로 사용합니다.
