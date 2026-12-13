"""Проверка целостности синтетического источника до записи пакетов в staging."""

from collections import Counter
from copy import deepcopy
from datetime import date, timedelta
from decimal import Decimal

from generator.config import ENTITY_TABLES, KEYS, KNOTS, LOAD_DATES, TABLES
from generator.entities import key
from generator.relationships import booking_cost, services


def require(condition, message):
    """Отклоняет несогласованные данные независимо от флага оптимизации Python."""
    if not condition:
        raise ValueError(message)


def visa_problems(state):
    """Возвращает бронирования с проблемной визой на вылет по текущему снимку сведений."""
    problems = []
    for (booking,), row in sorted(state["bookings"].items()):
        if row["status_code"] == "Cancelled":
            continue
        visas = services(state, "booking_visas", "booking_bk", booking)
        for flight in services(state, "booking_flights", "booking_bk", booking):
            departure = state["flights"][(flight["flight_bk"],)]["flight_date"]
            if not any(
                (visa := state["visas"][(link["visa_bk"],)])["status_code"] == "Active"
                and visa["issue_date"] <= departure <= visa["expiry_date"]
                for link in visas
            ):
                problems.append(booking)
                break
    return problems


def hotel_monthly_nights(state, hotel):
    """Считает контрольные ночи по бронированиям без отмен и без включения дня выезда."""
    nights = Counter()
    for (booking,), row in state["bookings"].items():
        if row["status_code"] == "Cancelled":
            continue
        tour = state["tour_bookings"][(booking,)]["tour_bk"]
        for stay in services(state, "tour_hotels", "tour_bk", tour):
            if stay["hotel_bk"] != hotel:
                continue
            day = date.fromisoformat(stay["checkin"])
            while day < date.fromisoformat(stay["checkout"]):
                nights[day.strftime("%Y-%m")] += 1
                day += timedelta(days=1)
    return dict(sorted(nights.items()))


def validate_snapshot(state, load_date):
    """Проверяет ссылки, даты, деньги, владельцев виз и персональные перелёты."""
    codes = {name: {code for code, _ in values} for name, values in KNOTS.items()}
    references = {
        "destination_code": "country", "country_code": "country", "type_code": "visa_type",
        "class_code": "flight_class", "airline_code": "airline",
    }
    targets = {"customer_bk": "customers", "tour_bk": "tours", "hotel_bk": "hotels",
               "flight_bk": "flights", "visa_bk": "visas", "booking_bk": "bookings"}
    for table, rows in state.items():
        for identity, row in rows.items():
            require(set(row) == set(TABLES[table]), f"Неверные поля {table}")
            require(identity == key(table, row), f"Неверный ключ {table}: {identity}")
            for column, value in row.items():
                require(value is not None or (table == "booking_flights" and column == "seat"),
                        f"Неизвестное обязательное значение {table}.{column}")
                if isinstance(value, str):
                    require(bool(value.strip()), f"Пустое значение {table}.{column}")
                if column in targets:
                    require((value,) in state[targets[column]], f"Неизвестный участник {table}: {value}")
                if column in references:
                    require(value in codes[references[column]], f"Неизвестный код {table}.{column}")
                if column == "status_code":
                    require(value in codes["visa_status" if table == "visas" else "booking_status"],
                            f"Неизвестный статус {table}")
                if column in ("price", "total", "commission"):
                    amount = Decimal(value)
                    require(amount.is_finite() and amount >= 0 and amount.as_tuple().exponent == -2,
                            f"Некорректная сумма {table}.{column}")
            if table not in ENTITY_TABLES:
                require(row["operation"] == "upsert", "Снимок должен содержать только действующие связи")
    for hotel in state["hotels"].values():
        require(1 <= hotel["stars"] <= 5, "Некорректная звёздность")
    for visa in state["visas"].values():
        require(visa["issue_date"] <= visa["expiry_date"], "Некорректные даты визы")
    for (tour,), row in state["tours"].items():
        require(row["start_date"] < row["end_date"], f"Некорректные даты тура {tour}")
        stays = sorted(services(state, "tour_hotels", "tour_bk", tour), key=lambda stay: stay["checkin"])
        require(bool(stays), f"Нет проживания {tour}")
        boundary = row["start_date"]
        for stay in stays:
            require(stay["checkin"] == boundary and stay["checkin"] < stay["checkout"],
                    f"Разрыв либо пересечение проживания {tour}")
            boundary = stay["checkout"]
        require(boundary == row["end_date"], f"Проживание не покрывает тур {tour}")
        flights = services(state, "tour_flights", "tour_bk", tour)
        require({flight["flight_slot"] for flight in flights} == {"outbound", "return"},
                f"Неполный состав перелётов {tour}")
        for flight in flights:
            departure = state["flights"][(flight["flight_bk"],)]["flight_date"]
            expected = row["start_date"] if flight["flight_slot"] == "outbound" else row["end_date"]
            require(departure == expected, f"Даты перелёта и тура различаются {tour}")
    seats = set()
    charged_visas = set()
    for (booking,), row in state["bookings"].items():
        require(row["creation_date"] <= load_date, "Договор создан позже пакета")
        require(Decimal(row["total"]) >= Decimal(row["commission"]), "Комиссия больше суммы договора")
        require((booking,) in state["customer_bookings"] and (booking,) in state["tour_bookings"],
                f"Нет владельца или тура {booking}")
        customer = state["customer_bookings"][(booking,)]["customer_bk"]
        tour = state["tour_bookings"][(booking,)]["tour_bk"]
        tour_row = state["tours"][(tour,)]
        require(row["creation_date"] <= tour_row["start_date"], f"Договор после начала поездки {booking}")
        flights = services(state, "booking_flights", "booking_bk", booking)
        visas = services(state, "booking_visas", "booking_bk", booking)
        if row["status_code"] == "Cancelled":
            require(not flights and not visas and row["total"] == "0.00", "Неполная отмена")
            continue
        if row["status_code"] == "Completed":
            require(tour_row["end_date"] < load_date, "Завершена будущая поездка")
        expected_flights = {flight["flight_slot"]: flight["flight_bk"]
                            for flight in services(state, "tour_flights", "tour_bk", tour)}
        require({flight["flight_slot"]: flight["flight_bk"] for flight in flights} == expected_flights,
                f"Персональные перелёты не соответствуют туру {booking}")
        for flight in flights:
            if flight["seat"] is not None:
                seat = (flight["flight_bk"], flight["seat"])
                require(seat not in seats, f"Повторное место {seat}")
                seats.add(seat)
        require(bool(visas), f"Нет визы {booking}")
        for link in visas:
            visa = link["visa_bk"]
            require(state["customer_visas"][(visa,)]["customer_bk"] == customer,
                    f"Виза другого клиента {booking}")
            require(state["visas"][(visa,)]["country_code"] == tour_row["destination_code"],
                    f"Страна визы не соответствует туру {booking}")
            if link["requires_processing"]:
                require(visa not in charged_visas, f"Повторное начисление оформления {visa}")
                charged_visas.add(visa)
        if row["creation_date"] == load_date:
            require(row["total"] == booking_cost(state, booking), f"Неверная начальная стоимость {booking}")


