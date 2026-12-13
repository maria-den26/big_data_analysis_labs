"""Атомарное обновление явно перечисленных материализованных представлений аналитики."""

import json
import logging
import re
from pathlib import Path

from psycopg import sql

from etl.db import connect

log = logging.getLogger(__name__)


def read_refresh_config(path=None):
    """Читает упорядоченный список витрин, исключая произвольные SQL-команды и дубли."""
    path = path or Path(__file__).resolve().parents[1] / "analytics" / "refresh.json"
    config = json.loads(Path(path).read_text(encoding="utf-8"))
    if not isinstance(config, dict) or set(config) != {"materialized_views"} or not isinstance(config["materialized_views"], list):
        raise ValueError("Конфигурация обновления должна содержать список materialized_views")
    views = config["materialized_views"]
    if any(not isinstance(name, str) or re.fullmatch(r"analytics\.[a-z][a-z0-9_]{0,62}", name) is None for name in views):
        raise ValueError("Ожидались полные имена материализованных представлений схемы analytics")
    if len(set(views)) != len(views):
        raise ValueError("Список обновления содержит повторяющиеся представления")
    return views


def refresh_analytics(connection_factory=None, config_path=None):
    """Обновляет витрины в указанном порядке одной транзакцией после успешного ETL."""
    views = read_refresh_config(config_path)
    if not views:
        log.info("Список материализованных представлений пуст: обновление пока не настроено")
        return {"status": "not_configured", "views": []}
    open_connection = connection_factory or connect
    with open_connection() as conn:
        conn.execute("SET lock_timeout TO '15s'")
        # Блокировка получена до снимка транзакции и не позволяет ETL менять данные между витринами.
        conn.execute("SELECT pg_advisory_lock(303002)")
        with conn.transaction():
            conn.execute("SET TRANSACTION ISOLATION LEVEL REPEATABLE READ")
            for name in views:
                schema, view = name.split(".")
                kind = conn.execute("""SELECT c.relkind FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
                                       WHERE n.nspname = %s AND c.relname = %s""", (schema, view)).fetchone()
                if kind != ("m",):
                    raise ValueError(f"Не найдено материализованное представление {name}")
            # Все объекты проверены заранее; ошибка обновления откатит и предыдущие витрины списка.
            for name in views:
                schema, view = name.split(".")
                conn.execute(sql.SQL("REFRESH MATERIALIZED VIEW {}").format(sql.Identifier(schema, view)))
                log.info("Обновлена витрина %s", name)
    return {"status": "refreshed", "views": views}


if __name__ == "__main__":
    print(json.dumps(refresh_analytics(), ensure_ascii=False))
