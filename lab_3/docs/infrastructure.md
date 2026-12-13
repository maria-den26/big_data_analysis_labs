# Инфраструктура лабораторной № 3

Стенд использует PostgreSQL 16 и Apache Airflow 2.11.0 с Python 3.12 и `LocalExecutor`, как в первой лабораторной. Имя Compose-проекта по умолчанию — `abd-anchor-lab3`; контейнеры, сеть и тома отделены от других лабораторных.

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

`.env.example` содержит настройки локального учебного стенда. `.env` исключён из Git и контекста сборки Docker. На подготовленном компьютере `.env` уже создан; ключ шифрования Airflow и секрет веб-сервера сгенерированы отдельно от демонстрационных значений шаблона.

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

При первом создании тома `dwh-data` PostgreSQL выполняет `docker/postgres/10_initialize.sql`. Этот файл вызывает [database/install.sql](../database/install.sql), который атомарно создаёт согласованную модель. Справочники и бизнес-данные пока не наполняются.

`setup` выполняет:

1. `airflow db migrate` для служебной базы Airflow.
2. Проверку существования схем и количества физических таблиц хранилища.
3. Создание или обновление Airflow Connection `anchor_dwh` из `.env`.
4. Создание администратора, если учётной записи с указанным именем ещё нет.

Повторный запуск не удаляет бизнес-данные, не создаёт дубль подключения и не меняет пароль существующего администратора. Значение `AIRFLOW_ADMIN_PASSWORD` применяется при создании учётной записи; для существующего пользователя пароль меняется средствами Airflow. Параметры `POSTGRES_*` создают роли и базы только при первоначальной инициализации тома.

Автоматическая инициализация пустой базы не заменяет миграции. Изменение DDL в файлах не перестраивает существующий том. Будущие изменения модели необходимо применять отдельными миграциями; согласованная модель описана в [docs/model.md](model.md).

## Работа со стендом

Проверка реального подключения, готовности Airflow и входа администратора:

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

Служебный ключ тестовой записи — `__lab3_infrastructure_probe__`; он не используется генератором бизнес-данных. Фактические результаты проверки приведены в [отчёте инфраструктуры](results/infrastructure-validation.md).

## Следующие этапы

[Синтетические пакеты](data-generation.md), [загрузчики SCD Type 2 и аудит](etl.md), [ежедневный DAG](airflow-dag.md) реализованы и проверены. Планировщик выполняет `anchor_model_daily_load` в 02:00 МСК. Интерфейс обновления витрин готов; аналитические запросы, сами витрины и дашборды разрабатываются во второй части.
