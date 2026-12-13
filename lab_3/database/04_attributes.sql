-- Каждый атрибут якоря хранится в отдельной таблице; значение справочника хранится как внешний ключ.
-- Включительные интервалы не пересекаются; открытый интервал имеет valid_to = NULL.
-- EXCLUDE запрещает пересечение диапазонов одного владельца, включая закрытые версии.
-- NULL в верхней границе daterange означает неограниченный срок действия версии.

CREATE TABLE IF NOT EXISTS anchor.attribute_customer_full_name (
    customer_id bigint NOT NULL REFERENCES anchor.anchor_customer(customer_id),
    value text NOT NULL CHECK (length(btrim(value)) > 0),
    valid_from date NOT NULL CHECK (isfinite(valid_from)),
    valid_to date,
    CHECK (valid_to IS NULL OR (isfinite(valid_to) AND valid_to >= valid_from)),
    PRIMARY KEY (customer_id, valid_from),
    EXCLUDE USING gist (customer_id WITH =, daterange(valid_from, valid_to, '[]') WITH &&)
);

CREATE TABLE IF NOT EXISTS anchor.attribute_customer_passport (
    customer_id bigint NOT NULL REFERENCES anchor.anchor_customer(customer_id),
    value text NOT NULL CHECK (length(btrim(value)) > 0),
    valid_from date NOT NULL CHECK (isfinite(valid_from)),
    valid_to date,
    CHECK (valid_to IS NULL OR (isfinite(valid_to) AND valid_to >= valid_from)),
    PRIMARY KEY (customer_id, valid_from),
    EXCLUDE USING gist (customer_id WITH =, daterange(valid_from, valid_to, '[]') WITH &&)
);

-- Даты поездки являются значениями атрибутов, а не датами действия исторических версий.
CREATE TABLE IF NOT EXISTS anchor.attribute_tour_name (
    tour_id bigint NOT NULL REFERENCES anchor.anchor_tour(tour_id),
    value text NOT NULL CHECK (length(btrim(value)) > 0),
    valid_from date NOT NULL CHECK (isfinite(valid_from)),
    valid_to date,
    CHECK (valid_to IS NULL OR (isfinite(valid_to) AND valid_to >= valid_from)),
    PRIMARY KEY (tour_id, valid_from),
    EXCLUDE USING gist (tour_id WITH =, daterange(valid_from, valid_to, '[]') WITH &&)
);

CREATE TABLE IF NOT EXISTS anchor.attribute_tour_start_date (
    tour_id bigint NOT NULL REFERENCES anchor.anchor_tour(tour_id),
    value date NOT NULL CHECK (isfinite(value)),
    valid_from date NOT NULL CHECK (isfinite(valid_from)),
    valid_to date,
    CHECK (valid_to IS NULL OR (isfinite(valid_to) AND valid_to >= valid_from)),
    PRIMARY KEY (tour_id, valid_from),
    EXCLUDE USING gist (tour_id WITH =, daterange(valid_from, valid_to, '[]') WITH &&)
);

CREATE TABLE IF NOT EXISTS anchor.attribute_tour_end_date (
    tour_id bigint NOT NULL REFERENCES anchor.anchor_tour(tour_id),
    value date NOT NULL CHECK (isfinite(value)),
    valid_from date NOT NULL CHECK (isfinite(valid_from)),
    valid_to date,
    CHECK (valid_to IS NULL OR (isfinite(valid_to) AND valid_to >= valid_from)),
    PRIMARY KEY (tour_id, valid_from),
    EXCLUDE USING gist (tour_id WITH =, daterange(valid_from, valid_to, '[]') WITH &&)
);

