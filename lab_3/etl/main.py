"""Командный интерфейс загрузки якорной модели без зависимости от расписания Airflow."""

import argparse
import json
import logging
from datetime import date

from etl.pipeline import run_all, run_batch


def main():
    """Запускает последовательную загрузку всех готовых пакетов или одной даты."""
    parser = argparse.ArgumentParser(description="Загрузка якорной модели с историей и аудитом")
    selection = parser.add_mutually_exclusive_group(required=True)
    selection.add_argument("--all", action="store_true", help="Обработать все готовые пакеты по порядку")
    selection.add_argument("--date", type=date.fromisoformat, help="Обработать одну логическую дату YYYY-MM-DD")
    parser.add_argument("--run-id", help="Уникальный идентификатор попытки для одной даты")
    args = parser.parse_args()
    if args.run_id and not args.date:
        parser.error("Параметр --run-id применяется только вместе с --date")
    logging.basicConfig(level=logging.INFO, format="%(levelname)s: %(message)s")
    results = run_all() if args.all else [run_batch(args.date, args.run_id)]
    for result in results:
        print(json.dumps(result, ensure_ascii=False, sort_keys=True))


if __name__ == "__main__":
    main()
