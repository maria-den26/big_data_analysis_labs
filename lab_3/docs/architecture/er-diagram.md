# ER-диаграмма физической модели

Все перечисленные таблицы находятся в схеме `anchor`. Для компактности показаны ключи и внешние ссылки; `valid_from` и `valid_to` присутствуют во всех таблицах атрибутов и связей. Полное описание — в [согласованной модели](../model.md).

Связь на диаграмме означает физический внешний ключ, а не обязательность наличия дочерних строк. Кардинальности действующих отношений ограничиваются также непересечением интервалов.

```mermaid
erDiagram
    anchor_customer {
        bigint customer_id PK
        text customer_bk UK
    }
    anchor_tour {
        bigint tour_id PK
        text tour_bk UK
    }
    anchor_hotel {
        bigint hotel_id PK
        text hotel_bk UK
    }
    anchor_flight {
        bigint flight_id PK
        text flight_bk UK
    }
    anchor_visa {
        bigint visa_id PK
        text visa_bk UK
    }
    anchor_booking {
        bigint booking_id PK
        text booking_bk UK
    }
    knot_country {
        smallint country_id PK
        text code UK
        text name
    }
    knot_visa_type {
        smallint visa_type_id PK
        text code UK
        text name
    }
    knot_visa_status {
        smallint visa_status_id PK
        text code UK
        text name
    }
    knot_flight_class {
        smallint flight_class_id PK
        text code UK
        text name
    }
    knot_booking_status {
        smallint booking_status_id PK
        text code UK
        text name
    }
    knot_airline {
        smallint airline_id PK
        text code UK
        text name
    }
    tie_customer_booking {
        bigint tie_id PK
        bigint booking_id FK
        bigint customer_id FK
        date valid_from
        date valid_to
    }
    anchor_booking ||--o{ tie_customer_booking : "booking_id"
    anchor_customer ||--o{ tie_customer_booking : "customer_id"
    tie_tour_booking {
        bigint tie_id PK
        bigint booking_id FK
        bigint tour_id FK
        date valid_from
        date valid_to
    }
    anchor_booking ||--o{ tie_tour_booking : "booking_id"
    anchor_tour ||--o{ tie_tour_booking : "tour_id"
    tie_customer_visa {
        bigint tie_id PK
        bigint visa_id FK
        bigint customer_id FK
        date valid_from
        date valid_to
    }
    anchor_visa ||--o{ tie_customer_visa : "visa_id"
    anchor_customer ||--o{ tie_customer_visa : "customer_id"
    tie_tour_hotel {
        bigint tie_id PK
        bigint tour_id FK
        bigint hotel_id FK
        text hotel_slot
        date valid_from
        date valid_to
    }
    anchor_tour ||--o{ tie_tour_hotel : "tour_id"
    anchor_hotel ||--o{ tie_tour_hotel : "hotel_id"
    tie_tour_flight {
        bigint tie_id PK
        bigint tour_id FK
        bigint flight_id FK
        text flight_slot
        date valid_from
        date valid_to
    }
    anchor_tour ||--o{ tie_tour_flight : "tour_id"
    anchor_flight ||--o{ tie_tour_flight : "flight_id"
    tie_booking_flight {
        bigint tie_id PK
        bigint booking_id FK
        bigint flight_id FK
        text flight_slot
        date valid_from
        date valid_to
    }
    anchor_booking ||--o{ tie_booking_flight : "booking_id"
    anchor_flight ||--o{ tie_booking_flight : "flight_id"
    tie_booking_visa {
        bigint tie_id PK
        bigint booking_id FK
        bigint visa_id FK
        text visa_slot
        date valid_from
        date valid_to
    }
    anchor_booking ||--o{ tie_booking_visa : "booking_id"
    anchor_visa ||--o{ tie_booking_visa : "visa_id"
    attribute_customer_full_name {
        bigint customer_id PK,FK
        text value
        date valid_from PK
        date valid_to
    }
    anchor_customer ||--o{ attribute_customer_full_name : "customer_id"
    attribute_customer_passport {
        bigint customer_id PK,FK
        text value
        date valid_from PK
        date valid_to
    }
    anchor_customer ||--o{ attribute_customer_passport : "customer_id"
    attribute_tour_name {
        bigint tour_id PK,FK
        text value
        date valid_from PK
        date valid_to
    }
    anchor_tour ||--o{ attribute_tour_name : "tour_id"
    attribute_tour_start_date {
        bigint tour_id PK,FK
        date value
        date valid_from PK
        date valid_to
    }
    anchor_tour ||--o{ attribute_tour_start_date : "tour_id"
    attribute_tour_end_date {
        bigint tour_id PK,FK
        date value
        date valid_from PK
        date valid_to
    }
    anchor_tour ||--o{ attribute_tour_end_date : "tour_id"
    attribute_tour_destination {
        bigint tour_id PK,FK
        smallint value FK
        date valid_from PK
        date valid_to
    }
    anchor_tour ||--o{ attribute_tour_destination : "tour_id"
    knot_country ||--o{ attribute_tour_destination : "value"
    attribute_hotel_name {
        bigint hotel_id PK,FK
        text value
        date valid_from PK
        date valid_to
    }
    anchor_hotel ||--o{ attribute_hotel_name : "hotel_id"
    attribute_hotel_address {
        bigint hotel_id PK,FK
        text value
        date valid_from PK
        date valid_to
    }
    anchor_hotel ||--o{ attribute_hotel_address : "hotel_id"
    attribute_hotel_stars {
        bigint hotel_id PK,FK
        smallint value
        date valid_from PK
        date valid_to
    }
    anchor_hotel ||--o{ attribute_hotel_stars : "hotel_id"
    attribute_hotel_price {
        bigint hotel_id PK,FK
        numeric value
        date valid_from PK
        date valid_to
    }
    anchor_hotel ||--o{ attribute_hotel_price : "hotel_id"
    attribute_flight_number {
        bigint flight_id PK,FK
        text value
        date valid_from PK
        date valid_to
    }
    anchor_flight ||--o{ attribute_flight_number : "flight_id"
    attribute_flight_date {
        bigint flight_id PK,FK
        date value
        date valid_from PK
        date valid_to
    }
    anchor_flight ||--o{ attribute_flight_date : "flight_id"
    attribute_flight_airline {
        bigint flight_id PK,FK
        smallint value FK
        date valid_from PK
        date valid_to
    }
    anchor_flight ||--o{ attribute_flight_airline : "flight_id"
    knot_airline ||--o{ attribute_flight_airline : "value"
    attribute_visa_country {
        bigint visa_id PK,FK
        smallint value FK
        date valid_from PK
        date valid_to
    }
    anchor_visa ||--o{ attribute_visa_country : "visa_id"
    knot_country ||--o{ attribute_visa_country : "value"
    attribute_visa_type {
        bigint visa_id PK,FK
        smallint value FK
        date valid_from PK
        date valid_to
    }
    anchor_visa ||--o{ attribute_visa_type : "visa_id"
    knot_visa_type ||--o{ attribute_visa_type : "value"
    attribute_visa_issue_date {
        bigint visa_id PK,FK
        date value
        date valid_from PK
        date valid_to
    }
    anchor_visa ||--o{ attribute_visa_issue_date : "visa_id"
    attribute_visa_expiry_date {
        bigint visa_id PK,FK
        date value
        date valid_from PK
        date valid_to
    }
    anchor_visa ||--o{ attribute_visa_expiry_date : "visa_id"
    attribute_visa_status {
        bigint visa_id PK,FK
        smallint value FK
        date valid_from PK
        date valid_to
    }
    anchor_visa ||--o{ attribute_visa_status : "visa_id"
    knot_visa_status ||--o{ attribute_visa_status : "value"
    attribute_visa_price {
        bigint visa_id PK,FK
        numeric value
        date valid_from PK
        date valid_to
    }
    anchor_visa ||--o{ attribute_visa_price : "visa_id"
    attribute_booking_creation_date {
        bigint booking_id PK,FK
        date value
        date valid_from PK
        date valid_to
    }
    anchor_booking ||--o{ attribute_booking_creation_date : "booking_id"
    attribute_booking_status {
        bigint booking_id PK,FK
        smallint value FK
        date valid_from PK
        date valid_to
    }
    anchor_booking ||--o{ attribute_booking_status : "booking_id"
    knot_booking_status ||--o{ attribute_booking_status : "value"
    attribute_booking_total {
        bigint booking_id PK,FK
        numeric value
        date valid_from PK
        date valid_to
    }
    anchor_booking ||--o{ attribute_booking_total : "booking_id"
    attribute_booking_commission {
        bigint booking_id PK,FK
        numeric value
        date valid_from PK
        date valid_to
    }
    anchor_booking ||--o{ attribute_booking_commission : "booking_id"
    attribute_tour_hotel_checkin {
        bigint tie_id PK,FK
        date value
        date valid_from PK
        date valid_to
    }
    tie_tour_hotel ||--o{ attribute_tour_hotel_checkin : "tie_id"
    attribute_tour_hotel_checkout {
        bigint tie_id PK,FK
        date value
        date valid_from PK
        date valid_to
    }
    tie_tour_hotel ||--o{ attribute_tour_hotel_checkout : "tie_id"
    attribute_tour_flight_class {
        bigint tie_id PK,FK
        smallint value FK
        date valid_from PK
        date valid_to
    }
    tie_tour_flight ||--o{ attribute_tour_flight_class : "tie_id"
    knot_flight_class ||--o{ attribute_tour_flight_class : "value"
    attribute_tour_flight_price {
        bigint tie_id PK,FK
        numeric value
        date valid_from PK
        date valid_to
    }
    tie_tour_flight ||--o{ attribute_tour_flight_price : "tie_id"
    attribute_booking_flight_seat {
        bigint tie_id PK,FK
        text value
        date valid_from PK
        date valid_to
    }
    tie_booking_flight ||--o{ attribute_booking_flight_seat : "tie_id"
    attribute_booking_visa_requires_processing {
        bigint tie_id PK,FK
        boolean value
        date valid_from PK
        date valid_to
    }
    tie_booking_visa ||--o{ attribute_booking_visa_requires_processing : "tie_id"
```
