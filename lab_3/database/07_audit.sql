-- Попытки выполнения пакета хранятся отдельно: повторные запуски не затирают историю ошибок.
CREATE TABLE IF NOT EXISTS audit.etl_runs (
    run_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    airflow_run_id text NOT NULL UNIQUE CHECK (length(btrim(airflow_run_id)) > 0),
    load_date date NOT NULL REFERENCES staging.load_batches(load_date),
    status text NOT NULL CHECK (status IN ('running', 'success', 'failed', 'skipped')),
    started_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    finished_at timestamptz,
    statistics jsonb NOT NULL DEFAULT '{}'::jsonb CHECK (jsonb_typeof(statistics) = 'object'),
    error_message text,
    -- Незавершённое время допустимо только у работающего запуска.
    CHECK ((status = 'running') = (finished_at IS NULL)),
    CHECK (finished_at IS NULL OR finished_at >= started_at),
    CHECK (status <> 'failed' OR error_message IS NOT NULL)
);

-- Счётчики этапов обновляются в транзакции с соответствующими изменениями данных.
CREATE TABLE IF NOT EXISTS audit.etl_steps (
    run_id bigint NOT NULL REFERENCES audit.etl_runs(run_id),
    step_name text NOT NULL CHECK (length(btrim(step_name)) > 0),
    processed_count bigint NOT NULL DEFAULT 0 CHECK (processed_count >= 0),
    inserted_count bigint NOT NULL DEFAULT 0 CHECK (inserted_count >= 0),
    changed_count bigint NOT NULL DEFAULT 0 CHECK (changed_count >= 0),
    skipped_count bigint NOT NULL DEFAULT 0 CHECK (skipped_count >= 0),
    deleted_count bigint NOT NULL DEFAULT 0 CHECK (deleted_count >= 0),
    completed_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    PRIMARY KEY (run_id, step_name),
    -- Считаются отдельные объекты модели, а не денормализованные строки staging.
    CHECK (processed_count = inserted_count + changed_count + skipped_count + deleted_count)
);

-- Одно событие описывает изменение бизнес-значения, а не каждое техническое UPDATE.
-- Журнал заполняется загрузчиком внутри общей транзакции с изменяемыми данными.
CREATE TABLE IF NOT EXISTS audit.etl_changes (
    change_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    run_id bigint NOT NULL REFERENCES audit.etl_runs(run_id),
    table_name text NOT NULL CHECK (length(btrim(table_name)) > 0),
    entity_key jsonb NOT NULL CHECK (jsonb_typeof(entity_key) = 'object'),
    operation text NOT NULL CHECK (operation IN ('insert', 'change', 'delete')),
    old_value jsonb,
    new_value jsonb,
    changed_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    -- SQL NULL обозначает отсутствующую сторону вставки/удаления, а не значение внутри JSON.
    CHECK (
        (operation = 'insert' AND old_value IS NULL AND new_value IS NOT NULL)
        OR (operation = 'change' AND old_value IS NOT NULL AND new_value IS NOT NULL AND old_value IS DISTINCT FROM new_value)
        OR (operation = 'delete' AND old_value IS NOT NULL AND new_value IS NULL)
    )
);
