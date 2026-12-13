"""Три снимка источника и минимальные инкременты между ними."""

from copy import deepcopy

from generator.config import ENTITY_TABLES, KEYS, LOAD_DATES, SEED, TABLES
from generator.entities import add_customer, add_flight_pair, add_hotel, add_tour, add_visa, baseline, change, put
from generator.relationships import add_booking, amend_contract, cancel_booking, sync_booking_flights


def second_snapshot(state, fake):
    """Меняет цены, переносит даты, заменяет услуги и создаёт индивидуальный тур."""
    change(state, "customers", "C005", full_name="Иванова Анна Сергеевна", passport="7515 900005")
    change(state, "hotels", "H001", price="6500.00", name="Отель «Морской берег»")
    change(state, "hotels", "H002", address="Проспект Победы, 25, корпус 2")
    change(state, "hotels", "H003", stars=4)
    change(state, "flights", "F009", number="TK2009")
    change(state, "flights", "F010", airline_code="EK")
    change(state, "tours", "T005", name="Летний отдых в Таиланде")
    # Один и тот же вылет используется двумя турами: перенос должен обновить оба маршрута.
    for tour in ("T002", "T010"):
        change(state, "tours", tour, start_date="2026-02-21", end_date="2026-02-28")
        change(state, "tour_hotels", (tour, "main"), checkin="2026-02-21", checkout="2026-02-28")
    change(state, "flights", "F003", flight_date="2026-02-21")
    change(state, "flights", "F004", flight_date="2026-02-28")
    change(state, "visas", "V001", expiry_date="2026-06-30", status_code="Active")
    change(state, "visas", "V004", status_code="Revoked")
    change(state, "visas", "V010", type_code="Business", price="4000.00")
    change(state, "visas", "V011", issue_date="2025-11-28")
    for number in (13, 14):
        add_customer(state, fake, number)
        add_hotel(state, fake, number)
    add_flight_pair(state, 9, "2026-10-11", "2026-10-18")
    change(state, "tours", "T007", start_date="2026-10-11", end_date="2026-10-18")
    change(state, "tour_hotels", ("T007", "main"), checkin="2026-10-11", checkout="2026-10-18")
    for offset, slot in enumerate(("outbound", "return")):
        change(state, "tour_flights", ("T007", slot), flight_bk=f"F{17 + offset:03}")
    # Старые места нельзя автоматически переносить на новый самолёт.
    sync_booking_flights(state, "B007", assign_seats=False)
    change(state, "tour_hotels", ("T003", "main"), hotel_bk="H011")
    change(state, "tour_hotels", ("T006", "main"), checkout="2026-08-31")
    put(state, "tour_hotels", tour_bk="T006", hotel_slot="extension", operation="upsert",
        hotel_bk="H014", checkin="2026-08-31", checkout="2026-09-04")
    # Индивидуальный вариант получает свой тур; продукт T004 для остальных клиентов не меняется.
    add_tour(state, 13, 4, 13, "2026-05-28", "2026-06-04", "AE")
    change(state, "tours", "T013", name="Индивидуальный вариант тура T004")
    change(state, "tour_flights", ("T013", "outbound"), class_code="Business", price="23000.00")
    change(state, "tour_bookings", "B004", tour_bk="T013")
    sync_booking_flights(state, "B004")
    amend_contract(state, "B004", 3500)
    add_tour(state, 14, 6, 14, "2026-08-28", "2026-09-04", "ES")
    add_visa(state, 13, 13, "ES")
    add_visa(state, 14, 14, "IT")
    add_visa(state, 17, 6, "ES", issue_date=LOAD_DATES[1], price="5000.00")
    add_visa(state, 18, 12, "AE", issue_date="2025-11-01")
    change(state, "booking_visas", ("B006", "entry"), visa_bk="V017")
    amend_contract(state, "B006")
    change(state, "booking_visas", ("B011", "entry"), requires_processing=False)
    amend_contract(state, "B011")
    change(state, "bookings", "B010", status_code="Confirmed")
    amend_contract(state, "B010", 3900)
    change(state, "tour_flights", ("T005", "outbound"), class_code="Business", price="22000.00")
    change(state, "tour_flights", ("T005", "return"), price="20000.00")
    change(state, "booking_flights", ("B005", "outbound"), seat="35A")
    add_booking(state, 13, 13, 14, 13, LOAD_DATES[1])
    add_booking(state, 14, 14, 3, 14, LOAD_DATES[1])


