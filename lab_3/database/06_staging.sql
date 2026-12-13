-- Одна дата соответствует одному неизменяемому пакету источника.
-- Пакет становится доступен ETL после готовности всех его таблиц.
CREATE TABLE IF NOT EXISTS staging.load_batches (
    load_date date PRIMARY KEY CHECK (isfinite(load_date)),
    status text NOT NULL DEFAULT 'preparing' CHECK (status IN ('preparing', 'ready')),
    created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    ready_at timestamptz,
    CHECK ((status = 'ready') = (ready_at IS NOT NULL))
);
-- Запись сущности содержит полное состояние её атрибутов, а не частичное обновление.
-- Отсутствие сущности в пакете означает отсутствие изменений.
-- Первичный ключ начинается с load_date: одна сущность может иметь состояние в каждой дате пакета.
-- Бизнес-ссылки могут вести в предыдущие пакеты; их существование проверяет ETL.

CREATE TABLE IF NOT EXISTS staging.customers (
    load_date date NOT NULL REFERENCES staging.load_batches(load_date),
    customer_bk text NOT NULL,
    full_name text NOT NULL,
    passport text NOT NULL,
    PRIMARY KEY (load_date, customer_bk),
    CHECK (length(btrim(customer_bk)) > 0)
);

CREATE TABLE IF NOT EXISTS staging.tours (
    load_date date NOT NULL REFERENCES staging.load_batches(load_date),
    tour_bk text NOT NULL,
    name text NOT NULL,
    start_date date NOT NULL,
    end_date date NOT NULL,
    destination_code text NOT NULL,
    CHECK (end_date >= start_date),
    PRIMARY KEY (load_date, tour_bk),
    CHECK (length(btrim(tour_bk)) > 0)
);

CREATE TABLE IF NOT EXISTS staging.hotels (
    load_date date NOT NULL REFERENCES staging.load_batches(load_date),
    hotel_bk text NOT NULL,
    name text NOT NULL,
    address text NOT NULL,
    stars smallint NOT NULL CHECK (stars BETWEEN 1 AND 5),
    price numeric(14,2) NOT NULL CHECK (price >= 0 AND price <> 'NaN'::numeric),
    PRIMARY KEY (load_date, hotel_bk),
    CHECK (length(btrim(hotel_bk)) > 0)
);

CREATE TABLE IF NOT EXISTS staging.flights (
    load_date date NOT NULL REFERENCES staging.load_batches(load_date),
    flight_bk text NOT NULL,
    number text NOT NULL,
    flight_date date NOT NULL,
    airline_code text NOT NULL,
    PRIMARY KEY (load_date, flight_bk),
    CHECK (length(btrim(flight_bk)) > 0)
);

CREATE TABLE IF NOT EXISTS staging.visas (
    load_date date NOT NULL REFERENCES staging.load_batches(load_date),
    visa_bk text NOT NULL,
    country_code text NOT NULL,
    type_code text NOT NULL,
    issue_date date NOT NULL,
    expiry_date date NOT NULL,
    status_code text NOT NULL,
    price numeric(14,2) NOT NULL CHECK (price >= 0 AND price <> 'NaN'::numeric),
    CHECK (expiry_date >= issue_date),
    PRIMARY KEY (load_date, visa_bk),
    CHECK (length(btrim(visa_bk)) > 0)
);

CREATE TABLE IF NOT EXISTS staging.bookings (
    load_date date NOT NULL REFERENCES staging.load_batches(load_date),
    booking_bk text NOT NULL,
    creation_date date NOT NULL,
    status_code text NOT NULL,
    total numeric(14,2) NOT NULL CHECK (total >= 0 AND total <> 'NaN'::numeric),
    commission numeric(14,2) NOT NULL CHECK (commission >= 0 AND commission <> 'NaN'::numeric),
    CHECK (total >= commission),
    PRIMARY KEY (load_date, booking_bk),
    CHECK (length(btrim(booking_bk)) > 0)
);

-- Ключ отношения: booking_bk; delete явно прекращает отношение.
CREATE TABLE IF NOT EXISTS staging.customer_bookings (
    load_date date NOT NULL REFERENCES staging.load_batches(load_date),
    booking_bk text NOT NULL CHECK (length(btrim(booking_bk)) > 0),
    operation text NOT NULL CHECK (operation IN ('upsert', 'delete')),
    customer_bk text CHECK (customer_bk IS NULL OR length(btrim(customer_bk)) > 0),
    CHECK (operation <> 'upsert' OR (customer_bk IS NOT NULL)),
    CHECK (operation <> 'delete' OR (customer_bk IS NULL)),
    PRIMARY KEY (load_date, booking_bk)
);

-- Ключ отношения: booking_bk; delete явно прекращает отношение.
CREATE TABLE IF NOT EXISTS staging.tour_bookings (
    load_date date NOT NULL REFERENCES staging.load_batches(load_date),
    booking_bk text NOT NULL CHECK (length(btrim(booking_bk)) > 0),
    operation text NOT NULL CHECK (operation IN ('upsert', 'delete')),
    tour_bk text CHECK (tour_bk IS NULL OR length(btrim(tour_bk)) > 0),
    CHECK (operation <> 'upsert' OR (tour_bk IS NOT NULL)),
    CHECK (operation <> 'delete' OR (tour_bk IS NULL)),
    PRIMARY KEY (load_date, booking_bk)
);

