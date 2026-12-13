-- Запуск через psql: psql -X -v ON_ERROR_STOP=1 -f database/install.sql
-- Все объекты создаются атомарно; повторный запуск не является механизмом миграций.
\set ON_ERROR_STOP on
BEGIN;
-- Сначала создаются справочники и якоря, затем зависящие от них атрибуты и связи.
\ir 01_schemas.sql
\ir 02_knots.sql
\ir 03_anchors.sql
\ir 04_attributes.sql
\ir 05_ties.sql
\ir 06_staging.sql
\ir 07_audit.sql
\ir 08_indexes.sql
COMMIT;