def third_snapshot(state, fake):
    """Добавляет новые договоры, завершает поездки и отменяет персональные услуги."""
    change(state, "customers", "C005", full_name="Иванова Анна Семёновна")
    change(state, "hotels", "H001", price="8000.00", name="Отель «Морской берег — курорт»")
    change(state, "visas", "V001", expiry_date="2026-12-31")
    change(state, "visas", "V004", status_code="Active")
    change(state, "visas", "V010", price="4500.00")
    # Исправляются ошибочные сведения о существующей визе до её использования в T012.
    change(state, "visas", "V018", country_code="TR")
    for tour in ("T002", "T010"):
        change(state, "tours", tour, start_date="2026-02-22", end_date="2026-03-01")
        change(state, "tour_hotels", (tour, "main"), checkin="2026-02-22", checkout="2026-03-01")
    change(state, "flights", "F003", flight_date="2026-02-22")
    change(state, "flights", "F004", flight_date="2026-03-01")
    change(state, "tour_hotels", ("T006", "main"), checkout="2026-09-04")
    del state["tour_hotels"][("T006", "extension")]
    change(state, "tour_flights", ("T005", "outbound"), class_code="First", price="26000.00")
    change(state, "tour_flights", ("T005", "return"), price="23000.00")
    change(state, "booking_flights", ("B005", "outbound"), seat="36A")
    # Новые сущности проверяют инкрементальное добавление якорей на третьей дате.
    for number in (15, 16):
        add_customer(state, fake, number)
        add_hotel(state, fake, number)
        add_visa(state, number, number, "TR")
    add_flight_pair(state, 10, "2026-12-10", "2026-12-17")
    for number in (15, 16):
        add_tour(state, number, 10, number, "2026-12-10", "2026-12-17", "TR")
    change(state, "tours", "T012", name="Зимний отдых в Турции", destination_code="TR",
           start_date="2026-12-10", end_date="2026-12-17")
    change(state, "tour_hotels", ("T012", "main"), hotel_bk="H016", checkin="2026-12-10", checkout="2026-12-17")
    for offset, slot in enumerate(("outbound", "return")):
        change(state, "tour_flights", ("T012", slot), flight_bk=f"F{19 + offset:03}")
    sync_booking_flights(state, "B012", assign_seats=False)
    change(state, "booking_visas", ("B012", "entry"), visa_bk="V018", requires_processing=False)
    for booking in ("B001", "B002", "B009"):
        change(state, "bookings", booking, status_code="Completed")
    for booking in ("B008", "B010"):
        cancel_booking(state, booking)
    add_booking(state, 15, 15, 15, 15, LOAD_DATES[2])
    add_booking(state, 16, 16, 16, 16, LOAD_DATES[2])
    # Повторные поездки используют уже имеющиеся визы без нового сбора за оформление.
    add_booking(state, 17, 1, 15, 1, LOAD_DATES[2], processing=False)
    add_booking(state, 18, 2, 16, 2, LOAD_DATES[2], processing=False)


def make_package(previous, current, load_date):
    """Выделяет изменившиеся строки и явные удаления без повторов неизменных данных."""
    tables = {}
    for table, columns in TABLES.items():
        # В пакет включается полная строка изменившегося ключа, а не отдельные изменённые поля.
        rows = [deepcopy(row) for identity, row in sorted(current[table].items())
                if previous[table].get(identity) != row]
        for identity in sorted(previous[table].keys() - current[table].keys()):
            if table in ENTITY_TABLES:
                raise ValueError("Удаление якорных сущностей не входит в сценарии")
            row = dict.fromkeys(columns)
            # Удаление передаётся явно: отсутствие строки в инкременте не прекращает отношение.
            row.update(zip(KEYS[table], identity))
            row["operation"] = "delete"
            rows.append(row)
        tables[table] = sorted(rows, key=lambda row: tuple(row[column] for column in KEYS[table]))
    return {"load_date": load_date, "tables": tables}


def build_dataset(seed=SEED):
    """Возвращает три независимых снимка и их инкрементальные пакеты."""
    state, fake = baseline(seed)
    for number in range(1, 13):
        add_booking(state, number, number, 1 if number == 2 else number, number, LOAD_DATES[0])
    # Копии защищают ранние снимки от изменений, внесённых следующим сценарием.
    snapshots = [deepcopy(state)]
    second_snapshot(state, fake)
    snapshots.append(deepcopy(state))
    third_snapshot(state, fake)
    snapshots.append(deepcopy(state))
    previous = {table: {} for table in TABLES}
    packages = []
    for load_date, snapshot in zip(LOAD_DATES, snapshots):
        packages.append(make_package(previous, snapshot, load_date))
        previous = snapshot
    return packages, snapshots
