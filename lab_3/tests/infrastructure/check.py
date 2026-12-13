"""Проверка подключения Airflow, схем хранилища и сохранности данных после перезапуска."""

import argparse
import json
import os
import re

import requests
from sqlalchemy import text

from airflow.models.connection import Connection
from airflow.providers.postgres.hooks.postgres import PostgresHook
from airflow.utils.session import create_session


def check_airflow():
    """Проверяет готовность Airflow, единственность настроек и вход администратора."""
    base_url = "http://airflow-webserver:8080"
    health_response = requests.get(f"{base_url}/health", timeout=10)
    health_response.raise_for_status()
    health = health_response.json()
    for component in ("metadatabase", "scheduler"):
        if health[component]["status"] != "healthy":
            raise RuntimeError(f"Компонент Airflow {component} не готов")
    with create_session() as session:
        connections = session.query(Connection).filter(
            Connection.conn_id == os.environ["DWH_CONN_ID"]
        ).count()
        admins = session.execute(
            text("SELECT count(*) FROM ab_user WHERE username = :username"),
            {"username": os.environ["AIRFLOW_ADMIN_USERNAME"]},
        ).scalar_one()
        if connections != 1 or admins != 1:
            raise RuntimeError("Ожидалось одно подключение и одна учётная запись администратора")
    with requests.Session() as client:
        login_page = client.get(f"{base_url}/login/", timeout=10)
        login_page.raise_for_status()
        token = re.search(r'name="csrf_token"[^>]*value="([^"]+)"', login_page.text)
        if token is None:
            raise RuntimeError("Не найден токен формы входа Airflow")
        response = client.post(
            f"{base_url}/login/",
            data={
                "username": os.environ["AIRFLOW_ADMIN_USERNAME"],
                "password": os.environ["AIRFLOW_ADMIN_PASSWORD"],
                "csrf_token": token.group(1),
            },
            timeout=15,
        )
        response.raise_for_status()
        response = client.get(f"{base_url}/connection/list/", timeout=15)
        response.raise_for_status()
        if "/login" in response.url:
            raise RuntimeError("Вход администратора Airflow не выполнен")
    return {"metadatabase": "healthy", "scheduler": "healthy", "admin_login": True}


def check_infrastructure(prepare_probe=False, check_probe=False, remove_probe=False):
    """Проверяет реальные сервисы и при необходимости управляет контрольной записью."""
    hook = PostgresHook(postgres_conn_id=os.environ["DWH_CONN_ID"])
    with hook.get_conn() as conn:
        with conn.cursor() as cursor:
            cursor.execute("SELECT current_database(), current_user")
            database, user = cursor.fetchone()
            if database != os.environ["DWH_DB"] or user != os.environ["DWH_USER"]:
                raise RuntimeError("Подключение Airflow указывает на другое хранилище")
            cursor.execute(
                """SELECT table_schema, count(*) FROM information_schema.tables
                   WHERE table_schema IN ('anchor', 'staging', 'audit')
                     AND table_type = 'BASE TABLE'
                   GROUP BY table_schema"""
            )
            counts = dict(cursor.fetchall())
            if counts != {"anchor": 48, "staging": 14, "audit": 3}:
                raise RuntimeError(f"Неожиданный состав таблиц: {counts}")
            cursor.execute("SELECT EXISTS (SELECT 1 FROM pg_namespace WHERE nspname = 'analytics')")
            if not cursor.fetchone()[0]:
                raise RuntimeError("Отсутствует схема analytics")
            cursor.execute("SELECT extversion FROM pg_extension WHERE extname = 'btree_gist'")
            if cursor.fetchone() is None:
                raise RuntimeError("Отсутствует расширение btree_gist")
            if prepare_probe:
                cursor.execute(
                    """INSERT INTO anchor.anchor_customer (customer_bk)
                       VALUES ('__lab3_infrastructure_probe__') ON CONFLICT DO NOTHING"""
                )
            if check_probe:
                cursor.execute(
                    "SELECT count(*) FROM anchor.anchor_customer WHERE customer_bk = %s",
                    ("__lab3_infrastructure_probe__",),
                )
                if cursor.fetchone()[0] != 1:
                    raise RuntimeError("Контрольная запись не сохранилась либо продублирована")
            if remove_probe:
                cursor.execute(
                    "DELETE FROM anchor.anchor_customer WHERE customer_bk = %s",
                    ("__lab3_infrastructure_probe__",),
                )
    airflow = check_airflow()
    print(json.dumps({"database": database, "user": user, "tables": counts, "probe_checked": check_probe, "airflow": airflow}, ensure_ascii=False))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="Проверка инфраструктуры лабораторной № 3")
    parser.add_argument("--prepare-probe", action="store_true", help="Создать контрольную запись")
    parser.add_argument("--check-probe", action="store_true", help="Проверить сохранность записи")
    parser.add_argument("--remove-probe", action="store_true", help="Удалить контрольную запись после проверки")
    args = parser.parse_args()
    check_infrastructure(args.prepare_probe, args.check_probe, args.remove_probe)
