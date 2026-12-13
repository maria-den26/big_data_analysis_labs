"""Два реальных запуска через планировщик Airflow на уже заполненном эталонном стенде."""

import json
import subprocess
import sys
import time
from uuid import uuid4

from airflow.models import DagModel, DagRun, TaskInstance
from airflow.models.xcom import XCom
from airflow.utils.session import create_session

DAG_ID = "anchor_model_daily_load"


def model_receipt():
    """Получает отпечаток модели проверкой только для чтения."""
    result = subprocess.run([sys.executable, "/opt/airflow/tests/etl/verify_loaded.py"],
                            check=True, capture_output=True, text=True)
    return json.loads(result.stdout)


def wait_for_run(run_id, timeout=180):
    """Ожидает реальное выполнение задач планировщиком, не подменяя его локальным dag.test."""
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        with create_session() as session:
            run = session.query(DagRun).filter(DagRun.dag_id == DAG_ID, DagRun.run_id == run_id).one_or_none()
            states = dict(session.query(TaskInstance.task_id, TaskInstance.state).filter(
                TaskInstance.dag_id == DAG_ID, TaskInstance.run_id == run_id).all())
            state = run.state if run else None
        if state == "success":
            summary = XCom.get_one(dag_id=DAG_ID, run_id=run_id, task_id="finish", key="return_value")
            return {"run_id": run_id, "state": state, "tasks": states, "summary": summary}
        if state == "failed":
            raise RuntimeError(f"DAG завершился ошибкой: {run_id}, задачи: {states}")
        time.sleep(2)
    raise TimeoutError(f"Не завершился запуск Airflow {run_id}")


def main():
    """Проверяет повтор старой даты и пустой день, оставляя DAG включённым по расписанию."""
    before = model_receipt()
    deadline = time.monotonic() + 60
    while time.monotonic() < deadline:
        with create_session() as session:
            exists = session.query(DagModel).filter(DagModel.dag_id == DAG_ID).one_or_none() is not None
        if exists:
            break
        time.sleep(2)
    else:
        raise TimeoutError("Планировщик ещё не зарегистрировал DAG")
    subprocess.run(["airflow", "dags", "unpause", DAG_ID], check=True, capture_output=True, text=True)
    runs = []
    for label, day in (("replay", "2026-01-01"), ("no_data", "2026-01-02")):
        run_id = f"validation_{label}__{uuid4().hex}"
        subprocess.run(["airflow", "dags", "trigger", "--run-id", run_id,
                        "--conf", json.dumps({"load_date": day}), DAG_ID],
                       check=True, capture_output=True, text=True)
        result = wait_for_run(run_id)
        expected = "skipped" if label == "replay" else "no_data"
        if result["summary"]["status"] != expected:
            raise AssertionError(f"Неожиданный итог {run_id}: {result['summary']}")
        expected_load = "success" if label == "replay" else "skipped"
        if result["tasks"].get("load_model.apply_batch") != expected_load:
            raise AssertionError(f"Неверное состояние загрузчика {run_id}")
        if result["tasks"].get("finish") != "success":
            raise AssertionError(f"Не завершён итоговый журнал {run_id}")
        runs.append(result)
        print(json.dumps(result, ensure_ascii=False), flush=True)
    after = model_receipt()
    # Метаданные Airflow пополняются, но отпечаток бизнес-истории и событий должен остаться прежним.
    if after["model_and_changes_sha256"] != before["model_and_changes_sha256"]:
        raise AssertionError("Реальные проверочные запуски изменили бизнес-историю или события")
    print(json.dumps({"business_history_preserved": True, "change_events": after["change_events"],
                      "model_and_changes_sha256": after["model_and_changes_sha256"], "runs": len(runs)}, ensure_ascii=False))


if __name__ == "__main__":
    main()
