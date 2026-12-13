"""Соответствие полей источника физическим таблицам якорной модели."""

from dataclasses import dataclass

from generator.config import ENTITY_TABLES, KEYS, TABLES


@dataclass(frozen=True)
class Attribute:
    """Описывает один атрибут якоря или одно свойство версии отношения."""

    table: str
    field: str
    knot: str | None = None


@dataclass(frozen=True)
class Entity:
    """Задаёт источник якоря, его ключи и набор самостоятельных атрибутов."""

    name: str
    source: str
    attributes: tuple[Attribute, ...]

    @property
    def id_column(self):
        """Возвращает имя технического ключа."""
        return f"{self.name}_id"

    @property
    def business_key(self):
        """Возвращает имя бизнес-ключа источника."""
        return f"{self.name}_bk"


@dataclass(frozen=True)
class Tie:
    """Описывает устойчивый ключ отношения, участников и отдельные таблицы свойств."""

    name: str
    source: str
    owner: str
    target: str
    slot: str | None = None
    properties: tuple[Attribute, ...] = ()
    immutable_owner: bool = False

    @property
    def key_columns(self):
        """Возвращает физический устойчивый ключ отношения."""
        return (f"{self.owner}_id", *((self.slot,) if self.slot else ()))


def attribute(owner, suffix, field=None, knot=None):
    """Связывает физическое имя таблицы с именем исходного поля."""
    return Attribute(f"attribute_{owner}_{suffix}", field or suffix, knot)


# Один алгоритм SCD применяется ко всем перечисленным полям, включая ссылки на справочники.
ENTITIES = (
    Entity("customer", "customers", (attribute("customer", "full_name"), attribute("customer", "passport"))),
    Entity("tour", "tours", (attribute("tour", "name"), attribute("tour", "start_date"),
           attribute("tour", "end_date"), attribute("tour", "destination", "destination_code", "country"))),
    Entity("hotel", "hotels", (attribute("hotel", "name"), attribute("hotel", "address"),
           attribute("hotel", "stars"), attribute("hotel", "price"))),
    Entity("flight", "flights", (attribute("flight", "number"), attribute("flight", "date", "flight_date"),
           attribute("flight", "airline", "airline_code", "airline"))),
    Entity("visa", "visas", (attribute("visa", "country", "country_code", "country"),
           attribute("visa", "type", "type_code", "visa_type"), attribute("visa", "issue_date"),
           attribute("visa", "expiry_date"), attribute("visa", "status", "status_code", "visa_status"),
           attribute("visa", "price"))),
    Entity("booking", "bookings", (attribute("booking", "creation_date"),
           attribute("booking", "status", "status_code", "booking_status"),
           attribute("booking", "total"), attribute("booking", "commission"))),
)
# В однозначных отношениях ключом служит владелец, в многозначных к нему добавляется позиция услуги.
TIES = (
    Tie("customer_booking", "customer_bookings", "booking", "customer", immutable_owner=True),
    Tie("tour_booking", "tour_bookings", "booking", "tour"),
    Tie("customer_visa", "customer_visas", "visa", "customer", immutable_owner=True),
    Tie("tour_hotel", "tour_hotels", "tour", "hotel", "hotel_slot", (
        attribute("tour_hotel", "checkin"), attribute("tour_hotel", "checkout"))),
    Tie("tour_flight", "tour_flights", "tour", "flight", "flight_slot", (
        attribute("tour_flight", "class", "class_code", "flight_class"), attribute("tour_flight", "price"))),
    Tie("booking_flight", "booking_flights", "booking", "flight", "flight_slot", (
        attribute("booking_flight", "seat"),)),
    Tie("booking_visa", "booking_visas", "booking", "visa", "visa_slot", (
        attribute("booking_visa", "requires_processing"),)),
)
KNOT_NAMES = ("country", "visa_type", "visa_status", "flight_class", "booking_status", "airline")
# Общий перечень используется для проверки интервалов всех атрибутов, связей и их свойств.
VERSIONED_TABLES = tuple(
    [(attr.table, (entity.id_column,)) for entity in ENTITIES for attr in entity.attributes]
    + [(f"tie_{tie.name}", tie.key_columns) for tie in TIES]
    + [(attr.table, ("tie_id",)) for tie in TIES for attr in tie.properties]
)