CREATE TABLE IF NOT EXISTS anchor.attribute_tour_destination (
    tour_id bigint NOT NULL REFERENCES anchor.anchor_tour(tour_id),
    value smallint NOT NULL REFERENCES anchor.knot_country(country_id),
    valid_from date NOT NULL CHECK (isfinite(valid_from)),
    valid_to date,
    CHECK (valid_to IS NULL OR (isfinite(valid_to) AND valid_to >= valid_from)),
    PRIMARY KEY (tour_id, valid_from),
    EXCLUDE USING gist (tour_id WITH =, daterange(valid_from, valid_to, '[]') WITH &&)
);

CREATE TABLE IF NOT EXISTS anchor.attribute_hotel_name (
    hotel_id bigint NOT NULL REFERENCES anchor.anchor_hotel(hotel_id),
    value text NOT NULL CHECK (length(btrim(value)) > 0),
    valid_from date NOT NULL CHECK (isfinite(valid_from)),
    valid_to date,
    CHECK (valid_to IS NULL OR (isfinite(valid_to) AND valid_to >= valid_from)),
    PRIMARY KEY (hotel_id, valid_from),
    EXCLUDE USING gist (hotel_id WITH =, daterange(valid_from, valid_to, '[]') WITH &&)
);

CREATE TABLE IF NOT EXISTS anchor.attribute_hotel_address (
    hotel_id bigint NOT NULL REFERENCES anchor.anchor_hotel(hotel_id),
    value text NOT NULL CHECK (length(btrim(value)) > 0),
    valid_from date NOT NULL CHECK (isfinite(valid_from)),
    valid_to date,
    CHECK (valid_to IS NULL OR (isfinite(valid_to) AND valid_to >= valid_from)),
    PRIMARY KEY (hotel_id, valid_from),
    EXCLUDE USING gist (hotel_id WITH =, daterange(valid_from, valid_to, '[]') WITH &&)
);

CREATE TABLE IF NOT EXISTS anchor.attribute_hotel_stars (
    hotel_id bigint NOT NULL REFERENCES anchor.anchor_hotel(hotel_id),
    value smallint NOT NULL CHECK (value BETWEEN 1 AND 5),
    valid_from date NOT NULL CHECK (isfinite(valid_from)),
    valid_to date,
    CHECK (valid_to IS NULL OR (isfinite(valid_to) AND valid_to >= valid_from)),
    PRIMARY KEY (hotel_id, valid_from),
    EXCLUDE USING gist (hotel_id WITH =, daterange(valid_from, valid_to, '[]') WITH &&)
);

-- Единая цена за ночь; тарифы по категориям номеров в учебной модели не выделяются.
CREATE TABLE IF NOT EXISTS anchor.attribute_hotel_price (
    hotel_id bigint NOT NULL REFERENCES anchor.anchor_hotel(hotel_id),
    value numeric(14,2) NOT NULL CHECK (value >= 0 AND value <> 'NaN'::numeric),
    valid_from date NOT NULL CHECK (isfinite(valid_from)),
    valid_to date,
    CHECK (valid_to IS NULL OR (isfinite(valid_to) AND valid_to >= valid_from)),
    PRIMARY KEY (hotel_id, valid_from),
    EXCLUDE USING gist (hotel_id WITH =, daterange(valid_from, valid_to, '[]') WITH &&)
);

-- Якорь описывает общий вылет; цена и класс находятся в свойствах TourFlight, место — BookingFlight.
CREATE TABLE IF NOT EXISTS anchor.attribute_flight_number (
    flight_id bigint NOT NULL REFERENCES anchor.anchor_flight(flight_id),
    value text NOT NULL CHECK (length(btrim(value)) > 0),
    valid_from date NOT NULL CHECK (isfinite(valid_from)),
    valid_to date,
    CHECK (valid_to IS NULL OR (isfinite(valid_to) AND valid_to >= valid_from)),
    PRIMARY KEY (flight_id, valid_from),
    EXCLUDE USING gist (flight_id WITH =, daterange(valid_from, valid_to, '[]') WITH &&)
);

