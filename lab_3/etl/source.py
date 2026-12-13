"""Чтение одного готового пакета и его неизменяемая контрольная сумма."""

import hashlib
import json
from copy import deepcopy

from psycopg import sql

from etl.db import normalize
from etl.metadata import ENTITY_TABLES, KEYS, TABLES


def read_package(conn, load_date):
    """Выбирает только указанную дату; отсутствие пакета обозначает день без данных."""
    batch = conn.execute("SELECT status FROM staging.load_batches WHERE load_date = %s", (load_date,)).fetchone()
    if batch is None:
        return None
    if batch[0] != "ready":
        raise ValueError(f"Пакет {load_date} ещё не готов")
    tables = {}
    for table, columns in TABLES.items():
        rows = conn.execute(sql.SQL("SELECT {} FROM staging.{} WHERE load_date = %s ORDER BY {}").format(
            sql.SQL(", ").join(map(sql.Identifier, columns)), sql.Identifier(table),
            sql.SQL(", ").join(map(sql.Identifier, KEYS[table]))), (load_date,)).fetchall()
        tables[table] = [normalize(dict(zip(columns, row))) for row in rows]
    return {"load_date": load_date.isoformat(), "tables": tables}


def fingerprint(package, knots):
    """Включает строки пакета и статические справочники в SHA-256 успешного запуска."""
    # Стабильная сериализация отделяет изменение данных от различий в порядке ключей словаря.
    content = json.dumps({"package": package, "knots": knots}, ensure_ascii=False,
                         sort_keys=True, separators=(",", ":")).encode("utf-8")
    return hashlib.sha256(content).hexdigest()


def overlay(before, package):
    """Восстанавливает ожидаемое состояние из текущей модели и инкремента источника."""
    # Независимая копия сохраняет исходное состояние для проверки неизменяемых свойств.
    state = deepcopy(before)
    for table, rows in package["tables"].items():
        for row in rows:
            identity = tuple(row[column] for column in KEYS[table])
            if row.get("operation") == "delete":
                if table in ENTITY_TABLES:
                    raise ValueError("Удаление якоря через пакет не поддерживается")
                state[table].pop(identity, None)
            else:
                state[table][identity] = deepcopy(row)
    return state
