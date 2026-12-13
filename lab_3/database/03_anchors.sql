-- Якоря содержат только технический идентификатор и бизнес-ключ источника.
-- Паспорт, названия и даты вынесены в атрибуты: их исправление не создаёт новый якорь.

-- Клиент
CREATE TABLE IF NOT EXISTS anchor.anchor_customer (
    customer_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    customer_bk text NOT NULL UNIQUE CHECK (length(btrim(customer_bk)) > 0)
);

-- Общий тур агентства
CREATE TABLE IF NOT EXISTS anchor.anchor_tour (
    tour_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    tour_bk text NOT NULL UNIQUE CHECK (length(btrim(tour_bk)) > 0)
);

-- Отель
CREATE TABLE IF NOT EXISTS anchor.anchor_hotel (
    hotel_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    hotel_bk text NOT NULL UNIQUE CHECK (length(btrim(hotel_bk)) > 0)
);

-- Конкретный вылет
CREATE TABLE IF NOT EXISTS anchor.anchor_flight (
    flight_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    flight_bk text NOT NULL UNIQUE CHECK (length(btrim(flight_bk)) > 0)
);

-- Персональная виза
CREATE TABLE IF NOT EXISTS anchor.anchor_visa (
    visa_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    visa_bk text NOT NULL UNIQUE CHECK (length(btrim(visa_bk)) > 0)
);

-- Бронирование
CREATE TABLE IF NOT EXISTS anchor.anchor_booking (
    booking_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    booking_bk text NOT NULL UNIQUE CHECK (length(btrim(booking_bk)) > 0)
);
