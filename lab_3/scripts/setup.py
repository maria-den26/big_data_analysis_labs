"""Проверка структуры хранилища и первоначальная настройка Airflow."""

import json
import logging
import os
import subprocess

import psycopg
from airflow.models.connection import Connection
from airflow.utils.session import create_session


def validate_warehouse():
    """Проверяет результат автоматической инициализации без изменения бизнес-данных."""
    expected = {"anchor": 48, "staging": 14, "audit": 3, "analytics": None}
    with psycopg.connect(
        host=os.environ["DWH_HOST"],
        port=os.environ["DWH_PORT"],
        dbname=os.environ["DWH_DB"],
        user=os.environ["DWH_USER"],
        password=os.environ["DWH_PASSWORD"],
        connect_timeout=10,
    ) as conn:
        for schema, count in expected.items():
            exists = conn.execute(
                "SELECT EXISTS (SELECT 1 FROM pg_namespace WHERE nspname = %s)",
                (schema,),
            ).fetchone()[0]
            actual = conn.execute(
                """SELECT count(*) FROM information_schema.tables
                   WHERE table_schema = %s AND table_type = 'BASE TABLE'""",
                (schema,),
            ).fetchone()[0]
            if not exists or (count is not None and actual != count):
                raise RuntimeError(
                    f"Некорректная схема {schema}: ожидалось {count} таблиц, получено {actual}"
                )
    logging.info("Структура хранилища проверена")


def initialize_connection():
    """Создаёт или обновляет подключение Airflow к хранилищу из переменных окружения."""
    conn_id = os.environ["DWH_CONN_ID"]
    with create_session() as session:
        connection = session.query(Connection).filter(Connection.conn_id == conn_id).one_or_none()
        if connection is None:
            connection = Connection(conn_id=conn_id)
            session.add(connection)
        # Повтор настройки актуализирует подключение, сохраняя единственный conn_id.
        connection.conn_type = "postgres"
        connection.host = os.environ["DWH_HOST"]
        connection.port = int(os.environ["DWH_PORT"])
        connection.schema = os.environ["DWH_DB"]
        connection.login = os.environ["DWH_USER"]
        connection.password = os.environ["DWH_PASSWORD"]
        connection.extra = json.dumps({"connect_timeout": 10, "options": "-c timezone=UTC"})
    logging.info("Подключение %s настроено", conn_id)


def initialize_admin():
    """Создаёт администратора один раз, сохраняя существующую учётную запись при повторах."""
    cli_env = dict(os.environ, AIRFLOW__LOGGING__LOGGING_LEVEL="ERROR")
    result = subprocess.run(
        ["airflow", "users", "list", "--output", "json"],
        check=True,
        capture_output=True,
        text=True,
        env=cli_env,
    )
    users = json.loads(result.stdout)
    username = os.environ["AIRFLOW_ADMIN_USERNAME"]
    if any(user["username"] == username for user in users):
        # Изменение .env не должно незаметно сбрасывать пароль существующего администратора.
        logging.info("Администратор %s уже существует", username)
        return
    subprocess.run(
        [
            "airflow", "users", "create",
            "--username", username,
            "--password", os.environ["AIRFLOW_ADMIN_PASSWORD"],
            "--firstname", "Лабораторная",
            "--lastname", "Администратор",
            "--role", "Admin",
            "--email", os.environ["AIRFLOW_ADMIN_EMAIL"],
        ],
        check=True,
        env=cli_env,
    )
    logging.info("Администратор %s создан", username)


if __name__ == "__main__":
    logging.basicConfig(level=logging.INFO, format="%(levelname)s: %(message)s")
    validate_warehouse()
    initialize_connection()
    initialize_admin()
    logging.info("Инициализация лабораторной № 3 завершена")
