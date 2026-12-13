"""Построение сущностей с устойчивыми ключами и точными денежными значениями."""

from decimal import Decimal

from faker import Faker

from generator.config import KEYS, LOCALE, TABLES, TRIPS


def money(value):
    """Возвращает десятичную строку суммы без использования арифметики float."""
    # Десятичные строки сохраняют копейки при экспорте JSON и загрузке NUMERIC.
    return format(Decimal(value).quantize(Decimal("0.01")), ".2f")


def key(table, row):
    """Возвращает устойчивый ключ строки сущности или позиции услуги."""
    return tuple(row[column] for column in KEYS[table])


def put(state, table, **row):
    """Записывает полное состояние строки, проверяя соответствие контракту staging."""
    if set(row) != set(TABLES[table]):
        raise ValueError(f"Неверный набор полей {table}: {sorted(row)}")
    state[table][key(table, row)] = row


def change(state, table, identity, **values):
    """Изменяет поля существующей строки без изменения её устойчивого ключа."""
    identity = (identity,) if isinstance(identity, str) else identity
    row = dict(state[table][identity], **values)
    if key(table, row) != identity:
        raise ValueError("Устойчивый ключ строки не должен изменяться")
    put(state, table, **row)


def add_customer(state, fake, number):
    """Создаёт синтетического клиента; паспорт не используется как бизнес-ключ."""
    put(state, "customers", customer_bk=f"C{number:03}", full_name=fake.name(),
        passport=f"{7000 + number:04} {100000 + number:06}")


def add_hotel(state, fake, number):
    """Создаёт отель с единой ценой за ночь и синтетическим адресом."""
    put(state, "hotels", hotel_bk=f"H{number:03}", name=f"Отель «{fake.word().capitalize()}» {number}",
        address=fake.street_address(), stars=3 + number % 3,
        price=money(5000 if number == 1 else 4500 + number * 250))


def add_flight_pair(state, pair, start, end):
    """Создаёт вылеты туда и обратно; даты относятся к конкретному рейсу."""
    for offset, departure in enumerate((start, end)):
        number = 2 * pair - 1 + offset
        put(state, "flights", flight_bk=f"F{number:03}", number=f"TK{1000 + number}",
            flight_date=departure, airline_code="TK")


def add_tour(state, number, pair, hotel, start, end, country):
    """Создаёт общий тур и его исходный состав услуг."""
    bk = f"T{number:03}"
    put(state, "tours", tour_bk=bk, name=f"Путешествие {country} № {number}",
        start_date=start, end_date=end, destination_code=country)
    put(state, "tour_hotels", tour_bk=bk, hotel_slot="main", operation="upsert",
        hotel_bk=f"H{hotel:03}", checkin=start, checkout=end)
    for offset, slot in enumerate(("outbound", "return")):
        price = (20000, 18000)[offset] if number == 1 else 14000 + pair * 1000 - offset * 1500
        put(state, "tour_flights", tour_bk=bk, flight_slot=slot, operation="upsert",
            flight_bk=f"F{2 * pair - 1 + offset:03}", class_code="Economy", price=money(price))


def add_visa(state, number, customer, country, **overrides):
    """Создаёт персональную визу и неизменную привязку к её владельцу."""
    row = dict(visa_bk=f"V{number:03}", country_code=country, type_code="Tourist",
               issue_date="2025-12-01", expiry_date="2026-12-31", status_code="Active",
               price=money(3000 if number == 1 else 2000 + number * 100))
    row.update(overrides)
    put(state, "visas", **row)
    put(state, "customer_visas", visa_bk=row["visa_bk"], operation="upsert", customer_bk=f"C{customer:03}")


def baseline(seed):
    """Создаёт первый снимок; ни одно значение не зависит от текущей даты компьютера."""
    fake = Faker(LOCALE)
    # Локальный генератор не меняет глобальное случайное состояние других модулей.
    fake.seed_instance(seed)
    state = {table: {} for table in TABLES}
    for number in range(1, 13):
        add_customer(state, fake, number)
        add_hotel(state, fake, number)
    for pair, (start, end, _) in enumerate(TRIPS, 1):
        add_flight_pair(state, pair, start, end)
    for number in range(1, 13):
        pair = (number - 1) % len(TRIPS) + 1
        add_tour(state, number, pair, number, *TRIPS[pair - 1])
        booked_tour = 1 if number == 2 else number
        country = state["tours"][(f"T{booked_tour:03}",)]["destination_code"]
        add_visa(state, number, number, country)
    # Две проблемные визы нужны для сравнения исправленного и оставшегося нарушения.
    change(state, "visas", "V001", expiry_date="2025-12-31", status_code="Expired")
    change(state, "visas", "V003", expiry_date="2026-04-09")
    return state, fake
