"""Интеграционные проверки SCD Type 2, аудита, ошибок и повторных запусков."""

import hashlib
import json
import os
import unittest
from concurrent.futures import ThreadPoolExecutor
from copy import deepcopy
from datetime import date
from pathlib import Path
from unittest.mock import patch

from psycopg import sql

from etl.audit import COUNTERS
from etl.db import connect, normalize
from etl.knot_loader import read_knots
from etl.metadata import ENTITIES
from etl.model import read_model
from etl.pipeline import run_all, run_batch
from generator.scenarios import build_dataset
from generator.source_loader import publish_package


@unittest.skipUnless(os.environ.get("DWH_DB", "").endswith("_etl_test"),
                     "Проверки ETL требуют отдельную базу с суффиксом _etl_test")
class PipelineTests(unittest.TestCase):
    """Выполняет проверки в отдельной базе без очистки рабочего хранилища."""

    @classmethod
    def setUpClass(cls):
        """Создаёт DDL и воспроизводимые исходные снимки для проверок."""
        cls.packages, cls.snapshots = build_dataset()
        database = Path(__file__).resolve().parents[2] / "database"
        with connect() as conn:
            with conn.transaction():
                for path in sorted(database.glob("[0-9][0-9]_*.sql")):
                    conn.execute(path.read_text(encoding="utf-8"))
            cls.tables = conn.execute("""SELECT table_schema, table_name FROM information_schema.tables
                WHERE table_schema IN ('anchor', 'staging', 'audit') AND table_type = 'BASE TABLE'
                ORDER BY table_schema, table_name""").fetchall()

    def setUp(self):
        """Очищает только специально выделенную тестовую базу и публикует исходные даты."""
        with connect() as conn:
            conn.execute(sql.SQL("TRUNCATE {} RESTART IDENTITY CASCADE").format(
                sql.SQL(", ").join(sql.Identifier(schema, table) for schema, table in self.tables)))
            for package in self.packages:
                publish_package(conn, package)

    def target_digest(self):
        """Фиксирует строки целевой модели, журнал изменений и счётчики без попыток запуска."""
        # Новый skipped-запуск допустим; новые бизнес-версии и события при повторе недопустимы.
        rows = {}
        with connect() as conn:
            for schema, table in self.tables:
                if schema != "anchor" and (schema, table) not in (("audit", "etl_changes"), ("audit", "etl_steps")):
                    continue
                values = conn.execute(sql.SQL("SELECT to_jsonb(t) FROM {} t").format(sql.Identifier(schema, table))).fetchall()
                rows[f"{schema}.{table}"] = sorted(json.dumps(row[0], sort_keys=True) for row in values)
        return hashlib.sha256(json.dumps(rows, sort_keys=True).encode()).hexdigest()

    def attribute_history(self, table, entity, bk):
        """Читает историю атрибута по бизнес-ключу, не предполагая фиксированного технического ID."""
        with connect() as conn:
            return normalize(conn.execute(sql.SQL("""SELECT a.value, a.valid_from, a.valid_to FROM anchor.{} a
                JOIN anchor.{} e ON e.{} = a.{} WHERE e.{} = %s ORDER BY a.valid_from""").format(
                sql.Identifier(table), sql.Identifier(f"anchor_{entity}"), sql.Identifier(f"{entity}_id"),
                sql.Identifier(f"{entity}_id"), sql.Identifier(f"{entity}_bk")), (bk,)).fetchall())

    def test_all_dates_and_point_in_time(self):
        """Физические состояния всех 48 таблиц соответствуют источнику на каждую дату."""
        self.assertEqual([result["status"] for result in run_all()], ["success"] * 3)
        with connect() as conn:
            for day, expected in zip(("2026-01-01", "2026-01-15", "2026-02-15"), self.snapshots):
                self.assertEqual(read_model(conn, date.fromisoformat(day)), expected)
            counts = {entity.source: conn.execute(sql.SQL("SELECT count(*) FROM anchor.{}").format(
                sql.Identifier(f"anchor_{entity.name}"))).fetchone()[0] for entity in ENTITIES}
            self.assertEqual(counts, {"customers": 16, "tours": 16, "hotels": 16, "flights": 20, "visas": 18, "bookings": 18})

    def test_hotel_price_intervals(self):
        """Цена H001 образует три включительных непересекающихся интервала."""
        run_all()
        self.assertEqual(self.attribute_history("attribute_hotel_price", "hotel", "H001"), [
            ["5000.00", "2026-01-01", "2026-01-14"],
            ["6500.00", "2026-01-15", "2026-02-14"],
            ["8000.00", "2026-02-15", None]])

    def test_frozen_total_and_unchanged_creation_date(self):
        """Рыночные изменения и новый статус не дублируют сумму и дату договора."""
        run_all()
        self.assertEqual(self.attribute_history("attribute_booking_total", "booking", "B001"),
                         [["80000.00", "2026-01-01", None]])
        self.assertEqual(self.attribute_history("attribute_booking_creation_date", "booking", "B001"),
                         [["2026-01-01", "2026-01-01", None]])

    def test_replay_old_dates_preserves_all_history(self):
        """Повтор всех дат и отдельного старого пакета не меняет историю и события аудита."""
        run_all()
        before = self.target_digest()
        self.assertEqual([result["status"] for result in run_all()], ["skipped"] * 3)
        self.assertEqual(run_batch("2026-01-01")["status"], "skipped")
        self.assertEqual(before, self.target_digest())
        with connect() as conn:
            self.assertEqual(conn.execute("SELECT count(*) FROM audit.etl_runs WHERE status = 'success'").fetchone()[0], 3)

    def test_same_run_key_is_idempotent(self):
        """Повтор одной завершённой попытки не создаёт даже дополнительную запись запуска."""
        first = run_batch("2026-01-01", "test-fixed-run")
        self.assertEqual(first, run_batch("2026-01-01", "test-fixed-run"))
        with connect() as conn:
            self.assertEqual(conn.execute("SELECT count(*) FROM audit.etl_runs").fetchone()[0], 1)

    def test_atomic_failure_and_retry(self):
        """Поздняя ошибка откатывает данные и изменения аудита; новая попытка загружается целиком."""
        run_batch("2026-01-01")
        before = self.target_digest()
        with patch("etl.pipeline.validate_model", side_effect=RuntimeError("Контрольная ошибка перед коммитом")):
            with self.assertRaisesRegex(RuntimeError, "Контрольная ошибка"):
                run_batch("2026-01-15", "test-failed-attempt")
        self.assertEqual(before, self.target_digest())
        with connect() as conn:
            row = conn.execute("SELECT run_id, status, error_message FROM audit.etl_runs WHERE airflow_run_id = 'test-failed-attempt'").fetchone()
            self.assertEqual(row[1], "failed")
            self.assertIn("Контрольная ошибка", row[2])
            self.assertEqual(conn.execute("SELECT count(*) FROM audit.etl_changes WHERE run_id = %s", (row[0],)).fetchone()[0], 0)
            self.assertEqual(conn.execute("SELECT count(*) FROM audit.etl_steps WHERE run_id = %s", (row[0],)).fetchone()[0], 0)
        self.assertEqual(run_batch("2026-01-15")["status"], "success")

    def test_unknown_anchor_rejected(self):
        """Отсутствующий участник staging не создаёт частичной истории."""
        run_batch("2026-01-01")
        before = self.target_digest()
        with connect() as conn:
            conn.execute("UPDATE staging.tour_hotels SET hotel_bk = 'UNKNOWN' WHERE load_date = '2026-01-15' AND tour_bk = 'T003'")
        with self.assertRaisesRegex(ValueError, "Неизвестный участник"):
            run_batch("2026-01-15")
        self.assertEqual(before, self.target_digest())

    def test_unknown_knot_rejected(self):
        """Неизвестный код справочника не заменяется NULL или случайным значением."""
        run_batch("2026-01-01")
        before = self.target_digest()
        with connect() as conn:
            conn.execute("UPDATE staging.visas SET type_code = 'UNKNOWN' WHERE load_date = '2026-01-15' AND visa_bk = 'V010'")
        with self.assertRaisesRegex(ValueError, "Неизвестный код"):
            run_batch("2026-01-15")
        self.assertEqual(before, self.target_digest())

    def test_order_and_recovery(self):
        """Второй пакет нельзя загрузить первым; после ошибки правильный порядок работает."""
        with self.assertRaisesRegex(ValueError, "Сначала загрузите"):
            run_batch("2026-01-15")
        self.assertEqual(run_batch("2026-01-01")["status"], "success")
        self.assertEqual(run_batch("2026-01-15")["status"], "success")

    def test_late_unprocessed_date_rejected(self):
        """Новый пакет за уже пройденный период не вставляется внутрь готовой истории."""
        run_batch("2026-01-01")
        run_batch("2026-01-15")
        before = self.target_digest()
        with connect() as conn:
            conn.execute("INSERT INTO staging.load_batches (load_date, status, ready_at) VALUES ('2026-01-10', 'ready', clock_timestamp())")
        with self.assertRaisesRegex(ValueError, "Запоздавшие исправления"):
            run_batch("2026-01-10")
        self.assertEqual(before, self.target_digest())

    def test_changed_successful_source_rejected(self):
        """Правка старого готового источника выявляется контрольной суммой без изменения модели."""
        run_all()
        before = self.target_digest()
        with connect() as conn:
            conn.execute("UPDATE staging.customers SET full_name = 'Изменённый источник' WHERE load_date = '2026-01-01' AND customer_bk = 'C001'")
        with self.assertRaisesRegex(ValueError, "источника изменилось"):
            run_batch("2026-01-01")
        self.assertEqual(before, self.target_digest())

    def test_day_without_source(self):
        """День без записи реестра не изменяет модель и не нарушает внешний ключ аудита."""
        before = self.target_digest()
        self.assertEqual(run_batch("2026-01-02")["status"], "no_data")
        self.assertEqual(before, self.target_digest())
        with connect() as conn:
            self.assertEqual(conn.execute("SELECT count(*) FROM audit.etl_runs").fetchone()[0], 0)

    def test_empty_ready_batch(self):
        """Явно опубликованный пустой пакет успешно завершается без новых бизнес-версий."""
        run_batch("2026-01-01")
        with connect() as conn:
            conn.execute("INSERT INTO staging.load_batches (load_date, status, ready_at) VALUES ('2026-01-02', 'ready', clock_timestamp())")
        result = run_batch("2026-01-02")
        self.assertEqual(result["status"], "success")
        self.assertEqual(result["statistics"]["source_rows"], 0)
        self.assertEqual(result["statistics"]["inserted_count"], 0)

    def test_preparing_batch_rejected(self):
        """Неготовый пакет получает failed без загрузки бизнес-данных."""
        with connect() as conn:
            conn.execute("UPDATE staging.load_batches SET status = 'preparing', ready_at = NULL WHERE load_date = '2026-01-01'")
        with self.assertRaisesRegex(ValueError, "ещё не готов"):
            run_batch("2026-01-01")
        with connect() as conn:
            self.assertEqual(conn.execute("SELECT status FROM audit.etl_runs").fetchone()[0], "failed")
            self.assertEqual(conn.execute("SELECT count(*) FROM anchor.anchor_customer").fetchone()[0], 0)

    def test_unchanged_attribute_in_nonminimal_increment(self):
        """Лишняя неизменная строка источника не порождает историю атрибута."""
        run_batch("2026-01-01")
        with connect() as conn:
            conn.execute("""INSERT INTO staging.customers SELECT '2026-01-15', customer_bk, full_name, passport
                            FROM staging.customers WHERE load_date = '2026-01-01' AND customer_bk = 'C001'""")
        run_batch("2026-01-15")
        self.assertEqual(len(self.attribute_history("attribute_customer_full_name", "customer", "C001")), 1)

    def test_optional_seat_close_and_restore(self):
        """NULL закрывает только место; последующее назначение создаёт версию после разрыва."""
        run_batch("2026-01-01")
        with connect() as conn:
            conn.execute("UPDATE staging.booking_flights SET seat = NULL WHERE load_date = '2026-01-15' AND booking_bk = 'B005'")
        run_batch("2026-01-15")
        run_batch("2026-02-15")
        with connect() as conn:
            rows = conn.execute("""SELECT a.value, a.valid_from, a.valid_to
                FROM anchor.attribute_booking_flight_seat a JOIN anchor.tie_booking_flight t USING(tie_id)
                JOIN anchor.anchor_booking b USING(booking_id) WHERE b.booking_bk = 'B005' AND t.flight_slot = 'outbound'
                ORDER BY a.valid_from""").fetchall()
            self.assertEqual(normalize(rows), [["15A", "2026-01-01", "2026-01-14"], ["36A", "2026-02-15", None]])

    def test_property_change_preserves_tie(self):
        """Изменение класса и цены не создаёт новую связь с тем же рейсом."""
        run_all()
        with connect() as conn:
            tie = conn.execute("""SELECT t.tie_id FROM anchor.tie_tour_flight t JOIN anchor.anchor_tour a USING(tour_id)
                                  WHERE a.tour_bk = 'T005' AND t.flight_slot = 'outbound'""").fetchall()
            self.assertEqual(len(tie), 1)
            for suffix in ("price", "class"):
                self.assertEqual(conn.execute(sql.SQL("SELECT count(*) FROM anchor.{} WHERE tie_id = %s").format(
                    sql.Identifier(f"attribute_tour_flight_{suffix}")), (tie[0][0],)).fetchone()[0], 3)

    def test_replacement_and_deleted_property_intervals(self):
        """Замена участника и прекращение позиции закрывают все родительские свойства."""
        run_all()
        with connect() as conn:
            rows = conn.execute("""SELECT t.valid_from, t.valid_to, p.valid_from, p.valid_to
                FROM anchor.tie_tour_flight t JOIN anchor.anchor_tour a USING(tour_id)
                JOIN anchor.attribute_tour_flight_price p USING(tie_id)
                WHERE a.tour_bk = 'T007' AND t.flight_slot = 'outbound' ORDER BY t.valid_from""").fetchall()
            self.assertEqual(normalize(rows), [["2026-01-01", "2026-01-14", "2026-01-01", "2026-01-14"],
                                              ["2026-01-15", None, "2026-01-15", None]])
            deleted = conn.execute("""SELECT t.valid_from, t.valid_to, p.valid_to FROM anchor.tie_tour_hotel t
                JOIN anchor.anchor_tour a USING(tour_id) JOIN anchor.attribute_tour_hotel_checkout p USING(tie_id)
                WHERE a.tour_bk = 'T006' AND t.hotel_slot = 'extension'""").fetchall()
            self.assertEqual(normalize(deleted), [["2026-01-15", "2026-02-14", "2026-02-14"]])

    def test_audit_statistics_and_values(self):
        """Счётчики совпадают с журналом; старые значения цены и bool сохраняются корректно."""
        results = run_all()
        with connect() as conn:
            for result in results:
                statistics = result["statistics"]
                totals = conn.execute("""SELECT sum(processed_count), sum(inserted_count), sum(changed_count),
                    sum(skipped_count), sum(deleted_count) FROM audit.etl_steps WHERE run_id = %s""", (result["run_id"],)).fetchone()
                self.assertEqual(tuple(statistics[name] for name in COUNTERS), tuple(totals))
                events = conn.execute("SELECT count(*) FROM audit.etl_changes WHERE run_id = %s", (result["run_id"],)).fetchone()[0]
                self.assertEqual(events, statistics["inserted_count"] + statistics["changed_count"] + statistics["deleted_count"])
            price = conn.execute("""SELECT old_value, new_value FROM audit.etl_changes
                WHERE table_name = 'anchor.attribute_hotel_price' AND operation = 'change'
                  AND entity_key ->> 'hotel_bk' = 'H001' ORDER BY change_id""").fetchall()
            self.assertEqual(price[0], ({"value": "5000.00"}, {"value": "6500.00"}))
            processing = conn.execute("""SELECT new_value FROM audit.etl_changes
                WHERE table_name = 'anchor.attribute_booking_visa_requires_processing' AND operation = 'change'
                  AND entity_key ->> 'booking_bk' = 'B011'""").fetchone()
            self.assertEqual(processing[0], {"value": False})

    def test_owner_change_rejected(self):
        """Повторное назначение визы другому владельцу не принимается."""
        run_batch("2026-01-01")
        before = self.target_digest()
        with connect() as conn:
            conn.execute("INSERT INTO staging.customer_visas VALUES ('2026-01-15', 'V001', 'upsert', 'C002')")
        with self.assertRaises(ValueError):
            run_batch("2026-01-15")
        self.assertEqual(before, self.target_digest())

    def test_creation_date_change_rejected(self):
        """Дата первоначального договора не переписывается под видом обычного инкремента."""
        run_batch("2026-01-01")
        with connect() as conn:
            conn.execute("UPDATE staging.bookings SET creation_date = '2026-01-14' WHERE load_date = '2026-01-15' AND booking_bk = 'B010'")
        with self.assertRaisesRegex(ValueError, "даты заключения договора"):
            run_batch("2026-01-15")

    def test_initial_amount_rejected(self):
        """Неверная сумма нового договора отклоняется до загрузки якорей."""
        with connect() as conn:
            conn.execute("UPDATE staging.bookings SET total = 999999 WHERE load_date = '2026-01-01' AND booking_bk = 'B001'")
        with self.assertRaisesRegex(ValueError, "первоначальная сумма"):
            run_batch("2026-01-01")

    def test_static_knot_change_rejected(self):
        """Изменение подписи уже загруженного статического кода не обновляет справочник."""
        run_batch("2026-01-01")
        before = self.target_digest()
        modified = deepcopy(read_knots())
        modified["country"][0]["name"] = "Изменённая подпись"
        with patch("etl.pipeline.read_knots", return_value=modified):
            with self.assertRaisesRegex(ValueError, "статического справочника"):
                run_batch("2026-01-15")
        self.assertEqual(before, self.target_digest())

    def test_concurrent_same_date(self):
        """Конкурирующие процессы получают один success и один skipped."""
        with ThreadPoolExecutor(max_workers=2) as executor:
            results = list(executor.map(lambda _: run_batch("2026-01-01"), range(2)))
        self.assertEqual(sorted(result["status"] for result in results), ["skipped", "success"])

    def test_interrupted_run_recovery(self):
        """Следующий процесс завершает оставшуюся running-отметку после получения блокировки."""
        with connect() as conn:
            conn.execute("INSERT INTO audit.etl_runs (airflow_run_id, load_date, status) VALUES ('interrupted', '2026-01-01', 'running')")
        self.assertEqual(run_batch("2026-01-01")["status"], "success")
        with connect() as conn:
            row = conn.execute("SELECT status, error_message FROM audit.etl_runs WHERE airflow_run_id = 'interrupted'").fetchone()
            self.assertEqual(row[0], "failed")
            self.assertIn("прерван", row[1])


if __name__ == "__main__":
    unittest.main()
