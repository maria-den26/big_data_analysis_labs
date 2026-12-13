-- Каждая связь имеет отдельную таблицу версий и устойчивый ключ отношения.
-- tie_id идентифицирует физическую версию; при замене участника создаётся новый tie_id.

-- В каждый момент у бронирования один клиент; постоянство владельца дополнительно проверяет ETL.
CREATE TABLE IF NOT EXISTS anchor.tie_customer_booking (
    tie_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    booking_id bigint NOT NULL REFERENCES anchor.anchor_booking(booking_id),
    customer_id bigint NOT NULL REFERENCES anchor.anchor_customer(customer_id),
    valid_from date NOT NULL CHECK (isfinite(valid_from)),
    valid_to date,
    CHECK (valid_to IS NULL OR (isfinite(valid_to) AND valid_to >= valid_from)),
    UNIQUE (booking_id, valid_from),
    EXCLUDE USING gist (booking_id WITH =, daterange(valid_from, valid_to, '[]') WITH &&)
);

-- Переход на индивидуальный тур меняет связь, сохраняя идентификатор бронирования.
CREATE TABLE IF NOT EXISTS anchor.tie_tour_booking (
    tie_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    booking_id bigint NOT NULL REFERENCES anchor.anchor_booking(booking_id),
    tour_id bigint NOT NULL REFERENCES anchor.anchor_tour(tour_id),
    valid_from date NOT NULL CHECK (isfinite(valid_from)),
    valid_to date,
    CHECK (valid_to IS NULL OR (isfinite(valid_to) AND valid_to >= valid_from)),
    UNIQUE (booking_id, valid_from),
    EXCLUDE USING gist (booking_id WITH =, daterange(valid_from, valid_to, '[]') WITH &&)
);

CREATE TABLE IF NOT EXISTS anchor.tie_customer_visa (
    tie_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    visa_id bigint NOT NULL REFERENCES anchor.anchor_visa(visa_id),
    customer_id bigint NOT NULL REFERENCES anchor.anchor_customer(customer_id),
    valid_from date NOT NULL CHECK (isfinite(valid_from)),
    valid_to date,
    CHECK (valid_to IS NULL OR (isfinite(valid_to) AND valid_to >= valid_from)),
    UNIQUE (visa_id, valid_from),
    EXCLUDE USING gist (visa_id WITH =, daterange(valid_from, valid_to, '[]') WITH &&)
);

-- Позиция отличает дополнительный отель маршрута от замены отеля на прежнем месте.
CREATE TABLE IF NOT EXISTS anchor.tie_tour_hotel (
    tie_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    tour_id bigint NOT NULL REFERENCES anchor.anchor_tour(tour_id),
    hotel_id bigint NOT NULL REFERENCES anchor.anchor_hotel(hotel_id),
    hotel_slot text NOT NULL CHECK (length(btrim(hotel_slot)) > 0),
    valid_from date NOT NULL CHECK (isfinite(valid_from)),
    valid_to date,
    CHECK (valid_to IS NULL OR (isfinite(valid_to) AND valid_to >= valid_from)),
    UNIQUE (tour_id, hotel_slot, valid_from),
    EXCLUDE USING gist (tour_id WITH =, hotel_slot WITH =, daterange(valid_from, valid_to, '[]') WITH &&)
);

-- Один вылет может входить в разные туры с разными предложениями по классу и цене.
CREATE TABLE IF NOT EXISTS anchor.tie_tour_flight (
    tie_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    tour_id bigint NOT NULL REFERENCES anchor.anchor_tour(tour_id),
    flight_id bigint NOT NULL REFERENCES anchor.anchor_flight(flight_id),
    flight_slot text NOT NULL CHECK (length(btrim(flight_slot)) > 0),
    valid_from date NOT NULL CHECK (isfinite(valid_from)),
    valid_to date,
    CHECK (valid_to IS NULL OR (isfinite(valid_to) AND valid_to >= valid_from)),
    UNIQUE (tour_id, flight_slot, valid_from),
    EXCLUDE USING gist (tour_id WITH =, flight_slot WITH =, daterange(valid_from, valid_to, '[]') WITH &&)
);

