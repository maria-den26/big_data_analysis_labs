"""Подключение и безопасная нормализация типов PostgreSQL для аудита и сравнения."""

import os
from datetime import date, datetime
from decimal import Decimal

import psycopg


def connect():
    """Открывает подключение с явными транзакциями и техническим часовым поясом UTC."""
    return psycopg.connect(host=os.environ["DWH_HOST"], port=os.environ["DWH_PORT"],
                           dbname=os.environ["DWH_DB"], user=os.environ["DWH_USER"],
                           password=os.environ["DWH_PASSWORD"], connect_timeout=10,
                           options="-c timezone=UTC", autocommit=True)


def connect_airflow(conn_id="anchor_dwh"):
    """Открывает psycopg-подключение по защищённому Airflow Connection, не меняя окружение процесса."""
    from airflow.hooks.base import BaseHook

    connection = BaseHook.get_connection(conn_id)
    if connection.conn_type != "postgres" or not all((connection.host, connection.login, connection.schema)):
        raise ValueError(f"Неполное подключение PostgreSQL в Airflow: {conn_id}")
    # Передаём пароль отдельно от URI: специальные символы не требуют ручного экранирования.
    return psycopg.connect(host=connection.host, port=connection.port or 5432,
                           dbname=connection.schema, user=connection.login, password=connection.password,
                           connect_timeout=10, options="-c timezone=UTC", autocommit=True)


def normalize(value):
    """Приводит даты и Decimal к однозначному представлению без преобразования в float."""
    if isinstance(value, (date, datetime)):
        return value.isoformat()
    if isinstance(value, Decimal):
        return str(value)
    if isinstance(value, dict):
        return {key: normalize(item) for key, item in value.items()}
    if isinstance(value, (list, tuple)):
        return [normalize(item) for item in value]
    return value