def field_version_counts(snapshots):
    """Считает максимальное число разных последовательных состояний по каждому полю."""
    # Покрытие считается по типу поля: неизменные объекты не получают искусственных версий.
    coverage = {}
    for table, columns in TABLES.items():
        for column in columns:
            if column in KEYS[table] or column == "operation":
                continue
            counts = Counter()
            last = {}
            for state in snapshots:
                for identity, row in state[table].items():
                    if identity not in last or last[identity] != row[column]:
                        counts[identity] += 1
                        last[identity] = row[column]
            coverage[f"{table}.{column}"] = max(counts.values())
    return coverage


def validate_dataset(packages, snapshots):
    """Проверяет воспроизведение снимков, покрытие истории и контрольные бизнес-результаты."""
    require(tuple(package["load_date"] for package in packages) == LOAD_DATES, "Неверные даты пакетов")
    replay = {table: {} for table in TABLES}
    previous = {table: {} for table in TABLES}
    for package, snapshot in zip(packages, snapshots):
        require(set(package["tables"]) == set(TABLES), "Неверный набор таблиц пакета")
        for table, rows in package["tables"].items():
            seen = set()
            for row in rows:
                identity = key(table, row)
                require(identity not in seen, f"Повтор ключа в пакете {table}")
                seen.add(identity)
                require(set(row) == set(TABLES[table]), "Неполное состояние строки")
                if row.get("operation") == "delete":
                    require(table not in ENTITY_TABLES and identity in replay[table], "Удаление неизвестной связи")
                    require(all(row[column] is None for column in TABLES[table]
                                if column not in KEYS[table] and column != "operation"), "Лишние поля удаления")
                    del replay[table][identity]
                else:
                    require(replay[table].get(identity) != row, "Неизменная строка попала в инкремент")
                    replay[table][identity] = deepcopy(row)
        require(replay == snapshot, "Пакет не воспроизводит ожидаемый снимок")
        validate_snapshot(snapshot, package["load_date"])
        for table in ("customer_bookings", "customer_visas"):
            for identity, row in previous[table].items():
                require(snapshot[table][identity] == row, "Изменился владелец договора или визы")
        previous = snapshot
    final = snapshots[-1]
    for table in ENTITY_TABLES:
        require(10 <= len(final[table]) <= 20, f"Число сущностей вне задания: {table}")
    coverage = field_version_counts(snapshots)
    # Владельцы и дата договора должны оставаться постоянными, несмотря на требование истории.
    exceptions = {"bookings.creation_date", "customer_bookings.customer_bk", "customer_visas.customer_bk"}
    for field, versions in coverage.items():
        require(versions == 1 if field in exceptions else 2 <= versions <= 3,
                f"Недостаточно исторических состояний {field}: {versions}")
    require([state["bookings"][("B001",)]["total"] for state in snapshots] == ["80000.00"] * 3,
            "Рыночные цены переписали согласованную сумму")
    require([state["hotels"][("H001",)]["price"] for state in snapshots] == ["5000.00", "6500.00", "8000.00"],
            "Неверная контрольная история цены отеля")
    require(visa_problems(final) == ["B003"], "Неверный контроль просроченной визы")
    require(hotel_monthly_nights(final, "H001") == {"2026-01": 8, "2026-02": 6}, "Неверное распределение ночей")
    require({(date.fromisoformat(row["start_date"]).month - 1) // 3 + 1
             for row in final["tours"].values()} == {1, 2, 3, 4}, "Не покрыты четыре квартала")
    for booking in ("B004", "B006", "B010", "B011"):
        require(snapshots[1]["bookings"][(booking,)]["total"] == booking_cost(snapshots[1], booking),
                f"Неверная согласованная поправка договора {booking}")
    return coverage
