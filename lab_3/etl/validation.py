"""Проверки источника и фактически загруженной модели без привязки к контрольным сущностям."""

from datetime import date
from decimal import Decimal

from psycopg import sql

from etl.anchor_loader import anchor_maps
from etl.metadata import ENTITIES, KEYS, TABLES, TIES, VERSIONED_TABLES
from etl.model import read_model
from etl.source import overlay


def require(condition, message):
    """Отклоняет противоречивое состояние до фиксации целевых изменений."""
    if not condition:
        raise ValueError(message)


def owned(state, table, owner_column, owner):
    """Возвращает действующие позиции услуг заданного владельца."""
    return [row for row in state[table].values() if row[owner_column] == owner]


def quoted_total(state, booking):
    """Считает первоначальную сумму договора по актуальным предложениям и комиссии."""
    tour = state["tour_bookings"][(booking,)]["tour_bk"]
    total = Decimal(state["bookings"][(booking,)]["commission"])
    total += sum((Decimal(row["price"]) for row in owned(state, "tour_flights", "tour_bk", tour)), Decimal(0))
    for row in owned(state, "tour_hotels", "tour_bk", tour):
        nights = (date.fromisoformat(row["checkout"]) - date.fromisoformat(row["checkin"])).days
        total += Decimal(state["hotels"][(row["hotel_bk"],)]["price"]) * nights
    for row in owned(state, "booking_visas", "booking_bk", booking):
        if row["requires_processing"]:
            total += Decimal(state["visas"][(row["visa_bk"],)]["price"])
    return total


def validate_state(state, knots, load_date):
    """Проверяет полноту сущностей, справочники, участников, даты, визы и места."""
    day = load_date.isoformat()
    codes = {name: {row["code"] for row in rows} for name, rows in knots.items()}
    for table, rows in state.items():
        for identity, row in rows.items():
            require(set(row) == set(TABLES[table]), f"Неполные атрибуты сущности или отношения {table}/{identity}")
            require(identity == tuple(row[column] for column in KEYS[table]), f"Некорректный ключ {table}")
            for field, value in row.items():
                require(value is not None or (table == "booking_flights" and field == "seat"),
                        f"Неизвестное обязательное значение {table}.{field}")
                if isinstance(value, str):
                    require(bool(value.strip()), f"Пустое значение {table}.{field}")
                if field in ("price", "total", "commission"):
                    amount = Decimal(value)
                    require(amount.is_finite() and amount >= 0, f"Некорректная сумма {table}.{field}")
    for entity in ENTITIES:
        for row in state[entity.source].values():
            for attribute in entity.attributes:
                if attribute.knot:
                    require(row[attribute.field] in codes[attribute.knot], f"Неизвестный код {entity.source}.{attribute.field}")
    for tie in TIES:
        for row in state[tie.source].values():
            for role in (tie.owner, tie.target):
                entity = next(entity for entity in ENTITIES if entity.name == role)
                require((row[f"{role}_bk"],) in state[entity.source], f"Неизвестный участник {tie.name}: {row[f'{role}_bk']}")
            for attribute in tie.properties:
                if attribute.knot:
                    require(row[attribute.field] in codes[attribute.knot], f"Неизвестный код свойства {tie.name}")
    for row in state["hotels"].values():
        require(1 <= row["stars"] <= 5, "Некорректная звёздность отеля")
    for (visa,), row in state["visas"].items():
        require((visa,) in state["customer_visas"], f"Не указан владелец визы {visa}")
        require(date.fromisoformat(row["issue_date"]) <= date.fromisoformat(row["expiry_date"]), "Некорректные даты визы")
    for (tour,), row in state["tours"].items():
        require(date.fromisoformat(row["start_date"]) < date.fromisoformat(row["end_date"]), f"Некорректные даты тура {tour}")
        # Граница следующего проживания должна совпасть с выездом из предыдущего отеля.
        stays = sorted(owned(state, "tour_hotels", "tour_bk", tour), key=lambda stay: stay["checkin"])
        require(bool(stays), f"Не указано проживание {tour}")
        boundary = row["start_date"]
        for stay in stays:
            require(stay["checkin"] == boundary and stay["checkout"] > stay["checkin"], f"Разрыв или пересечение проживания {tour}")
            date.fromisoformat(stay["checkout"])
            boundary = stay["checkout"]
        require(boundary == row["end_date"], f"Проживание не покрывает поездку {tour}")
        flights = owned(state, "tour_flights", "tour_bk", tour)
        require(bool(flights), f"Не указаны перелёты {tour}")
        for flight in flights:
            departure = state["flights"][(flight["flight_bk"],)]["flight_date"]
            date.fromisoformat(departure)
            require(row["start_date"] <= departure <= row["end_date"], f"Вылет вне дат тура {tour}")
            if flight["flight_slot"] in ("outbound", "return"):
                expected = row["start_date"] if flight["flight_slot"] == "outbound" else row["end_date"]
                require(departure == expected, f"Даты рейса и тура не согласованы {tour}")
    seats = set()
    charged_visas = set()
    for (booking,), row in state["bookings"].items():
        require((booking,) in state["customer_bookings"] and (booking,) in state["tour_bookings"], f"Нет владельца или тура {booking}")
        require(date.fromisoformat(row["creation_date"]) <= load_date, f"Будущая дата договора {booking}")
        require(Decimal(row["total"]) >= Decimal(row["commission"]), f"Комиссия превышает сумму {booking}")
        customer = state["customer_bookings"][(booking,)]["customer_bk"]
        tour = state["tour_bookings"][(booking,)]["tour_bk"]
        tour_row = state["tours"][(tour,)]
        require(row["creation_date"] <= tour_row["start_date"], f"Договор создан после начала поездки {booking}")
        visas = owned(state, "booking_visas", "booking_bk", booking)
        # Просрочка визы допустима как факт для отчёта; здесь проверяем принадлежность и страну.
        for link in visas:
            visa = link["visa_bk"]
            require(state["customer_visas"][(visa,)]["customer_bk"] == customer, f"Виза другого клиента {booking}")
            require(state["visas"][(visa,)]["country_code"] == tour_row["destination_code"], f"Страна визы не соответствует туру {booking}")
            if row["status_code"] != "Cancelled" and link["requires_processing"]:
                require(visa not in charged_visas, f"Повторное начисление оформления визы {visa}")
                charged_visas.add(visa)
        if row["status_code"] == "Cancelled":
            continue
        if row["status_code"] == "Completed":
            require(tour_row["end_date"] < day, f"Завершена будущая поездка {booking}")
        flights = owned(state, "booking_flights", "booking_bk", booking)
        expected = {flight["flight_slot"]: flight["flight_bk"] for flight in owned(state, "tour_flights", "tour_bk", tour)}
        require({flight["flight_slot"]: flight["flight_bk"] for flight in flights} == expected,
                f"Персональные перелёты не соответствуют туру {booking}")
        for flight in flights:
            if flight["seat"] is not None:
                seat = (flight["flight_bk"], flight["seat"])
                require(seat not in seats, f"Повторное место {seat}")
                seats.add(seat)


