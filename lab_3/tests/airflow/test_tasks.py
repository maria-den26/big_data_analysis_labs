"""Интеграционные проверки обработчиков DAG и атомарного обновления витрин."""

import json
import os
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import patch
from uuid import uuid4

import psycopg
from psycopg import sql

from etl.airflow_tasks import apply_package, select_package, update_analytics
from etl.db import connect
from etl.refresh import refresh_analytics
from generator.scenarios import build_dataset
from generator.source_loader import publish_package


@unittest.skipUnless(os.environ.get("DWH_DB", "").endswith("_dag_test"),
                     "Проверки задач требуют отдельную базу с суффиксом _dag_test")
class TaskTests(unittest.TestCase):
    """Использует отдельный PostgreSQL, сохраняя рабочую модель и аналитическую схему."""

    @classmethod
    def setUpClass(cls):
        """Создаёт DDL в выделенной тестовой базе."""
        cls.packages, _ = build_dataset()
        database = Path(__file__).resolve().parents[2] / "database"
        with connect() as conn:
            with conn.transaction():
                for path in sorted(database.glob("[0-9][0-9]_*.sql")):
                    conn.execute(path.read_text(encoding="utf-8"))
            cls.tables = conn.execute("""SELECT table_schema, table_name FROM information_schema.tables
                WHERE table_schema IN ('anchor', 'staging', 'audit') AND table_type = 'BASE TABLE'
                ORDER BY table_schema, table_name""").fetchall()

    def setUp(self):
        """Очищает только выделенную базу и публикует три пакета."""
        with connect() as conn:
            conn.execute(sql.SQL("TRUNCATE {} RESTART IDENTITY CASCADE").format(
                sql.SQL(", ").join(sql.Identifier(schema, table) for schema, table in self.tables)))
            conn.execute("DROP SCHEMA analytics CASCADE")
            conn.execute("CREATE SCHEMA analytics")
            for package in self.packages:
                publish_package(conn, package)

    def context(self, day="2026-01-01", attempt=1):
        """Создаёт контекст одной попытки задачи Airflow."""
        return {"dag_run": SimpleNamespace(conf={"load_date": day}, run_id=f"manual_test__{uuid4().hex}"),
                "params": {}, "dag": SimpleNamespace(dag_id="anchor_model_daily_load"),
                "ti": SimpleNamespace(task_id="load_model.apply_batch", try_number=attempt)}

    def route_connection(self):
        """Подменяет только выбор Airflow Connection, оставляя реальные SQL и транзакции."""
        return patch("etl.airflow_tasks.connect_airflow", side_effect=lambda _: connect())

    def refresh_config(self, directory, names):
        """Сохраняет временный список тестовых витрин вне рабочего файла конфигурации."""
        path = Path(directory) / "refresh.json"
        path.write_text(json.dumps({"materialized_views": names}), encoding="utf-8")
        return path

    def create_refresh_probes(self):
        """Создаёт две витрины, вторая из которых может получить ошибку деления на ноль."""
        with connect() as conn:
            conn.execute("CREATE TABLE analytics.refresh_probe (value integer NOT NULL)")
            conn.execute("INSERT INTO analytics.refresh_probe VALUES (1)")
            conn.execute("CREATE MATERIALIZED VIEW analytics.mv_probe_a AS SELECT value FROM analytics.refresh_probe")
            conn.execute("CREATE MATERIALIZED VIEW analytics.mv_probe_b AS SELECT 10 / value AS ratio FROM analytics.refresh_probe")

    def test_apply_and_repeat(self):
        """Обработчик использует контекст попытки и безопасно повторяет уже загруженную дату."""
        context = self.context()
        with self.route_connection():
            batch = select_package(context)
            first = apply_package(batch, context)
            context["ti"].try_number = 2
            repeated = apply_package(batch, context)
        self.assertEqual(first["status"], "success")
        self.assertEqual(repeated["status"], "skipped")
        with connect() as conn:
            rows = conn.execute("SELECT airflow_run_id FROM audit.etl_runs ORDER BY run_id").fetchall()
            self.assertTrue(rows[0][0].endswith("::try1"))
            self.assertTrue(rows[1][0].endswith("::try2"))
            self.assertEqual(conn.execute("SELECT count(*) FROM audit.etl_changes").fetchone()[0], 603)

    def test_failure_then_next_attempt(self):
        """Первая попытка failed сохраняется, вторая успешно загружает тот же пакет."""
        context = self.context()
        batch = {"load_date": "2026-01-01", "has_data": True}
        with self.route_connection() as routed:
            with patch("etl.pipeline.validate_model", side_effect=RuntimeError("Ошибка первой попытки")):
                with self.assertRaises(RuntimeError):
                    apply_package(batch, context)
            # Фабрика должна обслужить и основную транзакцию, и отдельную запись failed.
            self.assertEqual(routed.call_count, 2)
            context["ti"].try_number = 2
            self.assertEqual(apply_package(batch, context)["status"], "success")
        with connect() as conn:
            self.assertEqual([row[0] for row in conn.execute("SELECT status FROM audit.etl_runs ORDER BY run_id")], ["failed", "success"])

    def test_missing_and_preparing_source(self):
        """Отсутствие источника отделяется от неготового пакета с записью failed."""
        with self.route_connection():
            self.assertFalse(select_package(self.context("2026-01-02"))["has_data"])
            with connect() as conn:
                conn.execute("UPDATE staging.load_batches SET status = 'preparing', ready_at = NULL WHERE load_date = '2026-01-01'")
            context = self.context()
            batch = select_package(context)
            self.assertTrue(batch["has_data"])
            self.assertEqual(batch["source_status"], "preparing")
            with self.assertRaisesRegex(ValueError, "ещё не готов"):
                apply_package(batch, context)
        with connect() as conn:
            self.assertEqual(conn.execute("SELECT status FROM audit.etl_runs").fetchone()[0], "failed")

    def test_ordered_materialized_views(self):
        """Зависимая витрина видит обновлённый результат предыдущей в списке."""
        with connect() as conn:
            conn.execute("CREATE TABLE analytics.refresh_probe (value integer NOT NULL)")
            conn.execute("INSERT INTO analytics.refresh_probe VALUES (10)")
            conn.execute("CREATE MATERIALIZED VIEW analytics.mv_probe_a AS SELECT sum(value) AS total FROM analytics.refresh_probe")
            conn.execute("CREATE MATERIALIZED VIEW analytics.mv_probe_b AS SELECT total * 2 AS total FROM analytics.mv_probe_a")
            conn.execute("UPDATE analytics.refresh_probe SET value = 15")
        with tempfile.TemporaryDirectory() as directory:
            path = self.refresh_config(directory, ["analytics.mv_probe_a", "analytics.mv_probe_b"])
            self.assertEqual(refresh_analytics(connect, path)["status"], "refreshed")
        with connect() as conn:
            self.assertEqual(conn.execute("SELECT total FROM analytics.mv_probe_b").fetchone()[0], 30)

    def test_refresh_failure_rolls_back_all_views(self):
        """Ошибка второй витрины откатывает уже обновлённую первую."""
        self.create_refresh_probes()
        with connect() as conn:
            conn.execute("UPDATE analytics.refresh_probe SET value = 0")
        with tempfile.TemporaryDirectory() as directory:
            path = self.refresh_config(directory, ["analytics.mv_probe_a", "analytics.mv_probe_b"])
            with self.assertRaises(psycopg.errors.DivisionByZero):
                refresh_analytics(connect, path)
        with connect() as conn:
            self.assertEqual(conn.execute("SELECT value FROM analytics.mv_probe_a").fetchone()[0], 1)
            self.assertEqual(conn.execute("SELECT ratio FROM analytics.mv_probe_b").fetchone()[0], 10)

    def test_missing_or_nonmaterialized_view(self):
        """Неверная конфигурация выявляется до первого обновления."""
        self.create_refresh_probes()
        with connect() as conn:
            conn.execute("UPDATE analytics.refresh_probe SET value = 2")
        with tempfile.TemporaryDirectory() as directory:
            for name in ("analytics.missing", "analytics.refresh_probe"):
                path = self.refresh_config(directory, ["analytics.mv_probe_a", name])
                with self.assertRaisesRegex(ValueError, "материализованное представление"):
                    refresh_analytics(connect, path)
        with connect() as conn:
            self.assertEqual(conn.execute("SELECT value FROM analytics.mv_probe_a").fetchone()[0], 1)

    def test_refresh_retry_preserves_completed_etl(self):
        """Повтор обновления витрин восстанавливает аналитику без повторного ETL."""
        context = self.context()
        with self.route_connection():
            result = apply_package({"load_date": "2026-01-01", "has_data": True}, context)
            self.create_refresh_probes()
            with connect() as conn:
                conn.execute("UPDATE analytics.refresh_probe SET value = 0")
            with patch("etl.refresh.read_refresh_config", return_value=["analytics.mv_probe_a", "analytics.mv_probe_b"]):
                with self.assertRaises(psycopg.errors.DivisionByZero):
                    update_analytics(result)
                with connect() as conn:
                    conn.execute("UPDATE analytics.refresh_probe SET value = 2")
                self.assertEqual(update_analytics(result)["status"], "refreshed")
        with connect() as conn:
            self.assertEqual(conn.execute("SELECT status FROM audit.etl_runs").fetchall(), [("success",)])
            self.assertEqual(conn.execute("SELECT count(*) FROM audit.etl_changes").fetchone()[0], 603)
            self.assertEqual(conn.execute("SELECT ratio FROM analytics.mv_probe_b").fetchone()[0], 5)


if __name__ == "__main__":
    unittest.main()
