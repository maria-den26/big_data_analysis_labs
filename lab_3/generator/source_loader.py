"""Атомарная публикация готовых пакетов в staging без загрузки целевой модели."""

import os

import psycopg
from psycopg import sql

from generator.config import KEYS, LOAD_DATES, TABLES


def connect():
    """Открывает подключение к хранилищу по настройкам Compose."""
    return psycopg.connect(host=os.environ["DWH_HOST"], port=os.environ["DWH_PORT"],
                           dbname=os.environ["DWH_DB"], user=os.environ["DWH_USER"],
                           password=os.environ["DWH_PASSWORD"], connect_timeout=10,
                           options="-c timezone=UTC", autocommit=True)


def comparable(value):
    """Нормализует типы PostgreSQL к строковому формату синтетического источника."""
    return value if value is None or isinstance(value, (bool, int)) else str(value)


def verify_existing(conn, package):
    """Сверяет все строки готового пакета, запрещая изменение уже опубликованных данных."""
    for table, columns in TABLES.items():
        query = sql.SQL("SELECT {} FROM staging.{} WHERE load_date = %s ORDER BY {}").format(
            sql.SQL(", ").join(map(sql.Identifier, columns)), sql.Identifier(table),
            sql.SQL(", ").join(map(sql.Identifier, KEYS[table])),
        )
        actual = [tuple(comparable(value) for value in row)
                  for row in conn.execute(query, (package["load_date"],)).fetchall()]
        expected = [tuple(row[column] for column in columns) for row in package["tables"][table]]
        if actual != expected:
            raise ValueError(f"Готовый пакет {package['load_date']} отличается от генератора: {table}")


def publish_package(conn, package):
    """Фиксирует весь пакет и его готовность одной транзакцией; повтор только сверяет данные."""
    with conn.transaction():
        # Та же блокировка используется ETL: пакет нельзя публиковать посреди его чтения.
        conn.execute("SELECT pg_advisory_xact_lock(303001)")
        load_date = package["load_date"]
        existing = conn.execute("SELECT status FROM staging.load_batches WHERE load_date = %s FOR UPDATE",
                                (load_date,)).fetchone()
        if existing:
            if existing[0] != "ready":
                raise ValueError(f"Пакет {load_date} уже существует, но не готов")
            # Готовый пакет не обновляется через UPSERT: допустим только точный повтор.
            verify_existing(conn, package)
            return "unchanged"
        earlier = LOAD_DATES[:LOAD_DATES.index(load_date)]
        for previous in earlier:
            if conn.execute("SELECT status FROM staging.load_batches WHERE load_date = %s", (previous,)).fetchone() != ("ready",):
                raise ValueError(f"Сначала опубликуйте пакет {previous}")
        conn.execute("INSERT INTO staging.load_batches (load_date) VALUES (%s)", (load_date,))
        for table, fields in TABLES.items():
            columns = ("load_date", *fields)
            query = sql.SQL("INSERT INTO staging.{} ({}) VALUES ({})").format(
                sql.Identifier(table), sql.SQL(", ").join(map(sql.Identifier, columns)),
                sql.SQL(", ").join(sql.Placeholder() for _ in columns),
            )
            rows = [(load_date, *(row[field] for field in fields)) for row in package["tables"][table]]
            with conn.cursor() as cursor:
                cursor.executemany(query, rows)
        # Строки пакета и признак ready становятся видны другим подключениям одним коммитом.
        conn.execute("UPDATE staging.load_batches SET status = 'ready', ready_at = clock_timestamp() WHERE load_date = %s",
                     (load_date,))
    return "published"
