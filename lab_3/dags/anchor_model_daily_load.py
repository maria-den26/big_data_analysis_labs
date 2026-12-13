"""Ежедневная историческая загрузка туристического хранилища с атомарным ETL."""

import os
from datetime import timedelta

import pendulum
from airflow.decorators import dag, task, task_group
from airflow.models.param import Param
from airflow.operators.python import get_current_context
from airflow.utils.trigger_rule import TriggerRule

from etl import airflow_tasks

CONNECTION_ID = os.environ.get("DWH_CONN_ID", "anchor_dwh")


@dag(
    dag_id="anchor_model_daily_load",
    schedule="0 2 * * *",
    start_date=pendulum.datetime(2026, 1, 1, 2, tz="Europe/Moscow"),
    catchup=False,
    max_active_runs=1,
    max_active_tasks=2,
    dagrun_timeout=timedelta(minutes=30),
    is_paused_upon_creation=False,
    default_args={
        "retries": 2,
        "retry_delay": timedelta(seconds=30),
        "execution_timeout": timedelta(minutes=10),
        "on_retry_callback": airflow_tasks.log_retry,
        "on_failure_callback": airflow_tasks.log_failure,
    },
    on_failure_callback=airflow_tasks.log_failure,
    params={"load_date": Param(None, type=["null", "string"], format="date",
                              description="Необязательная дата пакета YYYY-MM-DD для ручного запуска")},
    tags=["lab3", "anchor", "scd2"],
    doc_md="""Ежедневно в 02:00 МСК обрабатывает предыдущий календарный день.

Для ручного запуска задайте `load_date` в формате `YYYY-MM-DD`.
Вся загрузка даты выполняется одной транзакцией внутри TaskGroup `load_model`.
День без источника завершается успешно; готовый повтор не меняет бизнес-историю.
После ETL обновляются витрины из `analytics/refresh.json` в указанном порядке.
""",
)
def anchor_model_daily_load():
    """Связывает выбор даты, атомарный загрузчик, обновление витрин и итоговый журнал."""

    @task(execution_timeout=timedelta(minutes=2))
    def select_package():
        """Определяет обрабатываемую дату без обращения к текущей дате системы."""
        return airflow_tasks.select_package(get_current_context(), CONNECTION_ID)

    @task.short_circuit(ignore_downstream_trigger_rules=False, retries=0)
    def has_package(batch):
        """Пропускает загрузку и витрины при отсутствии пакета."""
        return batch["has_data"]

    @task_group(group_id="load_model", tooltip="Справочники, якоря, атрибуты и связи: одна транзакция")
    def load_model(batch):
        """Сохраняет общую транзакционную границу вместо независимых коммитов задач."""

        @task
        def apply_batch(batch):
            """Выполняет проверки, SCD Type 2 и аудит одной попыткой обработки."""
            return airflow_tasks.apply_package(batch, get_current_context(), CONNECTION_ID)

        return apply_batch(batch)

    @task
    def refresh_analytics(result):
        """Обновляет настроенные материализованные представления после коммита модели."""
        return airflow_tasks.update_analytics(result, CONNECTION_ID)

    @task(trigger_rule=TriggerRule.NONE_FAILED_MIN_ONE_SUCCESS, retries=0)
    def finish(batch, result, analytics):
        """Завершается после успешной обработки либо пропуска дня без данных, не скрывая ошибок."""
        return airflow_tasks.finish_run(batch, result, analytics)

    batch = select_package()
    available = has_package(batch)
    loaded = load_model(batch)
    # Условная задача пропускает только загрузку; finish сможет завершить день без источника.
    available >> loaded
    refreshed = refresh_analytics(loaded)
    # Зависимости от загрузки и витрин не дают итоговой задаче скрыть их ошибки.
    finish(batch, loaded, refreshed)


anchor_model_daily_load()
