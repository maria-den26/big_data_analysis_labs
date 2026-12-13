"""Первоначальная загрузка статических справочников без изменения существующих кодов."""

import json
from pathlib import Path

from psycopg import sql

from etl.metadata import KNOT_NAMES


def read_knots(path=None):
    """Читает и проверяет отдельный источник справочников."""
    path = path or Path(__file__).resolve().parents[1] / "data" / "staging" / "knots.json"
    data = json.loads(Path(path).read_text(encoding="utf-8"))
    if set(data) != set(KNOT_NAMES):
        raise ValueError("Неверный набор статических справочников")
    for name, rows in data.items():
        codes = set()
        for row in rows:
            if set(row) != {"code", "name"} or not all(isinstance(value, str) and value.strip() for value in row.values()):
                raise ValueError(f"Некорректный элемент справочника {name}")
            if row["code"] in codes:
                raise ValueError(f"Повтор кода в справочнике {name}")
            codes.add(row["code"])
    return data


def load_knots(conn, source, audit):
    """Вставляет новые коды; изменение названия существующего кода отклоняется."""
    maps = {}
    for name in KNOT_NAMES:
        table = f"knot_{name}"
        id_column = f"{name}_id"
        for row in source[name]:
            inserted = conn.execute(
                sql.SQL("INSERT INTO anchor.{} (code, name) VALUES (%s, %s) ON CONFLICT (code) DO NOTHING RETURNING {}").format(
                    sql.Identifier(table), sql.Identifier(id_column)), (row["code"], row["name"]),
            ).fetchone()
            if inserted:
                audit.count(table, "inserted")
                audit.change(table, {"code": row["code"]}, "insert", None, row)
            else:
                # Статический справочник дополняется новыми кодами, но не переписывает смысл старых.
                actual = conn.execute(sql.SQL("SELECT name FROM anchor.{} WHERE code = %s").format(sql.Identifier(table)),
                                      (row["code"],)).fetchone()[0]
                if actual != row["name"]:
                    raise ValueError(f"Изменение статического справочника запрещено: {name}/{row['code']}")
                audit.count(table, "skipped")
        maps[name] = dict(conn.execute(sql.SQL("SELECT code, {} FROM anchor.{}").format(
            sql.Identifier(id_column), sql.Identifier(table))).fetchall())
    return maps