-- Персональный вылет и его место отделены от общего предложения тура.
CREATE TABLE IF NOT EXISTS anchor.tie_booking_flight (
    tie_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    booking_id bigint NOT NULL REFERENCES anchor.anchor_booking(booking_id),
    flight_id bigint NOT NULL REFERENCES anchor.anchor_flight(flight_id),
    flight_slot text NOT NULL CHECK (length(btrim(flight_slot)) > 0),
    valid_from date NOT NULL CHECK (isfinite(valid_from)),
    valid_to date,
    CHECK (valid_to IS NULL OR (isfinite(valid_to) AND valid_to >= valid_from)),
    UNIQUE (booking_id, flight_slot, valid_from),
    EXCLUDE USING gist (booking_id WITH =, flight_slot WITH =, daterange(valid_from, valid_to, '[]') WITH &&)
);

CREATE TABLE IF NOT EXISTS anchor.tie_booking_visa (
    tie_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    booking_id bigint NOT NULL REFERENCES anchor.anchor_booking(booking_id),
    visa_id bigint NOT NULL REFERENCES anchor.anchor_visa(visa_id),
    visa_slot text NOT NULL CHECK (length(btrim(visa_slot)) > 0),
    valid_from date NOT NULL CHECK (isfinite(valid_from)),
    valid_to date,
    CHECK (valid_to IS NULL OR (isfinite(valid_to) AND valid_to >= valid_from)),
    UNIQUE (booking_id, visa_slot, valid_from),
    EXCLUDE USING gist (booking_id WITH =, visa_slot WITH =, daterange(valid_from, valid_to, '[]') WITH &&)
);

-- Свойства отношений историзируются по одному в отдельных таблицах.

CREATE TABLE IF NOT EXISTS anchor.attribute_tour_hotel_checkin (
    tie_id bigint NOT NULL REFERENCES anchor.tie_tour_hotel(tie_id),
    value date NOT NULL CHECK (isfinite(value)),
    valid_from date NOT NULL CHECK (isfinite(valid_from)),
    valid_to date,
    CHECK (valid_to IS NULL OR (isfinite(valid_to) AND valid_to >= valid_from)),
    PRIMARY KEY (tie_id, valid_from),
    EXCLUDE USING gist (tie_id WITH =, daterange(valid_from, valid_to, '[]') WITH &&)
);

CREATE TABLE IF NOT EXISTS anchor.attribute_tour_hotel_checkout (
    tie_id bigint NOT NULL REFERENCES anchor.tie_tour_hotel(tie_id),
    value date NOT NULL CHECK (isfinite(value)),
    valid_from date NOT NULL CHECK (isfinite(valid_from)),
    valid_to date,
    CHECK (valid_to IS NULL OR (isfinite(valid_to) AND valid_to >= valid_from)),
    PRIMARY KEY (tie_id, valid_from),
    EXCLUDE USING gist (tie_id WITH =, daterange(valid_from, valid_to, '[]') WITH &&)
);

CREATE TABLE IF NOT EXISTS anchor.attribute_tour_flight_class (
    tie_id bigint NOT NULL REFERENCES anchor.tie_tour_flight(tie_id),
    value smallint NOT NULL REFERENCES anchor.knot_flight_class(flight_class_id),
    valid_from date NOT NULL CHECK (isfinite(valid_from)),
    valid_to date,
    CHECK (valid_to IS NULL OR (isfinite(valid_to) AND valid_to >= valid_from)),
    PRIMARY KEY (tie_id, valid_from),
    EXCLUDE USING gist (tie_id WITH =, daterange(valid_from, valid_to, '[]') WITH &&)
);

CREATE TABLE IF NOT EXISTS anchor.attribute_tour_flight_price (
    tie_id bigint NOT NULL REFERENCES anchor.tie_tour_flight(tie_id),
    value numeric(14,2) NOT NULL CHECK (value >= 0 AND value <> 'NaN'::numeric),
    valid_from date NOT NULL CHECK (isfinite(valid_from)),
    valid_to date,
    CHECK (valid_to IS NULL OR (isfinite(valid_to) AND valid_to >= valid_from)),
    PRIMARY KEY (tie_id, valid_from),
    EXCLUDE USING gist (tie_id WITH =, daterange(valid_from, valid_to, '[]') WITH &&)
);

