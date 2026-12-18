# Инфраструктура лабораторной № 3

Стенд `abd-anchor-lab3` использует PostgreSQL 16 и Apache Airflow 2.11.0 с Python 3.12 и `LocalExecutor`. Docker Compose создаёт для проекта отдельную сеть и тома.

## Сервисы и порядок запуска

| Сервис | Назначение | Хранение состояния |
|---|---|---|
| `dwh` | База `anchor_dwh` со схемами staging, anchor, audit и analytics | Том `dwh-data` |
| `airflow-db` | Служебная база Airflow | Том `airflow-db-data` |
| `setup` | Миграции Airflow, проверка DDL, создание подключения и администратора | Однократное выполнение до старта Airflow |
| `airflow-webserver` | Веб-интерфейс Airflow | Общая служебная база и том журналов |
| `airflow-scheduler` | Планировщик и локальное выполнение задач | Общая служебная база и том журналов |
| `generator` | Ручная генерация и публикация трёх пакетов источника; профиль tools | JSON в data/staging и строки staging |
| `loader` | Ручная загрузка ready-пакетов в историческую модель; профиль tools | Якорная модель и аудит ETL |

```mermaid
flowchart TD
    D[PostgreSQL хранилища: DDL при первом запуске] --> H[Проверки готовности баз]
    A[Служебный PostgreSQL Airflow] --> H
    H --> S[setup: миграции, подключение, администратор]
    S --> W[Airflow webserver]
    S --> P[Airflow scheduler: LocalExecutor]
    P --> D
```

Обе базы проверяются через TCP `pg_isready`. Проверка не считает готовым временный сервер, который PostgreSQL использует во время первоначального выполнения SQL. Веб-интерфейс и планировщик запускаются только после успешного завершения `setup` и имеют собственные проверки готовности.

## Конфигурация и запуск

Команды выполняются из каталога `lab_3` при запущенном Docker Desktop с Linux-контейнерами:

```powershell
if (-not (Test-Path .env)) { Copy-Item .env.example .env }
docker compose config --quiet
docker compose up -d --build --wait --wait-timeout 240
docker compose ps -a
```

Команда копирования создаёт `.env` из `.env.example`, если локального файла ещё нет. `.env` исключён из Git и контекста сборки Docker.

| Параметр | Значение по умолчанию |
|---|---|
| PostgreSQL с хоста | `localhost:55435` |
| База хранилища | `anchor_dwh` |
| Пользователь хранилища | `anchor` |
| Пароль хранилища | `anchor_lab3` |
| Airflow | [http://localhost:18083](http://localhost:18083) |
| Администратор Airflow | `admin` |
| Пароль администратора | `admin_lab3` |
| Подключение Airflow | `anchor_dwh`, тип `postgres` |

Порты публикуются только на `127.0.0.1`. Служебная база Airflow доступна внутри сети Compose и не публикуется на хосте. В контейнерах хранилище доступно по `dwh:5432`; внешний порт `55435` предназначен для DBeaver и других клиентов хоста.

Пароль служебной БД входит в URI SQLAlchemy; шаблон использует буквы, цифры и подчёркивание. Ключ Fernet должен оставаться прежним при использовании существующего тома Airflow: им зашифрован пароль подключения в служебной базе.

Планирование и интерфейс используют часовой пояс `Europe/Moscow`; подключение `anchor_dwh` задаёт UTC для технических временных меток с часовым поясом. Исторические границы и дата пакета имеют тип `date` и не зависят от времени фактического запуска.

## Первоначальная и повторная инициализация

При первом создании тома `dwh-data` PostgreSQL выполняет `docker/postgres/10_initialize.sql`. Скрипт вызывает [database/install.sql](../database/install.sql), который создаёт структуру хранилища в одной транзакции. Справочники и бизнес-данные загружаются отдельно.

`setup` выполняет:

1. `airflow db migrate` для служебной базы Airflow.
2. Проверку существования схем и количества физических таблиц хранилища.
3. Создание или обновление Airflow Connection `anchor_dwh` из `.env`.
4. Создание администратора, если учётной записи с указанным именем ещё нет.

Повторный запуск не удаляет бизнес-данные, не создаёт дубль подключения и не меняет пароль существующего администратора. Значение `AIRFLOW_ADMIN_PASSWORD` применяется при создании учётной записи; для существующего пользователя пароль меняется средствами Airflow. Параметры `POSTGRES_*` создают роли и базы только при первоначальной инициализации тома.

PostgreSQL выполняет скрипты инициализации только при создании базы. Для изменения [структуры хранилища](model.md) в существующем томе нужны миграции.

## Работа со стендом

Команды для проверки подключения к базе, готовности Airflow и входа администратора

```powershell
docker compose exec -T airflow-scheduler python /opt/airflow/tests/infrastructure/check.py
```

Просмотр журналов:

```powershell
docker compose logs --tail 100 setup
docker compose logs --tail 100 airflow-scheduler airflow-webserver
```

Остановка с сохранением томов и последующее включение:

```powershell
docker compose down
docker compose up -d --wait --wait-timeout 240
```

После изменения кода сборка выполняется через `docker compose up -d --build --wait --wait-timeout 240`. Каталоги `dags`, `etl`, `generator`, `database`, `scripts`, `tests` подключены к Airflow только для чтения. Каталог `data` доступен Airflow для чтения, а отдельному сервису генератора — для записи JSON; журналы Airflow сохраняются в именованном томе.

Для принудительного повтора настройки без очистки данных:

```powershell
docker compose run --rm setup
```

## Проверка сохранности

Сценарий создаёт специальный тестовый якорь, пересоздаёт контейнеры без удаления томов, проверяет запись и удаляет её:

```powershell
docker compose exec -T airflow-scheduler python /opt/airflow/tests/infrastructure/check.py --prepare-probe
docker compose down
docker compose up -d --wait --wait-timeout 240
docker compose exec -T airflow-scheduler python /opt/airflow/tests/infrastructure/check.py --check-probe --remove-probe
```

Ключ `__lab3_infrastructure_probe__` зарезервирован для тестовой записи. Генератор бизнес-данных его не использует. Результаты проверки приведены в [отчёте об инфраструктуре](results/infrastructure-validation.md).

## Ежедневная загрузка

В 02:00 МСК Airflow запускает [anchor_model_daily_load](airflow-dag.md). DAG обрабатывает [пакет данных](data-generation.md) за предыдущий день, выполняет [загрузку SCD Type 2](etl.md) и обновляет [аналитические витрины](../analytics/README.md).
