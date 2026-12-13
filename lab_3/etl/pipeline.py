"""Атомарная обработка даты пакета с аудитом, блокировками и безопасными повторами."""

import logging
from datetime import date
from uuid import uuid4

from psycopg.types.json import Jsonb

from etl.anchor_loader import load_anchors
from etl.attribute_loader import load_attributes
from etl.audit import Audit, COUNTERS
from etl.db import connect, normalize
from etl.knot_loader import load_knots, read_knots
from etl.metadata import ENTITIES
from etl.source import fingerprint, read_package
from etl.tie_loader import load_ties
from etl.validation import validate_model, validate_staging

log = logging.getLogger(__name__)


def finish_run(conn, run_id, status, statistics):
    """Завершает попытку в той же транзакции, где фиксируется результат пакета."""
    conn.execute("""UPDATE audit.etl_runs SET status = %s, finished_at = clock_timestamp(), statistics = %s
                    WHERE run_id = %s""", (status, Jsonb(normalize(statistics)), run_id))


def check_order(conn, load_date):
    """Запрещает пропуск готовых ранних пакетов и дописывание старой истории."""
    latest = conn.execute("SELECT max(load_date) FROM audit.etl_runs WHERE status = 'success'").fetchone()[0]
    if latest is not None and latest >= load_date:
        raise ValueError("Запоздавшие исправления уже загруженной истории не поддерживаются")
    earlier = conn.execute("""SELECT b.load_date FROM staging.load_batches b
        WHERE b.status = 'ready' AND b.load_date < %s
          AND NOT EXISTS (SELECT 1 FROM audit.etl_runs r WHERE r.load_date = b.load_date AND r.status = 'success')
        ORDER BY b.load_date LIMIT 1""", (load_date,)).fetchone()
    if earlier:
        raise ValueError(f"Сначала загрузите пакет {earlier[0]}")


def recover_interrupted_runs(conn):
    """После захвата общей блокировки завершает оставшиеся от прерванного процесса отметки running."""
    conn.execute("""UPDATE audit.etl_runs SET status = 'failed', finished_at = clock_timestamp(),
                    error_message = 'Предыдущий процесс прерван до завершения пакета'
                    WHERE status = 'running'""")


