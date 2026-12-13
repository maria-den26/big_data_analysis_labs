"""Связи бронирования с услугами и расчёт согласованных сумм договора."""

from datetime import date
from decimal import Decimal

from generator.entities import change, money, put


def services(state, table, owner_column, owner):
    """Возвращает позиции услуг владельца в устойчивом порядке."""
    return [row for _, row in sorted(state[table].items()) if row[owner_column] == owner]


def tour_cost(state, tour):
    """Суммирует текущие предложения перелётов и стоимость ночей проживания."""
    total = sum((Decimal(row["price"]) for row in services(state, "tour_flights", "tour_bk", tour)), Decimal(0))
    for row in services(state, "tour_hotels", "tour_bk", tour):
        # День выезда не оплачивается как отдельная ночь.
        nights = (date.fromisoformat(row["checkout"]) - date.fromisoformat(row["checkin"])).days
        total += Decimal(state["hotels"][(row["hotel_bk"],)]["price"]) * nights
    return total


def booking_cost(state, booking):
    """Вычисляет предложение по выбранному туру, визовым услугам и комиссии."""
    tour = state["tour_bookings"][(booking,)]["tour_bk"]
    total = tour_cost(state, tour) + Decimal(state["bookings"][(booking,)]["commission"])
    for row in services(state, "booking_visas", "booking_bk", booking):
        # Использование готовой визы не означает повторную оплату её оформления.
        if row["requires_processing"]:
            total += Decimal(state["visas"][(row["visa_bk"],)]["price"])
    return money(total)


def sync_booking_flights(state, booking, assign_seats=True):
    """Согласует персональные вылеты с туром, не перенося старое место при замене рейса."""
    tour = state["tour_bookings"][(booking,)]["tour_bk"]
    flights = services(state, "tour_flights", "tour_bk", tour)
    slots = {row["flight_slot"] for row in flights}
    for identity in list(state["booking_flights"]):
        if identity[0] == booking and identity[1] not in slots:
            del state["booking_flights"][identity]
    for row in flights:
        identity = (booking, row["flight_slot"])
        previous = state["booking_flights"].get(identity)
        if previous and previous["flight_bk"] == row["flight_bk"]:
            continue
        # Место на заменённом рейсе назначается заново либо остаётся неизвестным.
        seat = f"{10 + int(booking[1:])}{'A' if row['flight_slot'] == 'outbound' else 'B'}" if assign_seats else None
        put(state, "booking_flights", booking_bk=booking, flight_slot=row["flight_slot"],
            operation="upsert", flight_bk=row["flight_bk"], seat=seat)


def add_booking(state, number, customer, tour, visa, load_date, processing=True):
    """Создаёт договор и фиксирует сумму по условиям на дату его заключения."""
    bk = f"B{number:03}"
    put(state, "bookings", booking_bk=bk, creation_date=load_date,
        status_code="Created" if number == 10 else "Confirmed", total="0.00",
        commission=money(4000 if number == 1 else 2500 + number * 100))
    put(state, "customer_bookings", booking_bk=bk, operation="upsert", customer_bk=f"C{customer:03}")
    put(state, "tour_bookings", booking_bk=bk, operation="upsert", tour_bk=f"T{tour:03}")
    put(state, "booking_visas", booking_bk=bk, visa_slot="entry", operation="upsert",
        visa_bk=f"V{visa:03}", requires_processing=processing)
    sync_booking_flights(state, bk)
    change(state, "bookings", bk, total=booking_cost(state, bk))


def amend_contract(state, booking, commission=None):
    """Явно фиксирует согласованное изменение договора; рыночные изменения сюда не попадают."""
    # Вызывается сценарием соглашения с клиентом, а не при каждом изменении цены услуги.
    if commission is not None:
        change(state, "bookings", booking, commission=money(commission))
    change(state, "bookings", booking, total=booking_cost(state, booking))


def cancel_booking(state, booking):
    """Отменяет договор с полным возвратом и прекращением персональных услуг."""
    change(state, "bookings", booking, status_code="Cancelled", total="0.00", commission="0.00")
    for table in ("booking_flights", "booking_visas"):
        for identity in list(state[table]):
            if identity[0] == booking:
                del state[table][identity]
