"""Журнал бизнес-изменений и согласованные счётчики этапов загрузки."""

from collections import Counter

from psycopg.types.json import Jsonb

from etl.db import normalize

COUNTERS = ("processed_count", "inserted_count", "changed_count", "skipped_count", "deleted_count")


class Audit:
    """Записывает аудит через то же подключение и транзакцию, что и целевые данные."""

    def __init__(self, conn, run_id):
        """Создаёт накопители счётчиков для конкретной попытки обработки пакета."""
        self.conn = conn
        self.run_id = run_id
        self.steps = {}

    def count(self, table, outcome):
        """Учитывает один обработанный объект и ровно один исход его обработки."""
        counters = self.steps.setdefault(table, Counter({name: 0 for name in COUNTERS}))
        counters["processed_count"] += 1
        counters[f"{outcome}_count"] += 1

    def change(self, table, key, operation, old_value, new_value):
        """Сохраняет бизнес-событие, не дублируя техническое закрытие и вставку версии."""
        # SQL NULL обозначает отсутствие стороны события; JSON сохраняет реальные значения, включая false.
        self.conn.execute(
            """INSERT INTO audit.etl_changes
               (run_id, table_name, entity_key, operation, old_value, new_value)
               VALUES (%s, %s, %s, %s, %s, %s)""",
            (self.run_id, f"anchor.{table}", Jsonb(normalize(key)), operation,
             None if old_value is None else Jsonb(normalize(old_value)),
             None if new_value is None else Jsonb(normalize(new_value))),
        )

    def flush(self):
        """Записывает счётчики этапов перед общим коммитом пакета."""
        for table, counters in sorted(self.steps.items()):
            self.conn.execute(
                """INSERT INTO audit.etl_steps
                   (run_id, step_name, processed_count, inserted_count, changed_count, skipped_count, deleted_count)
                   VALUES (%s, %s, %s, %s, %s, %s, %s)""",
                (self.run_id, table, *(counters[name] for name in COUNTERS)),
            )
        return {name: sum(counters[name] for counters in self.steps.values()) for name in COUNTERS}