def run_batch(load_date, run_key=None, connection_factory=None):
    """Загружает одну дату целиком; неуспех сохраняется после отката в отдельной транзакции."""
    load_date = date.fromisoformat(load_date) if isinstance(load_date, str) else load_date
    if type(load_date) is not date:
        raise TypeError("Дата пакета должна иметь тип date либо формат YYYY-MM-DD")
    run_key = run_key or f"manual__{load_date}__{uuid4().hex}"
    if not run_key.strip():
        raise ValueError("Идентификатор попытки не должен быть пустым")
    open_connection = connection_factory or connect
    with open_connection() as conn:
        conn.execute("SET lock_timeout TO '15s'")
        # Сессионные блокировки удерживаются через фиксацию начала аудита и транзакцию пакета.
        conn.execute("SELECT pg_advisory_lock(303002)")
        conn.execute("SELECT pg_advisory_lock(303001)")
        # После получения общей блокировки старый running уже не может принадлежать живому загрузчику по этому протоколу.
        recover_interrupted_runs(conn)
        existing = conn.execute("""SELECT run_id, load_date, status, statistics FROM audit.etl_runs
                                   WHERE airflow_run_id = %s""", (run_key,)).fetchone()
        if existing:
            # Повтор той же попытки возвращает её результат, не создавая ещё одну запись аудита.
            if existing[1] != load_date or existing[2] not in ("success", "skipped"):
                raise ValueError("Идентификатор попытки уже использован; для повтора ошибки задайте новый")
            package = read_package(conn, load_date)
            if package is None or fingerprint(package, read_knots()) != existing[3].get("source_sha256"):
                raise ValueError("Содержимое ранее обработанного источника изменилось")
            return {"run_id": existing[0], "load_date": load_date.isoformat(), "status": existing[2],
                    "statistics": existing[3]}
        present = conn.execute("SELECT 1 FROM staging.load_batches WHERE load_date = %s", (load_date,)).fetchone()
        if present is None:
            return {"run_id": None, "load_date": load_date.isoformat(), "status": "no_data", "statistics": {}}
        # Начало фиксируется отдельно: при откате бизнес-данных попытка останется в журнале.
        run_id = conn.execute("""INSERT INTO audit.etl_runs (airflow_run_id, load_date, status)
                                 VALUES (%s, %s, 'running') RETURNING run_id""", (run_key, load_date)).fetchone()[0]
        try:
            with conn.transaction():
                # Все проверки и загрузчики работают с одним снимком; свойства закрываются вместе со связями.
                conn.execute("SET TRANSACTION ISOLATION LEVEL REPEATABLE READ")
                conn.execute("SET CONSTRAINTS ALL DEFERRED")
                package = read_package(conn, load_date)
                knots = read_knots()
                checksum = fingerprint(package, knots)
                source_rows = sum(len(rows) for rows in package["tables"].values())
                previous = conn.execute("""SELECT statistics FROM audit.etl_runs
                                           WHERE load_date = %s AND status = 'success'""", (load_date,)).fetchone()
                if previous:
                    # Старую дату можно повторить, но нельзя незаметно подменить её исходные данные.
                    if previous[0].get("source_sha256") != checksum:
                        raise ValueError("Содержимое ранее обработанного источника изменилось")
                    statistics = {name: 0 for name in COUNTERS}
                    statistics.update(source_sha256=checksum, source_rows=source_rows, reason="already_loaded")
                    status = "skipped"
                    finish_run(conn, run_id, status, statistics)
                else:
                    check_order(conn, load_date)
                    # Сначала проверяем ожидаемый результат инкремента, затем изменяем физические таблицы.
                    expected = validate_staging(conn, package, knots, load_date)
                    audit = Audit(conn, run_id)
                    knot_ids = load_knots(conn, knots, audit)
                    anchor_ids = load_anchors(conn, package, audit)
                    load_attributes(conn, package, anchor_ids, knot_ids, audit, load_date)
                    load_ties(conn, package, anchor_ids, knot_ids, audit, load_date)
                    validate_model(conn, expected, knots, load_date)
                    # Успешный статус и счётчики попадут в базу только с общим коммитом даты.
                    statistics = audit.flush()
                    statistics.update(source_sha256=checksum, source_rows=source_rows,
                                      anchor_counts={entity.source: len(anchor_ids[entity.name]) for entity in ENTITIES})
                    status = "success"
                    finish_run(conn, run_id, status, statistics)
        except Exception as error:
            # Целевые версии, изменения и счётчики уже отменены; ошибка получает отдельный коммит.
            try:
                with open_connection() as failure_conn:
                    failure_conn.execute("""UPDATE audit.etl_runs SET status = 'failed', finished_at = clock_timestamp(),
                                            error_message = %s WHERE run_id = %s""",
                                         (f"{type(error).__name__}: {error}"[:4000], run_id))
            except Exception:
                log.exception("Не удалось записать ошибку запуска %s; running будет восстановлен следующим запуском", run_id)
            raise
        log.info("Пакет %s: %s", load_date, status)
        return {"run_id": run_id, "load_date": load_date.isoformat(), "status": status,
                "statistics": normalize(statistics)}


def run_all(connection_factory=None):
    """Обрабатывает все опубликованные даты по порядку, включая безопасные проверки повторов."""
    open_connection = connection_factory or connect
    with open_connection() as conn:
        dates = [row[0] for row in conn.execute("SELECT load_date FROM staging.load_batches WHERE status = 'ready' ORDER BY load_date")]
    return [run_batch(load_date, connection_factory=open_connection) for load_date in dates]
