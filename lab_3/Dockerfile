# Общий образ инициализации и сервисов Airflow; версии соответствуют первой лабораторной.
FROM apache/airflow:2.11.0-python3.12
COPY --chown=airflow:root requirements.txt /opt/airflow/requirements.txt
RUN pip install --no-cache-dir "apache-airflow==2.11.0" -r /opt/airflow/requirements.txt
# Код включён в образ, а при локальной разработке подключается из проекта только для чтения.
COPY --chown=airflow:root dags/ /opt/airflow/dags/
COPY --chown=airflow:root etl/ /opt/airflow/etl/
COPY --chown=airflow:root generator/ /opt/airflow/generator/
COPY --chown=airflow:root database/ /opt/airflow/database/
COPY --chown=airflow:root analytics/ /opt/airflow/analytics/
COPY --chown=airflow:root scripts/ /opt/airflow/scripts/
COPY --chown=airflow:root tests/ /opt/airflow/tests/
