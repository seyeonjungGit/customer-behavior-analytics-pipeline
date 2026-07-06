FROM apache/superset:6.0.0

USER root

RUN apt-get update && \
    apt-get install -y build-essential default-libmysqlclient-dev pkg-config && \
    apt-get clean

RUN /app/.venv/bin/python -m ensurepip && \
    /app/.venv/bin/python -m pip install pymysql mysqlclient

USER superset