CREATE TABLE IF NOT EXISTS anchor.attribute_booking_flight_seat (
    tie_id bigint NOT NULL REFERENCES anchor.tie_booking_flight(tie_id),
    value text NOT NULL CHECK (length(btrim(value)) > 0),
    valid_from date NOT NULL CHECK (isfinite(valid_from)),
    valid_to date,
    CHECK (valid_to IS NULL OR (isfinite(valid_to) AND valid_to >= valid_from)),
    PRIMARY KEY (tie_id, valid_from),
    EXCLUDE USING gist (tie_id WITH =, daterange(valid_from, valid_to, '[]') WITH &&)
);

-- false означает использование готовой визы без повторного начисления стоимости оформления.
CREATE TABLE IF NOT EXISTS anchor.attribute_booking_visa_requires_processing (
    tie_id bigint NOT NULL REFERENCES anchor.tie_booking_visa(tie_id),
    value boolean NOT NULL,
    valid_from date NOT NULL CHECK (isfinite(valid_from)),
    valid_to date,
    CHECK (valid_to IS NULL OR (isfinite(valid_to) AND valid_to >= valid_from)),
    PRIMARY KEY (tie_id, valid_from),
    EXCLUDE USING gist (tie_id WITH =, daterange(valid_from, valid_to, '[]') WITH &&)
);

-- Отложенная проверка позволяет закрыть связь и все её свойства в одной транзакции.
CREATE OR REPLACE FUNCTION anchor.check_tie_property_interval()
RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
    invalid boolean;
BEGIN
    -- Отложенная проверка перечитывает итоговую строку: в транзакции она могла измениться повторно.
    EXECUTE format(
        'SELECT EXISTS (
            SELECT 1 FROM %I.%I a
            JOIN anchor.%I t ON t.tie_id = a.tie_id
            WHERE a.tie_id = $1 AND a.valid_from = $2
              AND NOT (daterange(a.valid_from, a.valid_to, ''[]'')
                       <@ daterange(t.valid_from, t.valid_to, ''[]''))
        )', TG_TABLE_SCHEMA, TG_TABLE_NAME, TG_ARGV[0])
    INTO invalid USING NEW.tie_id, NEW.valid_from;
    IF invalid THEN
        RAISE EXCEPTION 'Интервал свойства % выходит за интервал связи: %', TG_TABLE_NAME, NEW.tie_id
            USING ERRCODE = '23514';
    END IF;
    RETURN NULL;
END;
$$;

CREATE OR REPLACE FUNCTION anchor.check_tie_children_intervals()
RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
    child_table text;
    invalid boolean;
BEGIN
    -- Проверяем и обратное изменение: сокращение интервала связи не должно оставить свойства за его границей.
    FOREACH child_table IN ARRAY TG_ARGV LOOP
        EXECUTE format(
            'SELECT EXISTS (
                SELECT 1 FROM anchor.%I a
                JOIN %I.%I t ON t.tie_id = a.tie_id
                WHERE t.tie_id = $1
                  AND NOT (daterange(a.valid_from, a.valid_to, ''[]'')
                           <@ daterange(t.valid_from, t.valid_to, ''[]''))
            )', child_table, TG_TABLE_SCHEMA, TG_TABLE_NAME)
        INTO invalid USING NEW.tie_id;
        IF invalid THEN
            RAISE EXCEPTION 'При изменении связи % свойство % выходит за её интервал: %',
                TG_TABLE_NAME, child_table, NEW.tie_id USING ERRCODE = '23514';
        END IF;
    END LOOP;
    RETURN NULL;
END;
$$;

DROP TRIGGER IF EXISTS check_parent_interval ON anchor.attribute_tour_hotel_checkin;
CREATE CONSTRAINT TRIGGER check_parent_interval
AFTER INSERT OR UPDATE ON anchor.attribute_tour_hotel_checkin
DEFERRABLE INITIALLY DEFERRED FOR EACH ROW
EXECUTE FUNCTION anchor.check_tie_property_interval('tie_tour_hotel');