-- Ключ отношения: visa_bk; delete явно прекращает отношение.
CREATE TABLE IF NOT EXISTS staging.customer_visas (
    load_date date NOT NULL REFERENCES staging.load_batches(load_date),
    visa_bk text NOT NULL CHECK (length(btrim(visa_bk)) > 0),
    operation text NOT NULL CHECK (operation IN ('upsert', 'delete')),
    customer_bk text CHECK (customer_bk IS NULL OR length(btrim(customer_bk)) > 0),
    CHECK (operation <> 'upsert' OR (customer_bk IS NOT NULL)),
    CHECK (operation <> 'delete' OR (customer_bk IS NULL)),
    PRIMARY KEY (load_date, visa_bk)
);

-- Ключ отношения: tour_bk, hotel_slot; delete явно прекращает отношение.
CREATE TABLE IF NOT EXISTS staging.tour_hotels (
    load_date date NOT NULL REFERENCES staging.load_batches(load_date),
    tour_bk text NOT NULL CHECK (length(btrim(tour_bk)) > 0),
    hotel_slot text NOT NULL CHECK (length(btrim(hotel_slot)) > 0),
    operation text NOT NULL CHECK (operation IN ('upsert', 'delete')),
    hotel_bk text CHECK (hotel_bk IS NULL OR length(btrim(hotel_bk)) > 0),
    checkin date CHECK (isfinite(checkin)),
    checkout date CHECK (isfinite(checkout)),
    CHECK (operation <> 'upsert' OR (hotel_bk IS NOT NULL AND checkin IS NOT NULL AND checkout IS NOT NULL)),
    CHECK (operation <> 'delete' OR (hotel_bk IS NULL AND checkin IS NULL AND checkout IS NULL)),
    CHECK (checkout > checkin),
    PRIMARY KEY (load_date, tour_bk, hotel_slot)
);

-- Ключ отношения: tour_bk, flight_slot; delete явно прекращает отношение.
CREATE TABLE IF NOT EXISTS staging.tour_flights (
    load_date date NOT NULL REFERENCES staging.load_batches(load_date),
    tour_bk text NOT NULL CHECK (length(btrim(tour_bk)) > 0),
    flight_slot text NOT NULL CHECK (length(btrim(flight_slot)) > 0),
    operation text NOT NULL CHECK (operation IN ('upsert', 'delete')),
    flight_bk text CHECK (flight_bk IS NULL OR length(btrim(flight_bk)) > 0),
    class_code text,
    price numeric(14,2) CHECK (price >= 0 AND price <> 'NaN'::numeric),
    CHECK (operation <> 'upsert' OR (flight_bk IS NOT NULL AND class_code IS NOT NULL AND price IS NOT NULL)),
    CHECK (operation <> 'delete' OR (flight_bk IS NULL AND class_code IS NULL AND price IS NULL)),
    PRIMARY KEY (load_date, tour_bk, flight_slot)
);

-- Ключ отношения: booking_bk, flight_slot; delete явно прекращает отношение.
-- NULL в seat допустим при upsert: вылет известен, но место пассажиру ещё не назначено.
CREATE TABLE IF NOT EXISTS staging.booking_flights (
    load_date date NOT NULL REFERENCES staging.load_batches(load_date),
    booking_bk text NOT NULL CHECK (length(btrim(booking_bk)) > 0),
    flight_slot text NOT NULL CHECK (length(btrim(flight_slot)) > 0),
    operation text NOT NULL CHECK (operation IN ('upsert', 'delete')),
    flight_bk text CHECK (flight_bk IS NULL OR length(btrim(flight_bk)) > 0),
    seat text CHECK (length(btrim(seat)) > 0),
    CHECK (operation <> 'upsert' OR flight_bk IS NOT NULL),
    CHECK (operation <> 'delete' OR (flight_bk IS NULL AND seat IS NULL)),
    PRIMARY KEY (load_date, booking_bk, flight_slot)
);

-- Ключ отношения: booking_bk, visa_slot; delete явно прекращает отношение.
CREATE TABLE IF NOT EXISTS staging.booking_visas (
    load_date date NOT NULL REFERENCES staging.load_batches(load_date),
    booking_bk text NOT NULL CHECK (length(btrim(booking_bk)) > 0),
    visa_slot text NOT NULL CHECK (length(btrim(visa_slot)) > 0),
    operation text NOT NULL CHECK (operation IN ('upsert', 'delete')),
    visa_bk text CHECK (visa_bk IS NULL OR length(btrim(visa_bk)) > 0),
    requires_processing boolean,
    CHECK (operation <> 'upsert' OR (visa_bk IS NOT NULL AND requires_processing IS NOT NULL)),
    CHECK (operation <> 'delete' OR (visa_bk IS NULL AND requires_processing IS NULL)),
    PRIMARY KEY (load_date, booking_bk, visa_slot)
);
