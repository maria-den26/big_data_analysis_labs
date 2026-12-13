"""Проверка загруженного стенда без изменения таблиц и создания тестовых записей."""

import hashlib
import json
from pathlib import Path

from psycopg import sql

from etl.db import connect, normalize
from etl.metadata import ENTITIES, TABLES
from etl.model import read_model
from etl.source import overlay, read_package


def verify_loaded():
    """Сверяет исторические состояния с источником и выводит отпечаток модели и событий."""
    expected_path = Path(__file__).resolve().parents[2] / "data" / "staging" / "expected.json"
    expected_controls = json.loads(expected_path.read_text(encoding="utf-8"))
    with connect() as conn:
        with conn.transaction():
            conn.execute("SET TRANSACTION ISOLATION LEVEL REPEATABLE READ READ ONLY")
            dates = [row[0] for row in conn.execute("SELECT load_date FROM audit.etl_runs WHERE status = 'success' ORDER BY load_date")]
            if not dates:
                raise ValueError("Нет успешно загруженных дат")
            state = {table: {} for table in TABLES}
            # Сверяем и ранние даты после всей загрузки: текущий снимок не выявил бы потерю истории.
            for day in dates:
                package = read_package(conn, day)
                if package is None:
                    raise ValueError(f"Нет источника успешного пакета {day}")
                state = overlay(state, package)
                if read_model(conn, day) != state:
                    raise ValueError(f"Историческое состояние расходится с источником: {day}")
            counts = {entity.source: conn.execute(sql.SQL("SELECT count(*) FROM anchor.{}").format(
                sql.Identifier(f"anchor_{entity.name}"))).fetchone()[0] for entity in ENTITIES}
            if counts != expected_controls["anchor_counts"]:
                raise ValueError("Итоговые числа якорей не совпадают с эталоном")
            price = normalize(conn.execute("""SELECT p.value, p.valid_from, p.valid_to FROM anchor.attribute_hotel_price p
                JOIN anchor.anchor_hotel h USING(hotel_id) WHERE h.hotel_bk = 'H001' ORDER BY p.valid_from""").fetchall())
            expected_price = [[row["price"], row["valid_from"], row["valid_to"]]
                              for row in expected_controls["hotel_price_history"]["versions"]]
            if price != expected_price:
                raise ValueError("Контрольная история цены H001 не совпадает с эталоном")
            total = normalize(conn.execute("""SELECT p.value, p.valid_from, p.valid_to FROM anchor.attribute_booking_total p
                JOIN anchor.anchor_booking b USING(booking_id) WHERE b.booking_bk = 'B001' ORDER BY p.valid_from""").fetchall())
            if total != [["80000.00", "2026-01-01", None]]:
                raise ValueError("Изменилась зафиксированная сумма договора B001")
            tables = conn.execute("""SELECT table_schema, table_name FROM information_schema.tables
                WHERE table_type = 'BASE TABLE' AND (table_schema = 'anchor'
                    OR (table_schema = 'audit' AND table_name IN ('etl_changes', 'etl_steps')))
                ORDER BY table_schema, table_name""").fetchall()
            content = {}
            for schema, table in tables:
                rows = conn.execute(sql.SQL("SELECT to_jsonb(t) FROM {} t").format(sql.Identifier(schema, table))).fetchall()
                content[f"{schema}.{table}"] = sorted(json.dumps(row[0], sort_keys=True) for row in rows)
            digest = hashlib.sha256(json.dumps(content, sort_keys=True).encode()).hexdigest()
            changes = conn.execute("SELECT count(*) FROM audit.etl_changes").fetchone()[0]
            statuses = dict(conn.execute("SELECT status, count(*) FROM audit.etl_runs GROUP BY status").fetchall())
    return {"checked_dates": [day.isoformat() for day in dates], "anchor_counts": counts,
            "hotel_price_history": price, "frozen_booking_total": total,
            "change_events": changes, "run_statuses": statuses, "model_and_changes_sha256": digest}


if __name__ == "__main__":
    print(json.dumps(verify_loaded(), ensure_ascii=False, sort_keys=True))
