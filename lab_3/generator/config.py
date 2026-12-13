"""Фиксированные даты, справочники и контракт таблиц синтетического источника."""

# Фиксированы и случайность, и бизнес-даты: повтор не зависит от дня запуска генератора.
SEED = 20261212
LOCALE = "ru_RU"
LOAD_DATES = ("2026-01-01", "2026-01-15", "2026-02-15")
TRIPS = (
    ("2026-01-28", "2026-02-04", "TR"),
    ("2026-02-20", "2026-02-27", "EG"),
    ("2026-04-10", "2026-04-17", "IT"),
    ("2026-05-28", "2026-06-04", "AE"),
    ("2026-07-10", "2026-07-17", "TH"),
    ("2026-08-28", "2026-09-04", "ES"),
    ("2026-10-10", "2026-10-17", "GR"),
    ("2026-11-28", "2026-12-05", "FR"),
)
KNOTS = {
    "country": [("TR", "Турция"), ("EG", "Египет"), ("IT", "Италия"), ("AE", "ОАЭ"),
                ("TH", "Таиланд"), ("ES", "Испания"), ("GR", "Греция"), ("FR", "Франция")],
    "visa_type": [("Tourist", "Туристическая"), ("Business", "Деловая")],
    "visa_status": [("Active", "Действует"), ("Expired", "Истекла"), ("Revoked", "Отозвана")],
    "flight_class": [("Economy", "Эконом"), ("Business", "Бизнес"), ("First", "Первый")],
    "booking_status": [("Created", "Создано"), ("Confirmed", "Подтверждено"),
                       ("Completed", "Завершено"), ("Cancelled", "Отменено")],
    "airline": [("TK", "Turkish Airlines"), ("EK", "Emirates"), ("SU", "Аэрофлот")],
}
# Порядок полей един для экспорта, публикации и чтения staging; ключи заданы отдельно ниже.
TABLES = {
    "customers": ("customer_bk", "full_name", "passport"),
    "tours": ("tour_bk", "name", "start_date", "end_date", "destination_code"),
    "hotels": ("hotel_bk", "name", "address", "stars", "price"),
    "flights": ("flight_bk", "number", "flight_date", "airline_code"),
    "visas": ("visa_bk", "country_code", "type_code", "issue_date", "expiry_date", "status_code", "price"),
    "bookings": ("booking_bk", "creation_date", "status_code", "total", "commission"),
    "customer_bookings": ("booking_bk", "operation", "customer_bk"),
    "tour_bookings": ("booking_bk", "operation", "tour_bk"),
    "customer_visas": ("visa_bk", "operation", "customer_bk"),
    "tour_hotels": ("tour_bk", "hotel_slot", "operation", "hotel_bk", "checkin", "checkout"),
    "tour_flights": ("tour_bk", "flight_slot", "operation", "flight_bk", "class_code", "price"),
    "booking_flights": ("booking_bk", "flight_slot", "operation", "flight_bk", "seat"),
    "booking_visas": ("booking_bk", "visa_slot", "operation", "visa_bk", "requires_processing"),
}
ENTITY_TABLES = tuple(TABLES)[:6]
KEYS = {table: (columns[0],) for table, columns in TABLES.items()}
KEYS.update({"tour_hotels": ("tour_bk", "hotel_slot"),
             "tour_flights": ("tour_bk", "flight_slot"),
             "booking_flights": ("booking_bk", "flight_slot"),
             "booking_visas": ("booking_bk", "visa_slot")})