CREATE TABLE IF NOT EXISTS anchor.attribute_flight_date (
    flight_id bigint NOT NULL REFERENCES anchor.anchor_flight(flight_id),
    value date NOT NULL CHECK (isfinite(value)),
    valid_from date NOT NULL CHECK (isfinite(valid_from)),
    valid_to date,
    CHECK (valid_to IS NULL OR (isfinite(valid_to) AND valid_to >= valid_from)),
    PRIMARY KEY (flight_id, valid_from),
    EXCLUDE USING gist (flight_id WITH =, daterange(valid_from, valid_to, '[]') WITH &&)
);

CREATE TABLE IF NOT EXISTS anchor.attribute_flight_airline (
    flight_id bigint NOT NULL REFERENCES anchor.anchor_flight(flight_id),
    value smallint NOT NULL REFERENCES anchor.knot_airline(airline_id),
    valid_from date NOT NULL CHECK (isfinite(valid_from)),
    valid_to date,
    CHECK (valid_to IS NULL OR (isfinite(valid_to) AND valid_to >= valid_from)),
    PRIMARY KEY (flight_id, valid_from),
    EXCLUDE USING gist (flight_id WITH =, daterange(valid_from, valid_to, '[]') WITH &&)
);

CREATE TABLE IF NOT EXISTS anchor.attribute_visa_country (
    visa_id bigint NOT NULL REFERENCES anchor.anchor_visa(visa_id),
    value smallint NOT NULL REFERENCES anchor.knot_country(country_id),
    valid_from date NOT NULL CHECK (isfinite(valid_from)),
    valid_to date,
    CHECK (valid_to IS NULL OR (isfinite(valid_to) AND valid_to >= valid_from)),
    PRIMARY KEY (visa_id, valid_from),
    EXCLUDE USING gist (visa_id WITH =, daterange(valid_from, valid_to, '[]') WITH &&)
);

CREATE TABLE IF NOT EXISTS anchor.attribute_visa_type (
    visa_id bigint NOT NULL REFERENCES anchor.anchor_visa(visa_id),
    value smallint NOT NULL REFERENCES anchor.knot_visa_type(visa_type_id),
    valid_from date NOT NULL CHECK (isfinite(valid_from)),
    valid_to date,
    CHECK (valid_to IS NULL OR (isfinite(valid_to) AND valid_to >= valid_from)),
    PRIMARY KEY (visa_id, valid_from),
    EXCLUDE USING gist (visa_id WITH =, daterange(valid_from, valid_to, '[]') WITH &&)
);

CREATE TABLE IF NOT EXISTS anchor.attribute_visa_issue_date (
    visa_id bigint NOT NULL REFERENCES anchor.anchor_visa(visa_id),
    value date NOT NULL CHECK (isfinite(value)),
    valid_from date NOT NULL CHECK (isfinite(valid_from)),
    valid_to date,
    CHECK (valid_to IS NULL OR (isfinite(valid_to) AND valid_to >= valid_from)),
    PRIMARY KEY (visa_id, valid_from),
    EXCLUDE USING gist (visa_id WITH =, daterange(valid_from, valid_to, '[]') WITH &&)
);

-- value хранит срок действия документа, valid_to — конец актуальности сведений об этом сроке.
CREATE TABLE IF NOT EXISTS anchor.attribute_visa_expiry_date (
    visa_id bigint NOT NULL REFERENCES anchor.anchor_visa(visa_id),
    value date NOT NULL CHECK (isfinite(value)),
    valid_from date NOT NULL CHECK (isfinite(valid_from)),
    valid_to date,
    CHECK (valid_to IS NULL OR (isfinite(valid_to) AND valid_to >= valid_from)),
    PRIMARY KEY (visa_id, valid_from),
    EXCLUDE USING gist (visa_id WITH =, daterange(valid_from, valid_to, '[]') WITH &&)
);

