-- Схемы хранилища и поддержка исключающих ограничений для скалярных ключей.
-- btree_gist добавляет сравнение bigint/text в GiST для проверки исторических интервалов.
CREATE EXTENSION IF NOT EXISTS btree_gist WITH SCHEMA public;
CREATE SCHEMA IF NOT EXISTS staging;
CREATE SCHEMA IF NOT EXISTS anchor;
CREATE SCHEMA IF NOT EXISTS audit;
CREATE SCHEMA IF NOT EXISTS analytics;
