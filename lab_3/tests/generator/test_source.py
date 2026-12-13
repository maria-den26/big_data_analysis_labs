"""Интеграционные проверки публикации источника в отдельной тестовой базе PostgreSQL."""

import os
import unittest
from concurrent.futures import ThreadPoolExecutor
from copy import deepcopy
from pathlib import Path

import psycopg
from psycopg import sql

from generator.config import TABLES
from generator.scenarios import build_dataset
from generator.source_loader import connect, publish_package


# Защита не позволяет тестовой очистке staging затронуть обычное рабочее подключение.
@unittest.skipUnless(os.environ.get("DWH_DB", "").endswith("_generator_test"),
                     "Интеграционные проверки требуют отдельную базу с суффиксом _generator_test")
class SourceTests(unittest.TestCase):
    """Проверяет реальные транзакции и повторы, не очищая рабочий staging."""

    @classmethod
    def setUpClass(cls):
        """Создаёт физическую модель в заранее выделенной пустой тестовой базе."""
        cls.packages, _ = build_dataset()
        database = Path(__file__).resolve().parents[2] / "database"
        with connect() as conn:
            with conn.transaction():
                for path in sorted(database.glob("[0-9][0-9]_*.sql")):
                    conn.execute(path.read_text(encoding="utf-8"))

    def setUp(self):
        """Очищает только отдельную тестовую схему и зависимый тестовый аудит."""
        with connect() as conn:
            conn.execute("TRUNCATE staging.load_batches CASCADE")

    def counts(self, conn):
        """Возвращает числа строк всех таблиц staging и реестра пакетов."""
        return {table: conn.execute(sql.SQL("SELECT count(*) FROM staging.{}").format(sql.Identifier(table))).fetchone()[0]
                for table in (*TABLES, "load_batches")}

    def test_publication_and_identical_repeat(self):
        """Повтор всех пакетов сохраняет строки и первоначальные отметки готовности."""
        with connect() as conn:
            for package in self.packages:
                self.assertEqual(publish_package(conn, package), "published")
            before = self.counts(conn)
            ready = conn.execute("SELECT load_date, ready_at FROM staging.load_batches ORDER BY load_date").fetchall()
            for package in self.packages:
                self.assertEqual(publish_package(conn, package), "unchanged")
            self.assertEqual(before, self.counts(conn))
            self.assertEqual(ready, conn.execute("SELECT load_date, ready_at FROM staging.load_batches ORDER BY load_date").fetchall())
            self.assertEqual(before["load_batches"], 3)
            self.assertEqual(conn.execute("SELECT count(*) FROM anchor.anchor_customer").fetchone()[0], 0)
            self.assertEqual(conn.execute("SELECT count(*) FROM anchor.knot_country").fetchone()[0], 0)

    def test_changed_ready_package_rejected(self):
        """Готовый пакет не перезаписывается другим содержимым."""
        with connect() as conn:
            publish_package(conn, self.packages[0])
            modified = deepcopy(self.packages[0])
            modified["tables"]["customers"][0]["full_name"] = "Изменённое содержимое"
            before = self.counts(conn)
            with self.assertRaisesRegex(ValueError, "отличается от генератора"):
                publish_package(conn, modified)
            self.assertEqual(before, self.counts(conn))
            self.assertEqual(publish_package(conn, self.packages[0]), "unchanged")

    def test_partial_failure_rolls_back_whole_package(self):
        """Ошибка в отелях откатывает уже вставленных клиентов, туры и реестр пакета."""
        modified = deepcopy(self.packages[0])
        modified["tables"]["hotels"][0]["price"] = "-1.00"
        with connect() as conn:
            with self.assertRaises(psycopg.errors.CheckViolation):
                publish_package(conn, modified)
            self.assertTrue(all(count == 0 for count in self.counts(conn).values()))
            self.assertEqual(publish_package(conn, self.packages[0]), "published")

    def test_out_of_order_package_rejected(self):
        """Пакет изменений не публикуется без предыдущего состояния источника."""
        with connect() as conn:
            with self.assertRaisesRegex(ValueError, "Сначала опубликуйте"):
                publish_package(conn, self.packages[2])
            self.assertTrue(all(count == 0 for count in self.counts(conn).values()))

    def test_preparing_package_rejected(self):
        """Чужой незавершённый пакет не дополняется и не помечается готовым автоматически."""
        with connect() as conn:
            conn.execute("INSERT INTO staging.load_batches (load_date) VALUES ('2026-01-01')")
            with self.assertRaisesRegex(ValueError, "не готов"):
                publish_package(conn, self.packages[0])
            self.assertEqual(conn.execute("SELECT status FROM staging.load_batches").fetchone()[0], "preparing")

    def test_concurrent_repeat_serialized(self):
        """Два одновременных запуска публикуют один пакет и не создают дубли."""
        def publish():
            """Использует отдельное подключение для конкурирующей транзакции."""
            with connect() as conn:
                return publish_package(conn, self.packages[0])

        with ThreadPoolExecutor(max_workers=2) as executor:
            results = list(executor.map(lambda _: publish(), range(2)))
        self.assertEqual(sorted(results), ["published", "unchanged"])
        with connect() as conn:
            self.assertEqual(self.counts(conn)["load_batches"], 1)


if __name__ == "__main__":
    unittest.main()
