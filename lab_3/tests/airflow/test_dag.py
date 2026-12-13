"""Проверки графа DAG, календарной даты и параметров повторных попыток."""

import json
import tempfile
import unittest
from datetime import datetime, timedelta
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import Mock, patch

import pendulum
from airflow.models import DagBag
from airflow.timetables.base import TimeRestriction
from airflow.utils.trigger_rule import TriggerRule

from etl.airflow_tasks import attempt_key, finish_run, resolve_load_date, update_analytics
from etl.db import connect_airflow
from etl.refresh import read_refresh_config, refresh_analytics


class DagTests(unittest.TestCase):
    """Проверяет определение DAG без выполнения бизнес-загрузки."""

    @classmethod
    def setUpClass(cls):
        """Читает DAG из того же файла, который использует планировщик."""
        folder = Path(__file__).resolve().parents[2] / "dags"
        cls.bag = DagBag(dag_folder=str(folder), include_examples=False)
        cls.dag = cls.bag.dags.get("anchor_model_daily_load")

    def context(self, conf=None, params=None, interval_end=None):
        """Создаёт минимальный контекст выбора логической даты."""
        return {"dag_run": SimpleNamespace(conf=conf or {}, run_id="test_run"), "params": params or {},
                "data_interval_end": interval_end, "dag": SimpleNamespace(dag_id="anchor_model_daily_load"),
                "ti": SimpleNamespace(task_id="load_model.apply_batch", try_number=1)}

    def test_import_and_graph(self):
        """DAG импортируется, а финальная задача не маскирует ошибку загрузки или обновления."""
        self.assertEqual(self.bag.import_errors, {})
        self.assertIsNotNone(self.dag)
        self.dag.validate()
        self.assertEqual(set(self.dag.task_ids), {"select_package", "has_package", "load_model.apply_batch", "refresh_analytics", "finish"})
        self.assertEqual(self.dag.get_task("finish").trigger_rule, TriggerRule.NONE_FAILED_MIN_ONE_SUCCESS)
        self.assertEqual(self.dag.get_task("finish").upstream_task_ids,
                         {"select_package", "load_model.apply_batch", "refresh_analytics"})
        self.assertEqual(self.dag.get_task("has_package").downstream_task_ids, {"load_model.apply_batch"})
        self.assertFalse(self.dag.get_task("has_package").ignore_downstream_trigger_rules)

    def test_schedule_timezone_and_retries(self):
        """Расписание соответствует 02:00 МСК, а бизнес-задачи имеют два повтора."""
        self.assertEqual(self.dag.timezone.name, "Europe/Moscow")
        self.assertFalse(self.dag.catchup)
        self.assertEqual(self.dag.max_active_runs, 1)
        self.assertFalse(self.dag.is_paused_upon_creation)
        for task_id in ("select_package", "load_model.apply_batch", "refresh_analytics"):
            task = self.dag.get_task(task_id)
            self.assertEqual(task.retries, 2)
            self.assertEqual(task.retry_delay, timedelta(seconds=30))
        info = self.dag.timetable.next_dagrun_info(
            last_automated_data_interval=None,
            restriction=TimeRestriction(earliest=pendulum.datetime(2026, 12, 12, 2, tz="Europe/Moscow"),
                                        latest=None, catchup=True),
        )
        self.assertEqual(info.run_after.in_timezone("Europe/Moscow").isoformat(), "2026-12-13T02:00:00+03:00")

    def test_manual_date_precedence(self):
        """Явная дата ручного запуска имеет приоритет над параметром и интервалом."""
        context = self.context(conf={"load_date": "2026-01-01"}, params={"load_date": "2026-02-15"})
        self.assertEqual(resolve_load_date(context).isoformat(), "2026-01-01")
        self.assertEqual(resolve_load_date(self.context(params={"load_date": "2026-01-15"})).isoformat(), "2026-01-15")

    def test_previous_calendar_day_in_moscow(self):
        """UTC-дата не подменяет календарную дату московского интервала."""
        context = self.context(interval_end=pendulum.datetime(2026, 12, 12, 23, tz="UTC"))
        self.assertEqual(resolve_load_date(context).isoformat(), "2026-12-12")

    def test_invalid_manual_dates(self):
        """Неверный формат, невозможные даты и контекст без часового пояса отклоняются."""
        for value in ("20260101", "2026-02-30", "", True, 20260101):
            with self.subTest(value=value), self.assertRaises(ValueError):
                resolve_load_date(self.context(conf={"load_date": value}))
        with self.assertRaises(ValueError):
            resolve_load_date(self.context(interval_end=datetime(2026, 12, 12, 2)))

    def test_distinct_attempt_keys(self):
        """Повторы одной задачи получают разные ключи, но повтор одной попытки стабилен."""
        context = self.context()
        first = attempt_key(context)
        self.assertEqual(first, attempt_key(context))
        context["ti"].try_number = 2
        self.assertNotEqual(first, attempt_key(context))
        self.assertIn("::try2", attempt_key(context))

    def test_no_data_summary(self):
        """Итог пустого дня не требует результата пропущенной задачи."""
        self.assertEqual(finish_run({"load_date": "2026-01-02", "has_data": False})["status"], "no_data")

    def test_empty_refresh_does_not_connect(self):
        """Пустой явный список витрин не требует SQL-подключения."""
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "refresh.json"
            path.write_text('{"materialized_views": []}', encoding="utf-8")
            factory = Mock(side_effect=AssertionError("Неожиданное подключение"))
            self.assertEqual(refresh_analytics(factory, path), {"status": "not_configured", "views": []})
            factory.assert_not_called()

    def test_invalid_refresh_config(self):
        """Команды вместо имён, другая схема и повторы не принимаются."""
        cases = [{"materialized_views": ["public.mv_test"]}, {"materialized_views": ["analytics.mv_a; DROP TABLE x"]},
                 {"materialized_views": ["analytics.mv_a", "analytics.mv_a"]}, {"materialized_views": "analytics.mv_a"}]
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "refresh.json"
            for config in cases:
                with self.subTest(config=config):
                    path.write_text(json.dumps(config), encoding="utf-8")
                    with self.assertRaises(ValueError):
                        read_refresh_config(path)

    def test_failed_etl_does_not_refresh(self):
        """Обновление витрин не разрешается для неуспешного результата ETL."""
        with patch("etl.airflow_tasks.refresh_analytics") as refresh:
            with self.assertRaises(ValueError):
                update_analytics({"status": "failed"})
            refresh.assert_not_called()

    def test_airflow_connection_is_used(self):
        """Параметры подключения берутся из Airflow Connection, включая нестандартный порт."""
        connection = SimpleNamespace(conn_type="postgres", host="test-host", port=5544,
                                     schema="test_database", login="test_user", password="test_password")
        with patch("airflow.hooks.base.BaseHook.get_connection", return_value=connection), patch("etl.db.psycopg.connect") as opened:
            connect_airflow("test_connection")
            self.assertEqual(opened.call_args.kwargs["host"], "test-host")
            self.assertEqual(opened.call_args.kwargs["dbname"], "test_database")
            self.assertEqual(opened.call_args.kwargs["port"], 5544)
            self.assertTrue(opened.call_args.kwargs["autocommit"])


if __name__ == "__main__":
    unittest.main()