def validate_staging(conn, package, knots, load_date):
    """Проверяет результат наложения пакета до вставки якорей и исторических версий."""
    before = read_model(conn, load_date)
    expected = overlay(before, package)
    validate_state(expected, knots, load_date)
    for tie in TIES:
        if tie.immutable_owner:
            for identity, row in before[tie.source].items():
                require(expected[tie.source].get(identity) == row, f"Смена владельца запрещена: {tie.name}")
    for identity, row in expected["bookings"].items():
        previous = before["bookings"].get(identity)
        if previous:
            require(row["creation_date"] == previous["creation_date"], "Изменение даты заключения договора запрещено")
        else:
            require(row["creation_date"] == load_date.isoformat(), "Запоздавшее создание договора не поддерживается")
            # С ценами предложения сверяется только новый договор: существующая сумма уже согласована.
            if row["status_code"] != "Cancelled":
                require(Decimal(row["total"]) == quoted_total(expected, identity[0]), f"Неверная первоначальная сумма {identity[0]}")
    return expected


def validate_model(conn, expected, knots, load_date):
    """Проверяет физический результат, полноту якорей и интервалы перед общим коммитом."""
    actual = read_model(conn, load_date)
    # Сравниваем физические таблицы с результатом наложения источника, а не только числа строк.
    require(actual == expected, "Физическая модель не совпадает с ожидаемым состоянием источника")
    maps = anchor_maps(conn)
    for entity in ENTITIES:
        require(set(maps[entity.name]) == {identity[0] for identity in actual[entity.source]},
                f"Якорь без актуальных атрибутов: {entity.name}")
    validate_state(actual, knots, load_date)
    for table, keys in VERSIONED_TABLES:
        invalid = conn.execute(sql.SQL("SELECT EXISTS (SELECT 1 FROM anchor.{} WHERE valid_from > %s OR valid_to < valid_from)").format(
            sql.Identifier(table)), (load_date,)).fetchone()[0]
        require(not invalid, f"Некорректная или будущая история {table}")
        overlap = conn.execute(sql.SQL("""SELECT EXISTS (SELECT 1 FROM anchor.{} a JOIN anchor.{} b
                          ON {} AND a.valid_from < b.valid_from
                          AND daterange(a.valid_from, a.valid_to, '[]') && daterange(b.valid_from, b.valid_to, '[]'))""").format(
            sql.Identifier(table), sql.Identifier(table),
            sql.SQL(" AND ").join(sql.SQL("a.{} = b.{}").format(sql.Identifier(key), sql.Identifier(key)) for key in keys))).fetchone()[0]
        require(not overlap, f"Пересечение исторических версий {table}")
    # Проверяем отложенные ограничения до записи успешного завершения, а не после выхода из функции.
    conn.execute("SET CONSTRAINTS ALL IMMEDIATE")