DROP TRIGGER IF EXISTS check_parent_interval ON anchor.attribute_tour_hotel_checkout;
CREATE CONSTRAINT TRIGGER check_parent_interval
AFTER INSERT OR UPDATE ON anchor.attribute_tour_hotel_checkout
DEFERRABLE INITIALLY DEFERRED FOR EACH ROW
EXECUTE FUNCTION anchor.check_tie_property_interval('tie_tour_hotel');

DROP TRIGGER IF EXISTS check_parent_interval ON anchor.attribute_tour_flight_class;
CREATE CONSTRAINT TRIGGER check_parent_interval
AFTER INSERT OR UPDATE ON anchor.attribute_tour_flight_class
DEFERRABLE INITIALLY DEFERRED FOR EACH ROW
EXECUTE FUNCTION anchor.check_tie_property_interval('tie_tour_flight');

DROP TRIGGER IF EXISTS check_parent_interval ON anchor.attribute_tour_flight_price;
CREATE CONSTRAINT TRIGGER check_parent_interval
AFTER INSERT OR UPDATE ON anchor.attribute_tour_flight_price
DEFERRABLE INITIALLY DEFERRED FOR EACH ROW
EXECUTE FUNCTION anchor.check_tie_property_interval('tie_tour_flight');

DROP TRIGGER IF EXISTS check_parent_interval ON anchor.attribute_booking_flight_seat;
CREATE CONSTRAINT TRIGGER check_parent_interval
AFTER INSERT OR UPDATE ON anchor.attribute_booking_flight_seat
DEFERRABLE INITIALLY DEFERRED FOR EACH ROW
EXECUTE FUNCTION anchor.check_tie_property_interval('tie_booking_flight');

DROP TRIGGER IF EXISTS check_parent_interval ON anchor.attribute_booking_visa_requires_processing;
CREATE CONSTRAINT TRIGGER check_parent_interval
AFTER INSERT OR UPDATE ON anchor.attribute_booking_visa_requires_processing
DEFERRABLE INITIALLY DEFERRED FOR EACH ROW
EXECUTE FUNCTION anchor.check_tie_property_interval('tie_booking_visa');

DROP TRIGGER IF EXISTS check_properties_intervals ON anchor.tie_tour_hotel;
CREATE CONSTRAINT TRIGGER check_properties_intervals
AFTER UPDATE ON anchor.tie_tour_hotel
DEFERRABLE INITIALLY DEFERRED FOR EACH ROW
EXECUTE FUNCTION anchor.check_tie_children_intervals('attribute_tour_hotel_checkin', 'attribute_tour_hotel_checkout');

DROP TRIGGER IF EXISTS check_properties_intervals ON anchor.tie_tour_flight;
CREATE CONSTRAINT TRIGGER check_properties_intervals
AFTER UPDATE ON anchor.tie_tour_flight
DEFERRABLE INITIALLY DEFERRED FOR EACH ROW
EXECUTE FUNCTION anchor.check_tie_children_intervals('attribute_tour_flight_class', 'attribute_tour_flight_price');

DROP TRIGGER IF EXISTS check_properties_intervals ON anchor.tie_booking_flight;
CREATE CONSTRAINT TRIGGER check_properties_intervals
AFTER UPDATE ON anchor.tie_booking_flight
DEFERRABLE INITIALLY DEFERRED FOR EACH ROW
EXECUTE FUNCTION anchor.check_tie_children_intervals('attribute_booking_flight_seat');

DROP TRIGGER IF EXISTS check_properties_intervals ON anchor.tie_booking_visa;
CREATE CONSTRAINT TRIGGER check_properties_intervals
AFTER UPDATE ON anchor.tie_booking_visa
DEFERRABLE INITIALLY DEFERRED FOR EACH ROW
EXECUTE FUNCTION anchor.check_tie_children_intervals('attribute_booking_visa_requires_processing');
