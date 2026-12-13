"""Даты, идентификаторы попыток и обработчики задач ежедневного DAG."""

import logging
from datetime import date, timedelta
from functools import partial

import pendulum

from etl.db import connect_airflow
from etl.pipeline import run_batch
from etl.refresh import refresh_analytics

log = logging.getLogger(__name__)
TIMEZONE = "Europe/Moscow"


def resolve_load_date(context):
    """Выбирает ручную дату либо предыдущий календарный день окончания интервала в Москве."""
    dag_run = context.get("dag_run")
    conf = getattr(dag_run, "conf", None) or {}
    value = conf.get("load_date")
    if value is None:
        value = context.get("params", {}).get("load_date")
    if value is not None:
        if not isinstance(value, str):
            raise ValueError("load_date должен быть строкой YYYY-MM-DD")
        result = date.fromisoformat(value)
        if result.isoformat() != value:
            raise ValueError("load_date должен иметь формат YYYY-MM-DD")
        return result
    interval_end = context.get("data_interval_end")
    if interval_end is None or interval_end.tzinfo is None or interval_end.utcoffset() is None:
        raise ValueError("Для выбора даты необходим интервал Airflow с часовым поясом")
    # Сначала переводим границу интервала в Москву, затем выбираем завершившийся календарный день.
    return pendulum.instance(interval_end).in_timezone(TIMEZONE).date() - timedelta(days=1)


def select_package(context, conn_id="anchor_dwh"):
    """Определяет дату и наличие пакета; неготовый пакет передаётся загрузчику для аудита ошибки."""
    load_date = resolve_load_date(context)
    with connect_airflow(conn_id) as conn:
        row = conn.execute("SELECT status FROM staging.load_batches WHERE load_date = %s", (load_date,)).fetchone()
    batch = {"load_date": load_date.isoformat(), "has_data": row is not None,
             "source_status": row[0] if row else "missing"}
    log.info("Выбран пакет %s: %s", batch["load_date"], batch["source_status"])
    return batch


def attempt_key(context):
    """Различает попытки одной задачи, сохраняя failed предыдущего повтора в аудите."""
    ti = context["ti"]
    return f"airflow::{context['dag'].dag_id}::{context['dag_run'].run_id}::{ti.task_id}::try{ti.try_number}"


def apply_package(batch, context, conn_id="anchor_dwh"):
    """Запускает атомарный ETL через подключение Airflow и идентификатор текущей попытки."""
    if not batch["has_data"]:
        raise ValueError("Задача загрузки не должна запускаться в день без пакета")
    return run_batch(batch["load_date"], run_key=attempt_key(context),
                     connection_factory=partial(connect_airflow, conn_id))


def update_analytics(result, conn_id="anchor_dwh"):
    """Повторяет обновление витрин и после skipped, если предыдущая задача обновления не завершилась."""
    # skipped означает успешно проверенный повтор пакета, поэтому обновление витрин разрешено.
    if result["status"] not in ("success", "skipped"):
        raise ValueError("Обновление витрин разрешено только после успешной обработки пакета")
    return refresh_analytics(connection_factory=partial(connect_airflow, conn_id))


def finish_run(batch, result=None, analytics=None):
    """Выводит итог DAG, включая успешный день без источника."""
    summary = {"load_date": batch["load_date"], "status": result["status"] if result else "no_data",
               "etl_run_id": result["run_id"] if result else None, "analytics": analytics}
    log.info("Результат ежедневного DAG: %s", summary)
    return summary


def log_retry(context):
    """Оставляет в журнале Airflow причину повторной попытки задачи."""
    ti = context["ti"]
    log.warning("Повтор задачи %s, попытка %s: %s", ti.task_id, ti.try_number, context.get("exception"))


def log_failure(context):
    """Сохраняет сообщение о неуспешной задаче или DAG в штатном журнале Airflow."""
    ti = context.get("ti")
    log.error("Неуспех DAG %s, задача %s: %s", context["dag"].dag_id,
              getattr(ti, "task_id", "не определена"), context.get("exception"))
