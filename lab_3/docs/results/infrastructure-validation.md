# Проверка инфраструктуры

Стенд `abd-anchor-lab3` запущен из каталога `lab_3` в Docker Desktop в режиме Linux-контейнеров.

## Конфигурация и первый запуск

| Проверка | Результат |
|---|---|
| `docker compose config --quiet` | Код возврата 0 |
| Сборка образа | Airflow 2.11.0, Python 3.12, PostgreSQL provider 6.2.0, psycopg 3.2.6, psycopg2-binary 2.9.10 |
| Совместимость зависимостей | `python -m pip check`: No broken requirements found |
| Первоначальное применение DDL | Созданы 48 таблиц anchor, 14 staging и 3 audit; схема analytics присутствует |
| Служебная база Airflow | Миграции выполнены успешно |
| `setup` | Завершился с кодом 0 |
| Два PostgreSQL, webserver, scheduler | Все четыре постоянно работающих сервиса имеют статус healthy |
| Airflow Connection `anchor_dwh` | `PostgresHook` выполнил SQL-запрос к базе `anchor_dwh` от имени пользователя `anchor` |
| Вход администратора | Проверена отправка формы с CSRF-токеном и доступ к списку подключений после входа |
| HTTP с Windows | `http://127.0.0.1:18083/health`: metadatabase и scheduler — healthy |
| TCP с Windows | Подключение к `127.0.0.1:55435` успешно |

## Пересоздание контейнеров и сохранность

В хранилище создан якорь с тестовым бизнес-ключом `__lab3_infrastructure_probe__`. Затем выполнены `docker compose down` и `docker compose up -d --wait --wait-timeout 240`, без удаления томов.

После пересоздания:

- Все постоянно работающие сервисы снова перешли в состояние healthy.
- Контрольный якорь найден ровно в одном экземпляре.
- В Airflow найдено ровно одно подключение `anchor_dwh` и одна учётная запись заданного администратора.
- В журнале setup подтверждено, что администратор уже существует; повторный запуск завершён с кодом 0.
- Подключение к хранилищу и вход в веб-интерфейс повторно проверены успешно.
- Контрольный якорь удалён после успешной проверки.

Итоговый вывод [проверочного скрипта](../../tests/infrastructure/check.py):

```json
{
  "database": "anchor_dwh",
  "user": "anchor",
  "tables": {"anchor": 48, "audit": 3, "staging": 14},
  "probe_checked": true,
  "airflow": {
    "metadatabase": "healthy",
    "scheduler": "healthy",
    "admin_login": true
  }
}
```

## Состояние после проверки

При локальном запуске [Airflow](http://localhost:18083) доступен на порту `18083`, PostgreSQL — на `localhost:55435`. Параметры подключения приведены в [инструкции](../infrastructure.md).

Отдельно проверены [ограничения DDL](ddl-validation.md), [публикация пакетов](generator-validation.md) и [историческая загрузка](etl-validation.md).