CREATE TABLE IF NOT EXISTS anchor.attribute_visa_status (
    visa_id bigint NOT NULL REFERENCES anchor.anchor_visa(visa_id),
    value smallint NOT NULL REFERENCES anchor.knot_visa_status(visa_status_id),
    valid_from date NOT NULL CHECK (isfinite(valid_from)),
    valid_to date,
    CHECK (valid_to IS NULL OR (isfinite(valid_to) AND valid_to >= valid_from)),
    PRIMARY KEY (visa_id, valid_from),
    EXCLUDE USING gist (visa_id WITH =, daterange(valid_from, valid_to, '[]') WITH &&)
);

CREATE TABLE IF NOT EXISTS anchor.attribute_visa_price (
    visa_id bigint NOT NULL REFERENCES anchor.anchor_visa(visa_id),
    value numeric(14,2) NOT NULL CHECK (value >= 0 AND value <> 'NaN'::numeric),
    valid_from date NOT NULL CHECK (isfinite(valid_from)),
    valid_to date,
    CHECK (valid_to IS NULL OR (isfinite(valid_to) AND valid_to >= valid_from)),
    PRIMARY KEY (visa_id, valid_from),
    EXCLUDE USING gist (visa_id WITH =, daterange(valid_from, valid_to, '[]') WITH &&)
);

CREATE TABLE IF NOT EXISTS anchor.attribute_booking_creation_date (
    booking_id bigint NOT NULL REFERENCES anchor.anchor_booking(booking_id),
    value date NOT NULL CHECK (isfinite(value)),
    valid_from date NOT NULL CHECK (isfinite(valid_from)),
    valid_to date,
    CHECK (valid_to IS NULL OR (isfinite(valid_to) AND valid_to >= valid_from)),
    PRIMARY KEY (booking_id, valid_from),
    EXCLUDE USING gist (booking_id WITH =, daterange(valid_from, valid_to, '[]') WITH &&)
);

CREATE TABLE IF NOT EXISTS anchor.attribute_booking_status (
    booking_id bigint NOT NULL REFERENCES anchor.anchor_booking(booking_id),
    value smallint NOT NULL REFERENCES anchor.knot_booking_status(booking_status_id),
    valid_from date NOT NULL CHECK (isfinite(valid_from)),
    valid_to date,
    CHECK (valid_to IS NULL OR (isfinite(valid_to) AND valid_to >= valid_from)),
    PRIMARY KEY (booking_id, valid_from),
    EXCLUDE USING gist (booking_id WITH =, daterange(valid_from, valid_to, '[]') WITH &&)
);

-- Согласованная сумма договора не пересчитывается автоматически при изменении общих цен.
CREATE TABLE IF NOT EXISTS anchor.attribute_booking_total (
    booking_id bigint NOT NULL REFERENCES anchor.anchor_booking(booking_id),
    value numeric(14,2) NOT NULL CHECK (value >= 0 AND value <> 'NaN'::numeric),
    valid_from date NOT NULL CHECK (isfinite(valid_from)),
    valid_to date,
    CHECK (valid_to IS NULL OR (isfinite(valid_to) AND valid_to >= valid_from)),
    PRIMARY KEY (booking_id, valid_from),
    EXCLUDE USING gist (booking_id WITH =, daterange(valid_from, valid_to, '[]') WITH &&)
);

-- Комиссия хранится абсолютной суммой в рублях и входит в BookingTotal.
CREATE TABLE IF NOT EXISTS anchor.attribute_booking_commission (
    booking_id bigint NOT NULL REFERENCES anchor.anchor_booking(booking_id),
    value numeric(14,2) NOT NULL CHECK (value >= 0 AND value <> 'NaN'::numeric),
    valid_from date NOT NULL CHECK (isfinite(valid_from)),
    valid_to date,
    CHECK (valid_to IS NULL OR (isfinite(valid_to) AND valid_to >= valid_from)),
    PRIMARY KEY (booking_id, valid_from),
    EXCLUDE USING gist (booking_id WITH =, daterange(valid_from, valid_to, '[]') WITH &&)
);
