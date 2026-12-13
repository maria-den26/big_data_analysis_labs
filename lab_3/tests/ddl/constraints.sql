-- Проверки DDL выполняются в изолированной пустой базе после database/install.sql.
-- Все тестовые данные откатываются; это проверки ограничений, а не будущего ETL.
-- ROLLBACK удаляет тестовые строки, но не возвращает назад последовательности идентификаторов.
\set ON_ERROR_STOP on
\set QUIET 1
BEGIN;
CREATE TEMP TABLE ddl_test_results (name text PRIMARY KEY, result text NOT NULL);

-- Проверка считается успешной только при ожидаемой ошибке, а не при любом исключении.
CREATE PROCEDURE pg_temp.expect_rejection(test_name text, statement text, expected_states text)
LANGUAGE plpgsql AS $$
DECLARE
    rejected boolean := false;
    actual_state text;
BEGIN
    BEGIN
        EXECUTE statement;
        SET CONSTRAINTS ALL IMMEDIATE;
    EXCEPTION WHEN OTHERS THEN
        GET STACKED DIAGNOSTICS actual_state = RETURNED_SQLSTATE;
        IF NOT actual_state = ANY(string_to_array(expected_states, ',')) THEN
            RAISE EXCEPTION 'Проверка %: ожидалось %, получено %: %',
                test_name, expected_states, actual_state, SQLERRM;
        END IF;
        rejected := true;
    END;
    IF NOT rejected THEN
        RAISE EXCEPTION 'Проверка %: недопустимая операция не отклонена', test_name;
    END IF;
    INSERT INTO ddl_test_results VALUES (test_name, 'пройдено');
END;
$$;

DO $$
BEGIN
    IF (SELECT count(*) FROM information_schema.tables
        WHERE table_schema = 'anchor' AND table_type = 'BASE TABLE') <> 48 THEN
        RAISE EXCEPTION 'Ожидалось 48 таблиц якорной модели';
    END IF;
    IF (SELECT count(*) FROM information_schema.tables
        WHERE table_schema = 'staging' AND table_type = 'BASE TABLE') <> 14 THEN
        RAISE EXCEPTION 'Ожидалось 14 таблиц staging';
    END IF;
    IF (SELECT count(*) FROM information_schema.tables
        WHERE table_schema = 'audit' AND table_type = 'BASE TABLE') <> 3 THEN
        RAISE EXCEPTION 'Ожидалось 3 таблицы аудита';
    END IF;
    INSERT INTO ddl_test_results VALUES ('Состав схем: 48 + 14 + 3 таблицы', 'пройдено');
END;
$$;

INSERT INTO anchor.knot_country (country_id, code, name) VALUES (1, 'test', 'Тестовое значение');
INSERT INTO anchor.knot_visa_type (visa_type_id, code, name) VALUES (1, 'test', 'Тестовое значение');
INSERT INTO anchor.knot_visa_status (visa_status_id, code, name) VALUES (1, 'test', 'Тестовое значение');
INSERT INTO anchor.knot_flight_class (flight_class_id, code, name) VALUES (1, 'test', 'Тестовое значение');
INSERT INTO anchor.knot_booking_status (booking_status_id, code, name) VALUES (1, 'test', 'Тестовое значение');
INSERT INTO anchor.knot_airline (airline_id, code, name) VALUES (1, 'test', 'Тестовое значение');
INSERT INTO anchor.anchor_customer (customer_id, customer_bk) OVERRIDING SYSTEM VALUE VALUES (1, 'TEST-customer');
CALL pg_temp.expect_rejection('Дубль бизнес-ключа customer', $$INSERT INTO anchor.anchor_customer (customer_id, customer_bk) OVERRIDING SYSTEM VALUE VALUES (2, 'TEST-customer')$$, '23505');
INSERT INTO anchor.anchor_tour (tour_id, tour_bk) OVERRIDING SYSTEM VALUE VALUES (1, 'TEST-tour');
CALL pg_temp.expect_rejection('Дубль бизнес-ключа tour', $$INSERT INTO anchor.anchor_tour (tour_id, tour_bk) OVERRIDING SYSTEM VALUE VALUES (2, 'TEST-tour')$$, '23505');
INSERT INTO anchor.anchor_hotel (hotel_id, hotel_bk) OVERRIDING SYSTEM VALUE VALUES (1, 'TEST-hotel');
CALL pg_temp.expect_rejection('Дубль бизнес-ключа hotel', $$INSERT INTO anchor.anchor_hotel (hotel_id, hotel_bk) OVERRIDING SYSTEM VALUE VALUES (2, 'TEST-hotel')$$, '23505');
INSERT INTO anchor.anchor_flight (flight_id, flight_bk) OVERRIDING SYSTEM VALUE VALUES (1, 'TEST-flight');
CALL pg_temp.expect_rejection('Дубль бизнес-ключа flight', $$INSERT INTO anchor.anchor_flight (flight_id, flight_bk) OVERRIDING SYSTEM VALUE VALUES (2, 'TEST-flight')$$, '23505');
INSERT INTO anchor.anchor_visa (visa_id, visa_bk) OVERRIDING SYSTEM VALUE VALUES (1, 'TEST-visa');
CALL pg_temp.expect_rejection('Дубль бизнес-ключа visa', $$INSERT INTO anchor.anchor_visa (visa_id, visa_bk) OVERRIDING SYSTEM VALUE VALUES (2, 'TEST-visa')$$, '23505');
INSERT INTO anchor.anchor_booking (booking_id, booking_bk) OVERRIDING SYSTEM VALUE VALUES (1, 'TEST-booking');
CALL pg_temp.expect_rejection('Дубль бизнес-ключа booking', $$INSERT INTO anchor.anchor_booking (booking_id, booking_bk) OVERRIDING SYSTEM VALUE VALUES (2, 'TEST-booking')$$, '23505');
INSERT INTO anchor.tie_customer_booking (booking_id, customer_id, valid_from, valid_to) VALUES (1, 1, '2026-01-01', '2026-01-31');
CALL pg_temp.expect_rejection('Пересечение связи customer_booking', $$INSERT INTO anchor.tie_customer_booking (booking_id, customer_id, valid_from, valid_to) VALUES (1, 1, '2026-01-15', '2026-02-15')$$, '23P01');
CALL pg_temp.expect_rejection('Чужой ключ связи customer_booking', $$INSERT INTO anchor.tie_customer_booking (booking_id, customer_id, valid_from, valid_to) VALUES (1, -999, '2025-01-01', '2025-01-31')$$, '23503');
INSERT INTO anchor.tie_customer_booking (booking_id, customer_id, valid_from, valid_to) VALUES (1, 1, '2026-02-01', NULL);
INSERT INTO ddl_test_results VALUES ('Смежные версии связи customer_booking', 'пройдено');
CALL pg_temp.expect_rejection('Вторая открытая связь customer_booking', $$INSERT INTO anchor.tie_customer_booking (booking_id, customer_id, valid_from, valid_to) VALUES (1, 1, '2026-03-01', NULL)$$, '23P01,23505');
CALL pg_temp.expect_rejection('Обратный интервал связи customer_booking', $$INSERT INTO anchor.tie_customer_booking (booking_id, customer_id, valid_from, valid_to) VALUES (1, 1, '2025-02-01', '2025-01-31')$$, '23514');
INSERT INTO anchor.tie_tour_booking (booking_id, tour_id, valid_from, valid_to) VALUES (1, 1, '2026-01-01', '2026-01-31');
CALL pg_temp.expect_rejection('Пересечение связи tour_booking', $$INSERT INTO anchor.tie_tour_booking (booking_id, tour_id, valid_from, valid_to) VALUES (1, 1, '2026-01-15', '2026-02-15')$$, '23P01');
CALL pg_temp.expect_rejection('Чужой ключ связи tour_booking', $$INSERT INTO anchor.tie_tour_booking (booking_id, tour_id, valid_from, valid_to) VALUES (1, -999, '2025-01-01', '2025-01-31')$$, '23503');
INSERT INTO anchor.tie_tour_booking (booking_id, tour_id, valid_from, valid_to) VALUES (1, 1, '2026-02-01', NULL);
INSERT INTO ddl_test_results VALUES ('Смежные версии связи tour_booking', 'пройдено');
CALL pg_temp.expect_rejection('Вторая открытая связь tour_booking', $$INSERT INTO anchor.tie_tour_booking (booking_id, tour_id, valid_from, valid_to) VALUES (1, 1, '2026-03-01', NULL)$$, '23P01,23505');
CALL pg_temp.expect_rejection('Обратный интервал связи tour_booking', $$INSERT INTO anchor.tie_tour_booking (booking_id, tour_id, valid_from, valid_to) VALUES (1, 1, '2025-02-01', '2025-01-31')$$, '23514');
INSERT INTO anchor.tie_customer_visa (visa_id, customer_id, valid_from, valid_to) VALUES (1, 1, '2026-01-01', '2026-01-31');
CALL pg_temp.expect_rejection('Пересечение связи customer_visa', $$INSERT INTO anchor.tie_customer_visa (visa_id, customer_id, valid_from, valid_to) VALUES (1, 1, '2026-01-15', '2026-02-15')$$, '23P01');
CALL pg_temp.expect_rejection('Чужой ключ связи customer_visa', $$INSERT INTO anchor.tie_customer_visa (visa_id, customer_id, valid_from, valid_to) VALUES (1, -999, '2025-01-01', '2025-01-31')$$, '23503');
INSERT INTO anchor.tie_customer_visa (visa_id, customer_id, valid_from, valid_to) VALUES (1, 1, '2026-02-01', NULL);
INSERT INTO ddl_test_results VALUES ('Смежные версии связи customer_visa', 'пройдено');
CALL pg_temp.expect_rejection('Вторая открытая связь customer_visa', $$INSERT INTO anchor.tie_customer_visa (visa_id, customer_id, valid_from, valid_to) VALUES (1, 1, '2026-03-01', NULL)$$, '23P01,23505');
CALL pg_temp.expect_rejection('Обратный интервал связи customer_visa', $$INSERT INTO anchor.tie_customer_visa (visa_id, customer_id, valid_from, valid_to) VALUES (1, 1, '2025-02-01', '2025-01-31')$$, '23514');
INSERT INTO anchor.tie_tour_hotel (tour_id, hotel_id, hotel_slot, valid_from, valid_to) VALUES (1, 1, 'test-slot', '2026-01-01', '2026-01-31');
CALL pg_temp.expect_rejection('Пересечение связи tour_hotel', $$INSERT INTO anchor.tie_tour_hotel (tour_id, hotel_id, hotel_slot, valid_from, valid_to) VALUES (1, 1, 'test-slot', '2026-01-15', '2026-02-15')$$, '23P01');
CALL pg_temp.expect_rejection('Чужой ключ связи tour_hotel', $$INSERT INTO anchor.tie_tour_hotel (tour_id, hotel_id, hotel_slot, valid_from, valid_to) VALUES (1, -999, 'other-slot', '2025-01-01', '2025-01-31')$$, '23503');
INSERT INTO anchor.tie_tour_hotel (tour_id, hotel_id, hotel_slot, valid_from, valid_to) VALUES (1, 1, 'test-slot', '2026-02-01', NULL);
INSERT INTO ddl_test_results VALUES ('Смежные версии связи tour_hotel', 'пройдено');
CALL pg_temp.expect_rejection('Вторая открытая связь tour_hotel', $$INSERT INTO anchor.tie_tour_hotel (tour_id, hotel_id, hotel_slot, valid_from, valid_to) VALUES (1, 1, 'test-slot', '2026-03-01', NULL)$$, '23P01,23505');
CALL pg_temp.expect_rejection('Обратный интервал связи tour_hotel', $$INSERT INTO anchor.tie_tour_hotel (tour_id, hotel_id, hotel_slot, valid_from, valid_to) VALUES (1, 1, 'test-slot', '2025-02-01', '2025-01-31')$$, '23514');
INSERT INTO anchor.tie_tour_flight (tour_id, flight_id, flight_slot, valid_from, valid_to) VALUES (1, 1, 'test-slot', '2026-01-01', '2026-01-31');
CALL pg_temp.expect_rejection('Пересечение связи tour_flight', $$INSERT INTO anchor.tie_tour_flight (tour_id, flight_id, flight_slot, valid_from, valid_to) VALUES (1, 1, 'test-slot', '2026-01-15', '2026-02-15')$$, '23P01');
CALL pg_temp.expect_rejection('Чужой ключ связи tour_flight', $$INSERT INTO anchor.tie_tour_flight (tour_id, flight_id, flight_slot, valid_from, valid_to) VALUES (1, -999, 'other-slot', '2025-01-01', '2025-01-31')$$, '23503');
INSERT INTO anchor.tie_tour_flight (tour_id, flight_id, flight_slot, valid_from, valid_to) VALUES (1, 1, 'test-slot', '2026-02-01', NULL);
INSERT INTO ddl_test_results VALUES ('Смежные версии связи tour_flight', 'пройдено');
CALL pg_temp.expect_rejection('Вторая открытая связь tour_flight', $$INSERT INTO anchor.tie_tour_flight (tour_id, flight_id, flight_slot, valid_from, valid_to) VALUES (1, 1, 'test-slot', '2026-03-01', NULL)$$, '23P01,23505');
CALL pg_temp.expect_rejection('Обратный интервал связи tour_flight', $$INSERT INTO anchor.tie_tour_flight (tour_id, flight_id, flight_slot, valid_from, valid_to) VALUES (1, 1, 'test-slot', '2025-02-01', '2025-01-31')$$, '23514');
INSERT INTO anchor.tie_booking_flight (booking_id, flight_id, flight_slot, valid_from, valid_to) VALUES (1, 1, 'test-slot', '2026-01-01', '2026-01-31');
CALL pg_temp.expect_rejection('Пересечение связи booking_flight', $$INSERT INTO anchor.tie_booking_flight (booking_id, flight_id, flight_slot, valid_from, valid_to) VALUES (1, 1, 'test-slot', '2026-01-15', '2026-02-15')$$, '23P01');
CALL pg_temp.expect_rejection('Чужой ключ связи booking_flight', $$INSERT INTO anchor.tie_booking_flight (booking_id, flight_id, flight_slot, valid_from, valid_to) VALUES (1, -999, 'other-slot', '2025-01-01', '2025-01-31')$$, '23503');
INSERT INTO anchor.tie_booking_flight (booking_id, flight_id, flight_slot, valid_from, valid_to) VALUES (1, 1, 'test-slot', '2026-02-01', NULL);
INSERT INTO ddl_test_results VALUES ('Смежные версии связи booking_flight', 'пройдено');
CALL pg_temp.expect_rejection('Вторая открытая связь booking_flight', $$INSERT INTO anchor.tie_booking_flight (booking_id, flight_id, flight_slot, valid_from, valid_to) VALUES (1, 1, 'test-slot', '2026-03-01', NULL)$$, '23P01,23505');
CALL pg_temp.expect_rejection('Обратный интервал связи booking_flight', $$INSERT INTO anchor.tie_booking_flight (booking_id, flight_id, flight_slot, valid_from, valid_to) VALUES (1, 1, 'test-slot', '2025-02-01', '2025-01-31')$$, '23514');
INSERT INTO anchor.tie_booking_visa (booking_id, visa_id, visa_slot, valid_from, valid_to) VALUES (1, 1, 'test-slot', '2026-01-01', '2026-01-31');
CALL pg_temp.expect_rejection('Пересечение связи booking_visa', $$INSERT INTO anchor.tie_booking_visa (booking_id, visa_id, visa_slot, valid_from, valid_to) VALUES (1, 1, 'test-slot', '2026-01-15', '2026-02-15')$$, '23P01');
CALL pg_temp.expect_rejection('Чужой ключ связи booking_visa', $$INSERT INTO anchor.tie_booking_visa (booking_id, visa_id, visa_slot, valid_from, valid_to) VALUES (1, -999, 'other-slot', '2025-01-01', '2025-01-31')$$, '23503');
INSERT INTO anchor.tie_booking_visa (booking_id, visa_id, visa_slot, valid_from, valid_to) VALUES (1, 1, 'test-slot', '2026-02-01', NULL);
INSERT INTO ddl_test_results VALUES ('Смежные версии связи booking_visa', 'пройдено');
CALL pg_temp.expect_rejection('Вторая открытая связь booking_visa', $$INSERT INTO anchor.tie_booking_visa (booking_id, visa_id, visa_slot, valid_from, valid_to) VALUES (1, 1, 'test-slot', '2026-03-01', NULL)$$, '23P01,23505');
CALL pg_temp.expect_rejection('Обратный интервал связи booking_visa', $$INSERT INTO anchor.tie_booking_visa (booking_id, visa_id, visa_slot, valid_from, valid_to) VALUES (1, 1, 'test-slot', '2025-02-01', '2025-01-31')$$, '23514');

SET CONSTRAINTS ALL IMMEDIATE;

INSERT INTO anchor.attribute_customer_full_name (customer_id, value, valid_from, valid_to) VALUES (1, 'Тестовое значение', '2026-02-01', '2026-02-28');
CALL pg_temp.expect_rejection('Пересечение attribute_customer_full_name', $$INSERT INTO anchor.attribute_customer_full_name (customer_id, value, valid_from, valid_to) VALUES (1, 'Тестовое значение', '2026-02-28', '2026-03-15')$$, '23P01');
INSERT INTO anchor.attribute_customer_full_name (customer_id, value, valid_from, valid_to) VALUES (1, 'Тестовое значение', '2026-03-01', NULL);
INSERT INTO ddl_test_results VALUES ('Смежные версии attribute_customer_full_name', 'пройдено');
CALL pg_temp.expect_rejection('Вторая открытая версия attribute_customer_full_name', $$INSERT INTO anchor.attribute_customer_full_name (customer_id, value, valid_from, valid_to) VALUES (1, 'Тестовое значение', '2026-04-01', NULL)$$, '23P01,23505');
CALL pg_temp.expect_rejection('Обратный интервал attribute_customer_full_name', $$INSERT INTO anchor.attribute_customer_full_name (customer_id, value, valid_from, valid_to) VALUES (1, 'Тестовое значение', '2025-02-01', '2025-01-31')$$, '23514');
CALL pg_temp.expect_rejection('Чужой ключ attribute_customer_full_name', $$INSERT INTO anchor.attribute_customer_full_name (customer_id, value, valid_from, valid_to) VALUES (-999, 'Тестовое значение', '2026-01-01', NULL)$$, '23503');

INSERT INTO anchor.attribute_customer_passport (customer_id, value, valid_from, valid_to) VALUES (1, 'Тестовое значение', '2026-02-01', '2026-02-28');
CALL pg_temp.expect_rejection('Пересечение attribute_customer_passport', $$INSERT INTO anchor.attribute_customer_passport (customer_id, value, valid_from, valid_to) VALUES (1, 'Тестовое значение', '2026-02-28', '2026-03-15')$$, '23P01');
INSERT INTO anchor.attribute_customer_passport (customer_id, value, valid_from, valid_to) VALUES (1, 'Тестовое значение', '2026-03-01', NULL);
INSERT INTO ddl_test_results VALUES ('Смежные версии attribute_customer_passport', 'пройдено');
CALL pg_temp.expect_rejection('Вторая открытая версия attribute_customer_passport', $$INSERT INTO anchor.attribute_customer_passport (customer_id, value, valid_from, valid_to) VALUES (1, 'Тестовое значение', '2026-04-01', NULL)$$, '23P01,23505');
CALL pg_temp.expect_rejection('Обратный интервал attribute_customer_passport', $$INSERT INTO anchor.attribute_customer_passport (customer_id, value, valid_from, valid_to) VALUES (1, 'Тестовое значение', '2025-02-01', '2025-01-31')$$, '23514');
CALL pg_temp.expect_rejection('Чужой ключ attribute_customer_passport', $$INSERT INTO anchor.attribute_customer_passport (customer_id, value, valid_from, valid_to) VALUES (-999, 'Тестовое значение', '2026-01-01', NULL)$$, '23503');

INSERT INTO anchor.attribute_tour_name (tour_id, value, valid_from, valid_to) VALUES (1, 'Тестовое значение', '2026-02-01', '2026-02-28');
CALL pg_temp.expect_rejection('Пересечение attribute_tour_name', $$INSERT INTO anchor.attribute_tour_name (tour_id, value, valid_from, valid_to) VALUES (1, 'Тестовое значение', '2026-02-28', '2026-03-15')$$, '23P01');
INSERT INTO anchor.attribute_tour_name (tour_id, value, valid_from, valid_to) VALUES (1, 'Тестовое значение', '2026-03-01', NULL);
INSERT INTO ddl_test_results VALUES ('Смежные версии attribute_tour_name', 'пройдено');
CALL pg_temp.expect_rejection('Вторая открытая версия attribute_tour_name', $$INSERT INTO anchor.attribute_tour_name (tour_id, value, valid_from, valid_to) VALUES (1, 'Тестовое значение', '2026-04-01', NULL)$$, '23P01,23505');
CALL pg_temp.expect_rejection('Обратный интервал attribute_tour_name', $$INSERT INTO anchor.attribute_tour_name (tour_id, value, valid_from, valid_to) VALUES (1, 'Тестовое значение', '2025-02-01', '2025-01-31')$$, '23514');
CALL pg_temp.expect_rejection('Чужой ключ attribute_tour_name', $$INSERT INTO anchor.attribute_tour_name (tour_id, value, valid_from, valid_to) VALUES (-999, 'Тестовое значение', '2026-01-01', NULL)$$, '23503');

INSERT INTO anchor.attribute_tour_start_date (tour_id, value, valid_from, valid_to) VALUES (1, '2026-06-01', '2026-02-01', '2026-02-28');
CALL pg_temp.expect_rejection('Пересечение attribute_tour_start_date', $$INSERT INTO anchor.attribute_tour_start_date (tour_id, value, valid_from, valid_to) VALUES (1, '2026-06-01', '2026-02-28', '2026-03-15')$$, '23P01');
INSERT INTO anchor.attribute_tour_start_date (tour_id, value, valid_from, valid_to) VALUES (1, '2026-06-01', '2026-03-01', NULL);
INSERT INTO ddl_test_results VALUES ('Смежные версии attribute_tour_start_date', 'пройдено');
CALL pg_temp.expect_rejection('Вторая открытая версия attribute_tour_start_date', $$INSERT INTO anchor.attribute_tour_start_date (tour_id, value, valid_from, valid_to) VALUES (1, '2026-06-01', '2026-04-01', NULL)$$, '23P01,23505');
CALL pg_temp.expect_rejection('Обратный интервал attribute_tour_start_date', $$INSERT INTO anchor.attribute_tour_start_date (tour_id, value, valid_from, valid_to) VALUES (1, '2026-06-01', '2025-02-01', '2025-01-31')$$, '23514');
CALL pg_temp.expect_rejection('Чужой ключ attribute_tour_start_date', $$INSERT INTO anchor.attribute_tour_start_date (tour_id, value, valid_from, valid_to) VALUES (-999, '2026-06-01', '2026-01-01', NULL)$$, '23503');

INSERT INTO anchor.attribute_tour_end_date (tour_id, value, valid_from, valid_to) VALUES (1, '2026-06-01', '2026-02-01', '2026-02-28');
CALL pg_temp.expect_rejection('Пересечение attribute_tour_end_date', $$INSERT INTO anchor.attribute_tour_end_date (tour_id, value, valid_from, valid_to) VALUES (1, '2026-06-01', '2026-02-28', '2026-03-15')$$, '23P01');
INSERT INTO anchor.attribute_tour_end_date (tour_id, value, valid_from, valid_to) VALUES (1, '2026-06-01', '2026-03-01', NULL);
INSERT INTO ddl_test_results VALUES ('Смежные версии attribute_tour_end_date', 'пройдено');
CALL pg_temp.expect_rejection('Вторая открытая версия attribute_tour_end_date', $$INSERT INTO anchor.attribute_tour_end_date (tour_id, value, valid_from, valid_to) VALUES (1, '2026-06-01', '2026-04-01', NULL)$$, '23P01,23505');
CALL pg_temp.expect_rejection('Обратный интервал attribute_tour_end_date', $$INSERT INTO anchor.attribute_tour_end_date (tour_id, value, valid_from, valid_to) VALUES (1, '2026-06-01', '2025-02-01', '2025-01-31')$$, '23514');
CALL pg_temp.expect_rejection('Чужой ключ attribute_tour_end_date', $$INSERT INTO anchor.attribute_tour_end_date (tour_id, value, valid_from, valid_to) VALUES (-999, '2026-06-01', '2026-01-01', NULL)$$, '23503');

INSERT INTO anchor.attribute_tour_destination (tour_id, value, valid_from, valid_to) VALUES (1, 1, '2026-02-01', '2026-02-28');
CALL pg_temp.expect_rejection('Пересечение attribute_tour_destination', $$INSERT INTO anchor.attribute_tour_destination (tour_id, value, valid_from, valid_to) VALUES (1, 1, '2026-02-28', '2026-03-15')$$, '23P01');
INSERT INTO anchor.attribute_tour_destination (tour_id, value, valid_from, valid_to) VALUES (1, 1, '2026-03-01', NULL);
INSERT INTO ddl_test_results VALUES ('Смежные версии attribute_tour_destination', 'пройдено');
CALL pg_temp.expect_rejection('Вторая открытая версия attribute_tour_destination', $$INSERT INTO anchor.attribute_tour_destination (tour_id, value, valid_from, valid_to) VALUES (1, 1, '2026-04-01', NULL)$$, '23P01,23505');
CALL pg_temp.expect_rejection('Обратный интервал attribute_tour_destination', $$INSERT INTO anchor.attribute_tour_destination (tour_id, value, valid_from, valid_to) VALUES (1, 1, '2025-02-01', '2025-01-31')$$, '23514');
CALL pg_temp.expect_rejection('Чужой ключ attribute_tour_destination', $$INSERT INTO anchor.attribute_tour_destination (tour_id, value, valid_from, valid_to) VALUES (-999, 1, '2026-01-01', NULL)$$, '23503');

INSERT INTO anchor.attribute_hotel_name (hotel_id, value, valid_from, valid_to) VALUES (1, 'Тестовое значение', '2026-02-01', '2026-02-28');
CALL pg_temp.expect_rejection('Пересечение attribute_hotel_name', $$INSERT INTO anchor.attribute_hotel_name (hotel_id, value, valid_from, valid_to) VALUES (1, 'Тестовое значение', '2026-02-28', '2026-03-15')$$, '23P01');
INSERT INTO anchor.attribute_hotel_name (hotel_id, value, valid_from, valid_to) VALUES (1, 'Тестовое значение', '2026-03-01', NULL);
INSERT INTO ddl_test_results VALUES ('Смежные версии attribute_hotel_name', 'пройдено');
CALL pg_temp.expect_rejection('Вторая открытая версия attribute_hotel_name', $$INSERT INTO anchor.attribute_hotel_name (hotel_id, value, valid_from, valid_to) VALUES (1, 'Тестовое значение', '2026-04-01', NULL)$$, '23P01,23505');
CALL pg_temp.expect_rejection('Обратный интервал attribute_hotel_name', $$INSERT INTO anchor.attribute_hotel_name (hotel_id, value, valid_from, valid_to) VALUES (1, 'Тестовое значение', '2025-02-01', '2025-01-31')$$, '23514');
CALL pg_temp.expect_rejection('Чужой ключ attribute_hotel_name', $$INSERT INTO anchor.attribute_hotel_name (hotel_id, value, valid_from, valid_to) VALUES (-999, 'Тестовое значение', '2026-01-01', NULL)$$, '23503');

INSERT INTO anchor.attribute_hotel_address (hotel_id, value, valid_from, valid_to) VALUES (1, 'Тестовое значение', '2026-02-01', '2026-02-28');
CALL pg_temp.expect_rejection('Пересечение attribute_hotel_address', $$INSERT INTO anchor.attribute_hotel_address (hotel_id, value, valid_from, valid_to) VALUES (1, 'Тестовое значение', '2026-02-28', '2026-03-15')$$, '23P01');
INSERT INTO anchor.attribute_hotel_address (hotel_id, value, valid_from, valid_to) VALUES (1, 'Тестовое значение', '2026-03-01', NULL);
INSERT INTO ddl_test_results VALUES ('Смежные версии attribute_hotel_address', 'пройдено');
CALL pg_temp.expect_rejection('Вторая открытая версия attribute_hotel_address', $$INSERT INTO anchor.attribute_hotel_address (hotel_id, value, valid_from, valid_to) VALUES (1, 'Тестовое значение', '2026-04-01', NULL)$$, '23P01,23505');
CALL pg_temp.expect_rejection('Обратный интервал attribute_hotel_address', $$INSERT INTO anchor.attribute_hotel_address (hotel_id, value, valid_from, valid_to) VALUES (1, 'Тестовое значение', '2025-02-01', '2025-01-31')$$, '23514');
CALL pg_temp.expect_rejection('Чужой ключ attribute_hotel_address', $$INSERT INTO anchor.attribute_hotel_address (hotel_id, value, valid_from, valid_to) VALUES (-999, 'Тестовое значение', '2026-01-01', NULL)$$, '23503');

INSERT INTO anchor.attribute_hotel_stars (hotel_id, value, valid_from, valid_to) VALUES (1, 3, '2026-02-01', '2026-02-28');
CALL pg_temp.expect_rejection('Пересечение attribute_hotel_stars', $$INSERT INTO anchor.attribute_hotel_stars (hotel_id, value, valid_from, valid_to) VALUES (1, 3, '2026-02-28', '2026-03-15')$$, '23P01');
INSERT INTO anchor.attribute_hotel_stars (hotel_id, value, valid_from, valid_to) VALUES (1, 3, '2026-03-01', NULL);
INSERT INTO ddl_test_results VALUES ('Смежные версии attribute_hotel_stars', 'пройдено');
CALL pg_temp.expect_rejection('Вторая открытая версия attribute_hotel_stars', $$INSERT INTO anchor.attribute_hotel_stars (hotel_id, value, valid_from, valid_to) VALUES (1, 3, '2026-04-01', NULL)$$, '23P01,23505');
CALL pg_temp.expect_rejection('Обратный интервал attribute_hotel_stars', $$INSERT INTO anchor.attribute_hotel_stars (hotel_id, value, valid_from, valid_to) VALUES (1, 3, '2025-02-01', '2025-01-31')$$, '23514');
CALL pg_temp.expect_rejection('Чужой ключ attribute_hotel_stars', $$INSERT INTO anchor.attribute_hotel_stars (hotel_id, value, valid_from, valid_to) VALUES (-999, 3, '2026-01-01', NULL)$$, '23503');

INSERT INTO anchor.attribute_hotel_price (hotel_id, value, valid_from, valid_to) VALUES (1, 100.00, '2026-02-01', '2026-02-28');
CALL pg_temp.expect_rejection('Пересечение attribute_hotel_price', $$INSERT INTO anchor.attribute_hotel_price (hotel_id, value, valid_from, valid_to) VALUES (1, 100.00, '2026-02-28', '2026-03-15')$$, '23P01');
INSERT INTO anchor.attribute_hotel_price (hotel_id, value, valid_from, valid_to) VALUES (1, 100.00, '2026-03-01', NULL);
INSERT INTO ddl_test_results VALUES ('Смежные версии attribute_hotel_price', 'пройдено');
CALL pg_temp.expect_rejection('Вторая открытая версия attribute_hotel_price', $$INSERT INTO anchor.attribute_hotel_price (hotel_id, value, valid_from, valid_to) VALUES (1, 100.00, '2026-04-01', NULL)$$, '23P01,23505');
CALL pg_temp.expect_rejection('Обратный интервал attribute_hotel_price', $$INSERT INTO anchor.attribute_hotel_price (hotel_id, value, valid_from, valid_to) VALUES (1, 100.00, '2025-02-01', '2025-01-31')$$, '23514');
CALL pg_temp.expect_rejection('Чужой ключ attribute_hotel_price', $$INSERT INTO anchor.attribute_hotel_price (hotel_id, value, valid_from, valid_to) VALUES (-999, 100.00, '2026-01-01', NULL)$$, '23503');

INSERT INTO anchor.attribute_flight_number (flight_id, value, valid_from, valid_to) VALUES (1, 'Тестовое значение', '2026-02-01', '2026-02-28');
CALL pg_temp.expect_rejection('Пересечение attribute_flight_number', $$INSERT INTO anchor.attribute_flight_number (flight_id, value, valid_from, valid_to) VALUES (1, 'Тестовое значение', '2026-02-28', '2026-03-15')$$, '23P01');
INSERT INTO anchor.attribute_flight_number (flight_id, value, valid_from, valid_to) VALUES (1, 'Тестовое значение', '2026-03-01', NULL);
INSERT INTO ddl_test_results VALUES ('Смежные версии attribute_flight_number', 'пройдено');
CALL pg_temp.expect_rejection('Вторая открытая версия attribute_flight_number', $$INSERT INTO anchor.attribute_flight_number (flight_id, value, valid_from, valid_to) VALUES (1, 'Тестовое значение', '2026-04-01', NULL)$$, '23P01,23505');
CALL pg_temp.expect_rejection('Обратный интервал attribute_flight_number', $$INSERT INTO anchor.attribute_flight_number (flight_id, value, valid_from, valid_to) VALUES (1, 'Тестовое значение', '2025-02-01', '2025-01-31')$$, '23514');
CALL pg_temp.expect_rejection('Чужой ключ attribute_flight_number', $$INSERT INTO anchor.attribute_flight_number (flight_id, value, valid_from, valid_to) VALUES (-999, 'Тестовое значение', '2026-01-01', NULL)$$, '23503');

INSERT INTO anchor.attribute_flight_date (flight_id, value, valid_from, valid_to) VALUES (1, '2026-06-01', '2026-02-01', '2026-02-28');
CALL pg_temp.expect_rejection('Пересечение attribute_flight_date', $$INSERT INTO anchor.attribute_flight_date (flight_id, value, valid_from, valid_to) VALUES (1, '2026-06-01', '2026-02-28', '2026-03-15')$$, '23P01');
INSERT INTO anchor.attribute_flight_date (flight_id, value, valid_from, valid_to) VALUES (1, '2026-06-01', '2026-03-01', NULL);
INSERT INTO ddl_test_results VALUES ('Смежные версии attribute_flight_date', 'пройдено');
CALL pg_temp.expect_rejection('Вторая открытая версия attribute_flight_date', $$INSERT INTO anchor.attribute_flight_date (flight_id, value, valid_from, valid_to) VALUES (1, '2026-06-01', '2026-04-01', NULL)$$, '23P01,23505');
CALL pg_temp.expect_rejection('Обратный интервал attribute_flight_date', $$INSERT INTO anchor.attribute_flight_date (flight_id, value, valid_from, valid_to) VALUES (1, '2026-06-01', '2025-02-01', '2025-01-31')$$, '23514');
CALL pg_temp.expect_rejection('Чужой ключ attribute_flight_date', $$INSERT INTO anchor.attribute_flight_date (flight_id, value, valid_from, valid_to) VALUES (-999, '2026-06-01', '2026-01-01', NULL)$$, '23503');

INSERT INTO anchor.attribute_flight_airline (flight_id, value, valid_from, valid_to) VALUES (1, 1, '2026-02-01', '2026-02-28');
CALL pg_temp.expect_rejection('Пересечение attribute_flight_airline', $$INSERT INTO anchor.attribute_flight_airline (flight_id, value, valid_from, valid_to) VALUES (1, 1, '2026-02-28', '2026-03-15')$$, '23P01');
INSERT INTO anchor.attribute_flight_airline (flight_id, value, valid_from, valid_to) VALUES (1, 1, '2026-03-01', NULL);
INSERT INTO ddl_test_results VALUES ('Смежные версии attribute_flight_airline', 'пройдено');
CALL pg_temp.expect_rejection('Вторая открытая версия attribute_flight_airline', $$INSERT INTO anchor.attribute_flight_airline (flight_id, value, valid_from, valid_to) VALUES (1, 1, '2026-04-01', NULL)$$, '23P01,23505');
CALL pg_temp.expect_rejection('Обратный интервал attribute_flight_airline', $$INSERT INTO anchor.attribute_flight_airline (flight_id, value, valid_from, valid_to) VALUES (1, 1, '2025-02-01', '2025-01-31')$$, '23514');
CALL pg_temp.expect_rejection('Чужой ключ attribute_flight_airline', $$INSERT INTO anchor.attribute_flight_airline (flight_id, value, valid_from, valid_to) VALUES (-999, 1, '2026-01-01', NULL)$$, '23503');

INSERT INTO anchor.attribute_visa_country (visa_id, value, valid_from, valid_to) VALUES (1, 1, '2026-02-01', '2026-02-28');
CALL pg_temp.expect_rejection('Пересечение attribute_visa_country', $$INSERT INTO anchor.attribute_visa_country (visa_id, value, valid_from, valid_to) VALUES (1, 1, '2026-02-28', '2026-03-15')$$, '23P01');
INSERT INTO anchor.attribute_visa_country (visa_id, value, valid_from, valid_to) VALUES (1, 1, '2026-03-01', NULL);
INSERT INTO ddl_test_results VALUES ('Смежные версии attribute_visa_country', 'пройдено');
CALL pg_temp.expect_rejection('Вторая открытая версия attribute_visa_country', $$INSERT INTO anchor.attribute_visa_country (visa_id, value, valid_from, valid_to) VALUES (1, 1, '2026-04-01', NULL)$$, '23P01,23505');
CALL pg_temp.expect_rejection('Обратный интервал attribute_visa_country', $$INSERT INTO anchor.attribute_visa_country (visa_id, value, valid_from, valid_to) VALUES (1, 1, '2025-02-01', '2025-01-31')$$, '23514');
CALL pg_temp.expect_rejection('Чужой ключ attribute_visa_country', $$INSERT INTO anchor.attribute_visa_country (visa_id, value, valid_from, valid_to) VALUES (-999, 1, '2026-01-01', NULL)$$, '23503');

INSERT INTO anchor.attribute_visa_type (visa_id, value, valid_from, valid_to) VALUES (1, 1, '2026-02-01', '2026-02-28');
CALL pg_temp.expect_rejection('Пересечение attribute_visa_type', $$INSERT INTO anchor.attribute_visa_type (visa_id, value, valid_from, valid_to) VALUES (1, 1, '2026-02-28', '2026-03-15')$$, '23P01');
INSERT INTO anchor.attribute_visa_type (visa_id, value, valid_from, valid_to) VALUES (1, 1, '2026-03-01', NULL);
INSERT INTO ddl_test_results VALUES ('Смежные версии attribute_visa_type', 'пройдено');
CALL pg_temp.expect_rejection('Вторая открытая версия attribute_visa_type', $$INSERT INTO anchor.attribute_visa_type (visa_id, value, valid_from, valid_to) VALUES (1, 1, '2026-04-01', NULL)$$, '23P01,23505');
CALL pg_temp.expect_rejection('Обратный интервал attribute_visa_type', $$INSERT INTO anchor.attribute_visa_type (visa_id, value, valid_from, valid_to) VALUES (1, 1, '2025-02-01', '2025-01-31')$$, '23514');
CALL pg_temp.expect_rejection('Чужой ключ attribute_visa_type', $$INSERT INTO anchor.attribute_visa_type (visa_id, value, valid_from, valid_to) VALUES (-999, 1, '2026-01-01', NULL)$$, '23503');

INSERT INTO anchor.attribute_visa_issue_date (visa_id, value, valid_from, valid_to) VALUES (1, '2026-06-01', '2026-02-01', '2026-02-28');
CALL pg_temp.expect_rejection('Пересечение attribute_visa_issue_date', $$INSERT INTO anchor.attribute_visa_issue_date (visa_id, value, valid_from, valid_to) VALUES (1, '2026-06-01', '2026-02-28', '2026-03-15')$$, '23P01');
INSERT INTO anchor.attribute_visa_issue_date (visa_id, value, valid_from, valid_to) VALUES (1, '2026-06-01', '2026-03-01', NULL);
INSERT INTO ddl_test_results VALUES ('Смежные версии attribute_visa_issue_date', 'пройдено');
CALL pg_temp.expect_rejection('Вторая открытая версия attribute_visa_issue_date', $$INSERT INTO anchor.attribute_visa_issue_date (visa_id, value, valid_from, valid_to) VALUES (1, '2026-06-01', '2026-04-01', NULL)$$, '23P01,23505');
CALL pg_temp.expect_rejection('Обратный интервал attribute_visa_issue_date', $$INSERT INTO anchor.attribute_visa_issue_date (visa_id, value, valid_from, valid_to) VALUES (1, '2026-06-01', '2025-02-01', '2025-01-31')$$, '23514');
CALL pg_temp.expect_rejection('Чужой ключ attribute_visa_issue_date', $$INSERT INTO anchor.attribute_visa_issue_date (visa_id, value, valid_from, valid_to) VALUES (-999, '2026-06-01', '2026-01-01', NULL)$$, '23503');

INSERT INTO anchor.attribute_visa_expiry_date (visa_id, value, valid_from, valid_to) VALUES (1, '2026-06-01', '2026-02-01', '2026-02-28');
CALL pg_temp.expect_rejection('Пересечение attribute_visa_expiry_date', $$INSERT INTO anchor.attribute_visa_expiry_date (visa_id, value, valid_from, valid_to) VALUES (1, '2026-06-01', '2026-02-28', '2026-03-15')$$, '23P01');
INSERT INTO anchor.attribute_visa_expiry_date (visa_id, value, valid_from, valid_to) VALUES (1, '2026-06-01', '2026-03-01', NULL);
INSERT INTO ddl_test_results VALUES ('Смежные версии attribute_visa_expiry_date', 'пройдено');
CALL pg_temp.expect_rejection('Вторая открытая версия attribute_visa_expiry_date', $$INSERT INTO anchor.attribute_visa_expiry_date (visa_id, value, valid_from, valid_to) VALUES (1, '2026-06-01', '2026-04-01', NULL)$$, '23P01,23505');
CALL pg_temp.expect_rejection('Обратный интервал attribute_visa_expiry_date', $$INSERT INTO anchor.attribute_visa_expiry_date (visa_id, value, valid_from, valid_to) VALUES (1, '2026-06-01', '2025-02-01', '2025-01-31')$$, '23514');
CALL pg_temp.expect_rejection('Чужой ключ attribute_visa_expiry_date', $$INSERT INTO anchor.attribute_visa_expiry_date (visa_id, value, valid_from, valid_to) VALUES (-999, '2026-06-01', '2026-01-01', NULL)$$, '23503');

INSERT INTO anchor.attribute_visa_status (visa_id, value, valid_from, valid_to) VALUES (1, 1, '2026-02-01', '2026-02-28');
CALL pg_temp.expect_rejection('Пересечение attribute_visa_status', $$INSERT INTO anchor.attribute_visa_status (visa_id, value, valid_from, valid_to) VALUES (1, 1, '2026-02-28', '2026-03-15')$$, '23P01');
INSERT INTO anchor.attribute_visa_status (visa_id, value, valid_from, valid_to) VALUES (1, 1, '2026-03-01', NULL);
INSERT INTO ddl_test_results VALUES ('Смежные версии attribute_visa_status', 'пройдено');
CALL pg_temp.expect_rejection('Вторая открытая версия attribute_visa_status', $$INSERT INTO anchor.attribute_visa_status (visa_id, value, valid_from, valid_to) VALUES (1, 1, '2026-04-01', NULL)$$, '23P01,23505');
CALL pg_temp.expect_rejection('Обратный интервал attribute_visa_status', $$INSERT INTO anchor.attribute_visa_status (visa_id, value, valid_from, valid_to) VALUES (1, 1, '2025-02-01', '2025-01-31')$$, '23514');
CALL pg_temp.expect_rejection('Чужой ключ attribute_visa_status', $$INSERT INTO anchor.attribute_visa_status (visa_id, value, valid_from, valid_to) VALUES (-999, 1, '2026-01-01', NULL)$$, '23503');

INSERT INTO anchor.attribute_visa_price (visa_id, value, valid_from, valid_to) VALUES (1, 100.00, '2026-02-01', '2026-02-28');
CALL pg_temp.expect_rejection('Пересечение attribute_visa_price', $$INSERT INTO anchor.attribute_visa_price (visa_id, value, valid_from, valid_to) VALUES (1, 100.00, '2026-02-28', '2026-03-15')$$, '23P01');
INSERT INTO anchor.attribute_visa_price (visa_id, value, valid_from, valid_to) VALUES (1, 100.00, '2026-03-01', NULL);
INSERT INTO ddl_test_results VALUES ('Смежные версии attribute_visa_price', 'пройдено');
CALL pg_temp.expect_rejection('Вторая открытая версия attribute_visa_price', $$INSERT INTO anchor.attribute_visa_price (visa_id, value, valid_from, valid_to) VALUES (1, 100.00, '2026-04-01', NULL)$$, '23P01,23505');
CALL pg_temp.expect_rejection('Обратный интервал attribute_visa_price', $$INSERT INTO anchor.attribute_visa_price (visa_id, value, valid_from, valid_to) VALUES (1, 100.00, '2025-02-01', '2025-01-31')$$, '23514');
CALL pg_temp.expect_rejection('Чужой ключ attribute_visa_price', $$INSERT INTO anchor.attribute_visa_price (visa_id, value, valid_from, valid_to) VALUES (-999, 100.00, '2026-01-01', NULL)$$, '23503');

INSERT INTO anchor.attribute_booking_creation_date (booking_id, value, valid_from, valid_to) VALUES (1, '2026-06-01', '2026-02-01', '2026-02-28');
CALL pg_temp.expect_rejection('Пересечение attribute_booking_creation_date', $$INSERT INTO anchor.attribute_booking_creation_date (booking_id, value, valid_from, valid_to) VALUES (1, '2026-06-01', '2026-02-28', '2026-03-15')$$, '23P01');
INSERT INTO anchor.attribute_booking_creation_date (booking_id, value, valid_from, valid_to) VALUES (1, '2026-06-01', '2026-03-01', NULL);
INSERT INTO ddl_test_results VALUES ('Смежные версии attribute_booking_creation_date', 'пройдено');
CALL pg_temp.expect_rejection('Вторая открытая версия attribute_booking_creation_date', $$INSERT INTO anchor.attribute_booking_creation_date (booking_id, value, valid_from, valid_to) VALUES (1, '2026-06-01', '2026-04-01', NULL)$$, '23P01,23505');
CALL pg_temp.expect_rejection('Обратный интервал attribute_booking_creation_date', $$INSERT INTO anchor.attribute_booking_creation_date (booking_id, value, valid_from, valid_to) VALUES (1, '2026-06-01', '2025-02-01', '2025-01-31')$$, '23514');
CALL pg_temp.expect_rejection('Чужой ключ attribute_booking_creation_date', $$INSERT INTO anchor.attribute_booking_creation_date (booking_id, value, valid_from, valid_to) VALUES (-999, '2026-06-01', '2026-01-01', NULL)$$, '23503');

INSERT INTO anchor.attribute_booking_status (booking_id, value, valid_from, valid_to) VALUES (1, 1, '2026-02-01', '2026-02-28');
CALL pg_temp.expect_rejection('Пересечение attribute_booking_status', $$INSERT INTO anchor.attribute_booking_status (booking_id, value, valid_from, valid_to) VALUES (1, 1, '2026-02-28', '2026-03-15')$$, '23P01');
INSERT INTO anchor.attribute_booking_status (booking_id, value, valid_from, valid_to) VALUES (1, 1, '2026-03-01', NULL);
INSERT INTO ddl_test_results VALUES ('Смежные версии attribute_booking_status', 'пройдено');
CALL pg_temp.expect_rejection('Вторая открытая версия attribute_booking_status', $$INSERT INTO anchor.attribute_booking_status (booking_id, value, valid_from, valid_to) VALUES (1, 1, '2026-04-01', NULL)$$, '23P01,23505');
CALL pg_temp.expect_rejection('Обратный интервал attribute_booking_status', $$INSERT INTO anchor.attribute_booking_status (booking_id, value, valid_from, valid_to) VALUES (1, 1, '2025-02-01', '2025-01-31')$$, '23514');
CALL pg_temp.expect_rejection('Чужой ключ attribute_booking_status', $$INSERT INTO anchor.attribute_booking_status (booking_id, value, valid_from, valid_to) VALUES (-999, 1, '2026-01-01', NULL)$$, '23503');

INSERT INTO anchor.attribute_booking_total (booking_id, value, valid_from, valid_to) VALUES (1, 100.00, '2026-02-01', '2026-02-28');
CALL pg_temp.expect_rejection('Пересечение attribute_booking_total', $$INSERT INTO anchor.attribute_booking_total (booking_id, value, valid_from, valid_to) VALUES (1, 100.00, '2026-02-28', '2026-03-15')$$, '23P01');
INSERT INTO anchor.attribute_booking_total (booking_id, value, valid_from, valid_to) VALUES (1, 100.00, '2026-03-01', NULL);
INSERT INTO ddl_test_results VALUES ('Смежные версии attribute_booking_total', 'пройдено');
CALL pg_temp.expect_rejection('Вторая открытая версия attribute_booking_total', $$INSERT INTO anchor.attribute_booking_total (booking_id, value, valid_from, valid_to) VALUES (1, 100.00, '2026-04-01', NULL)$$, '23P01,23505');
CALL pg_temp.expect_rejection('Обратный интервал attribute_booking_total', $$INSERT INTO anchor.attribute_booking_total (booking_id, value, valid_from, valid_to) VALUES (1, 100.00, '2025-02-01', '2025-01-31')$$, '23514');
CALL pg_temp.expect_rejection('Чужой ключ attribute_booking_total', $$INSERT INTO anchor.attribute_booking_total (booking_id, value, valid_from, valid_to) VALUES (-999, 100.00, '2026-01-01', NULL)$$, '23503');

INSERT INTO anchor.attribute_booking_commission (booking_id, value, valid_from, valid_to) VALUES (1, 100.00, '2026-02-01', '2026-02-28');
CALL pg_temp.expect_rejection('Пересечение attribute_booking_commission', $$INSERT INTO anchor.attribute_booking_commission (booking_id, value, valid_from, valid_to) VALUES (1, 100.00, '2026-02-28', '2026-03-15')$$, '23P01');
INSERT INTO anchor.attribute_booking_commission (booking_id, value, valid_from, valid_to) VALUES (1, 100.00, '2026-03-01', NULL);
INSERT INTO ddl_test_results VALUES ('Смежные версии attribute_booking_commission', 'пройдено');
CALL pg_temp.expect_rejection('Вторая открытая версия attribute_booking_commission', $$INSERT INTO anchor.attribute_booking_commission (booking_id, value, valid_from, valid_to) VALUES (1, 100.00, '2026-04-01', NULL)$$, '23P01,23505');
CALL pg_temp.expect_rejection('Обратный интервал attribute_booking_commission', $$INSERT INTO anchor.attribute_booking_commission (booking_id, value, valid_from, valid_to) VALUES (1, 100.00, '2025-02-01', '2025-01-31')$$, '23514');
CALL pg_temp.expect_rejection('Чужой ключ attribute_booking_commission', $$INSERT INTO anchor.attribute_booking_commission (booking_id, value, valid_from, valid_to) VALUES (-999, 100.00, '2026-01-01', NULL)$$, '23503');

INSERT INTO anchor.attribute_tour_hotel_checkin (tie_id, value, valid_from, valid_to) VALUES ((SELECT tie_id FROM anchor.tie_tour_hotel WHERE valid_to IS NULL), '2026-06-01', '2026-02-01', '2026-02-28');
CALL pg_temp.expect_rejection('Пересечение attribute_tour_hotel_checkin', $$INSERT INTO anchor.attribute_tour_hotel_checkin (tie_id, value, valid_from, valid_to) VALUES ((SELECT tie_id FROM anchor.tie_tour_hotel WHERE valid_to IS NULL), '2026-06-01', '2026-02-28', '2026-03-15')$$, '23P01');
INSERT INTO anchor.attribute_tour_hotel_checkin (tie_id, value, valid_from, valid_to) VALUES ((SELECT tie_id FROM anchor.tie_tour_hotel WHERE valid_to IS NULL), '2026-06-01', '2026-03-01', NULL);
INSERT INTO ddl_test_results VALUES ('Смежные версии attribute_tour_hotel_checkin', 'пройдено');
CALL pg_temp.expect_rejection('Вторая открытая версия attribute_tour_hotel_checkin', $$INSERT INTO anchor.attribute_tour_hotel_checkin (tie_id, value, valid_from, valid_to) VALUES ((SELECT tie_id FROM anchor.tie_tour_hotel WHERE valid_to IS NULL), '2026-06-01', '2026-04-01', NULL)$$, '23P01,23505');
CALL pg_temp.expect_rejection('Обратный интервал attribute_tour_hotel_checkin', $$INSERT INTO anchor.attribute_tour_hotel_checkin (tie_id, value, valid_from, valid_to) VALUES ((SELECT tie_id FROM anchor.tie_tour_hotel WHERE valid_to IS NULL), '2026-06-01', '2025-02-01', '2025-01-31')$$, '23514');
CALL pg_temp.expect_rejection('Чужой ключ attribute_tour_hotel_checkin', $$INSERT INTO anchor.attribute_tour_hotel_checkin (tie_id, value, valid_from, valid_to) VALUES (-999, '2026-06-01', '2026-01-01', NULL)$$, '23503');
CALL pg_temp.expect_rejection('Свойство раньше связи attribute_tour_hotel_checkin', $$INSERT INTO anchor.attribute_tour_hotel_checkin (tie_id, value, valid_from, valid_to) VALUES ((SELECT tie_id FROM anchor.tie_tour_hotel WHERE valid_to IS NULL), '2026-06-01', '2026-01-01', '2026-01-31')$$, '23514');

INSERT INTO anchor.attribute_tour_hotel_checkout (tie_id, value, valid_from, valid_to) VALUES ((SELECT tie_id FROM anchor.tie_tour_hotel WHERE valid_to IS NULL), '2026-06-01', '2026-02-01', '2026-02-28');
CALL pg_temp.expect_rejection('Пересечение attribute_tour_hotel_checkout', $$INSERT INTO anchor.attribute_tour_hotel_checkout (tie_id, value, valid_from, valid_to) VALUES ((SELECT tie_id FROM anchor.tie_tour_hotel WHERE valid_to IS NULL), '2026-06-01', '2026-02-28', '2026-03-15')$$, '23P01');
INSERT INTO anchor.attribute_tour_hotel_checkout (tie_id, value, valid_from, valid_to) VALUES ((SELECT tie_id FROM anchor.tie_tour_hotel WHERE valid_to IS NULL), '2026-06-01', '2026-03-01', NULL);
INSERT INTO ddl_test_results VALUES ('Смежные версии attribute_tour_hotel_checkout', 'пройдено');
CALL pg_temp.expect_rejection('Вторая открытая версия attribute_tour_hotel_checkout', $$INSERT INTO anchor.attribute_tour_hotel_checkout (tie_id, value, valid_from, valid_to) VALUES ((SELECT tie_id FROM anchor.tie_tour_hotel WHERE valid_to IS NULL), '2026-06-01', '2026-04-01', NULL)$$, '23P01,23505');
CALL pg_temp.expect_rejection('Обратный интервал attribute_tour_hotel_checkout', $$INSERT INTO anchor.attribute_tour_hotel_checkout (tie_id, value, valid_from, valid_to) VALUES ((SELECT tie_id FROM anchor.tie_tour_hotel WHERE valid_to IS NULL), '2026-06-01', '2025-02-01', '2025-01-31')$$, '23514');
CALL pg_temp.expect_rejection('Чужой ключ attribute_tour_hotel_checkout', $$INSERT INTO anchor.attribute_tour_hotel_checkout (tie_id, value, valid_from, valid_to) VALUES (-999, '2026-06-01', '2026-01-01', NULL)$$, '23503');
CALL pg_temp.expect_rejection('Свойство раньше связи attribute_tour_hotel_checkout', $$INSERT INTO anchor.attribute_tour_hotel_checkout (tie_id, value, valid_from, valid_to) VALUES ((SELECT tie_id FROM anchor.tie_tour_hotel WHERE valid_to IS NULL), '2026-06-01', '2026-01-01', '2026-01-31')$$, '23514');

INSERT INTO anchor.attribute_tour_flight_class (tie_id, value, valid_from, valid_to) VALUES ((SELECT tie_id FROM anchor.tie_tour_flight WHERE valid_to IS NULL), 1, '2026-02-01', '2026-02-28');
CALL pg_temp.expect_rejection('Пересечение attribute_tour_flight_class', $$INSERT INTO anchor.attribute_tour_flight_class (tie_id, value, valid_from, valid_to) VALUES ((SELECT tie_id FROM anchor.tie_tour_flight WHERE valid_to IS NULL), 1, '2026-02-28', '2026-03-15')$$, '23P01');
INSERT INTO anchor.attribute_tour_flight_class (tie_id, value, valid_from, valid_to) VALUES ((SELECT tie_id FROM anchor.tie_tour_flight WHERE valid_to IS NULL), 1, '2026-03-01', NULL);
INSERT INTO ddl_test_results VALUES ('Смежные версии attribute_tour_flight_class', 'пройдено');
CALL pg_temp.expect_rejection('Вторая открытая версия attribute_tour_flight_class', $$INSERT INTO anchor.attribute_tour_flight_class (tie_id, value, valid_from, valid_to) VALUES ((SELECT tie_id FROM anchor.tie_tour_flight WHERE valid_to IS NULL), 1, '2026-04-01', NULL)$$, '23P01,23505');
CALL pg_temp.expect_rejection('Обратный интервал attribute_tour_flight_class', $$INSERT INTO anchor.attribute_tour_flight_class (tie_id, value, valid_from, valid_to) VALUES ((SELECT tie_id FROM anchor.tie_tour_flight WHERE valid_to IS NULL), 1, '2025-02-01', '2025-01-31')$$, '23514');
CALL pg_temp.expect_rejection('Чужой ключ attribute_tour_flight_class', $$INSERT INTO anchor.attribute_tour_flight_class (tie_id, value, valid_from, valid_to) VALUES (-999, 1, '2026-01-01', NULL)$$, '23503');
CALL pg_temp.expect_rejection('Свойство раньше связи attribute_tour_flight_class', $$INSERT INTO anchor.attribute_tour_flight_class (tie_id, value, valid_from, valid_to) VALUES ((SELECT tie_id FROM anchor.tie_tour_flight WHERE valid_to IS NULL), 1, '2026-01-01', '2026-01-31')$$, '23514');

INSERT INTO anchor.attribute_tour_flight_price (tie_id, value, valid_from, valid_to) VALUES ((SELECT tie_id FROM anchor.tie_tour_flight WHERE valid_to IS NULL), 100.00, '2026-02-01', '2026-02-28');
CALL pg_temp.expect_rejection('Пересечение attribute_tour_flight_price', $$INSERT INTO anchor.attribute_tour_flight_price (tie_id, value, valid_from, valid_to) VALUES ((SELECT tie_id FROM anchor.tie_tour_flight WHERE valid_to IS NULL), 100.00, '2026-02-28', '2026-03-15')$$, '23P01');
INSERT INTO anchor.attribute_tour_flight_price (tie_id, value, valid_from, valid_to) VALUES ((SELECT tie_id FROM anchor.tie_tour_flight WHERE valid_to IS NULL), 100.00, '2026-03-01', NULL);
INSERT INTO ddl_test_results VALUES ('Смежные версии attribute_tour_flight_price', 'пройдено');
CALL pg_temp.expect_rejection('Вторая открытая версия attribute_tour_flight_price', $$INSERT INTO anchor.attribute_tour_flight_price (tie_id, value, valid_from, valid_to) VALUES ((SELECT tie_id FROM anchor.tie_tour_flight WHERE valid_to IS NULL), 100.00, '2026-04-01', NULL)$$, '23P01,23505');
CALL pg_temp.expect_rejection('Обратный интервал attribute_tour_flight_price', $$INSERT INTO anchor.attribute_tour_flight_price (tie_id, value, valid_from, valid_to) VALUES ((SELECT tie_id FROM anchor.tie_tour_flight WHERE valid_to IS NULL), 100.00, '2025-02-01', '2025-01-31')$$, '23514');
CALL pg_temp.expect_rejection('Чужой ключ attribute_tour_flight_price', $$INSERT INTO anchor.attribute_tour_flight_price (tie_id, value, valid_from, valid_to) VALUES (-999, 100.00, '2026-01-01', NULL)$$, '23503');
CALL pg_temp.expect_rejection('Свойство раньше связи attribute_tour_flight_price', $$INSERT INTO anchor.attribute_tour_flight_price (tie_id, value, valid_from, valid_to) VALUES ((SELECT tie_id FROM anchor.tie_tour_flight WHERE valid_to IS NULL), 100.00, '2026-01-01', '2026-01-31')$$, '23514');

INSERT INTO anchor.attribute_booking_flight_seat (tie_id, value, valid_from, valid_to) VALUES ((SELECT tie_id FROM anchor.tie_booking_flight WHERE valid_to IS NULL), 'Тестовое значение', '2026-02-01', '2026-02-28');
CALL pg_temp.expect_rejection('Пересечение attribute_booking_flight_seat', $$INSERT INTO anchor.attribute_booking_flight_seat (tie_id, value, valid_from, valid_to) VALUES ((SELECT tie_id FROM anchor.tie_booking_flight WHERE valid_to IS NULL), 'Тестовое значение', '2026-02-28', '2026-03-15')$$, '23P01');
INSERT INTO anchor.attribute_booking_flight_seat (tie_id, value, valid_from, valid_to) VALUES ((SELECT tie_id FROM anchor.tie_booking_flight WHERE valid_to IS NULL), 'Тестовое значение', '2026-03-01', NULL);
INSERT INTO ddl_test_results VALUES ('Смежные версии attribute_booking_flight_seat', 'пройдено');
CALL pg_temp.expect_rejection('Вторая открытая версия attribute_booking_flight_seat', $$INSERT INTO anchor.attribute_booking_flight_seat (tie_id, value, valid_from, valid_to) VALUES ((SELECT tie_id FROM anchor.tie_booking_flight WHERE valid_to IS NULL), 'Тестовое значение', '2026-04-01', NULL)$$, '23P01,23505');
CALL pg_temp.expect_rejection('Обратный интервал attribute_booking_flight_seat', $$INSERT INTO anchor.attribute_booking_flight_seat (tie_id, value, valid_from, valid_to) VALUES ((SELECT tie_id FROM anchor.tie_booking_flight WHERE valid_to IS NULL), 'Тестовое значение', '2025-02-01', '2025-01-31')$$, '23514');
CALL pg_temp.expect_rejection('Чужой ключ attribute_booking_flight_seat', $$INSERT INTO anchor.attribute_booking_flight_seat (tie_id, value, valid_from, valid_to) VALUES (-999, 'Тестовое значение', '2026-01-01', NULL)$$, '23503');
CALL pg_temp.expect_rejection('Свойство раньше связи attribute_booking_flight_seat', $$INSERT INTO anchor.attribute_booking_flight_seat (tie_id, value, valid_from, valid_to) VALUES ((SELECT tie_id FROM anchor.tie_booking_flight WHERE valid_to IS NULL), 'Тестовое значение', '2026-01-01', '2026-01-31')$$, '23514');

INSERT INTO anchor.attribute_booking_visa_requires_processing (tie_id, value, valid_from, valid_to) VALUES ((SELECT tie_id FROM anchor.tie_booking_visa WHERE valid_to IS NULL), true, '2026-02-01', '2026-02-28');
CALL pg_temp.expect_rejection('Пересечение attribute_booking_visa_requires_processing', $$INSERT INTO anchor.attribute_booking_visa_requires_processing (tie_id, value, valid_from, valid_to) VALUES ((SELECT tie_id FROM anchor.tie_booking_visa WHERE valid_to IS NULL), true, '2026-02-28', '2026-03-15')$$, '23P01');
INSERT INTO anchor.attribute_booking_visa_requires_processing (tie_id, value, valid_from, valid_to) VALUES ((SELECT tie_id FROM anchor.tie_booking_visa WHERE valid_to IS NULL), true, '2026-03-01', NULL);
INSERT INTO ddl_test_results VALUES ('Смежные версии attribute_booking_visa_requires_processing', 'пройдено');
CALL pg_temp.expect_rejection('Вторая открытая версия attribute_booking_visa_requires_processing', $$INSERT INTO anchor.attribute_booking_visa_requires_processing (tie_id, value, valid_from, valid_to) VALUES ((SELECT tie_id FROM anchor.tie_booking_visa WHERE valid_to IS NULL), true, '2026-04-01', NULL)$$, '23P01,23505');
CALL pg_temp.expect_rejection('Обратный интервал attribute_booking_visa_requires_processing', $$INSERT INTO anchor.attribute_booking_visa_requires_processing (tie_id, value, valid_from, valid_to) VALUES ((SELECT tie_id FROM anchor.tie_booking_visa WHERE valid_to IS NULL), true, '2025-02-01', '2025-01-31')$$, '23514');
CALL pg_temp.expect_rejection('Чужой ключ attribute_booking_visa_requires_processing', $$INSERT INTO anchor.attribute_booking_visa_requires_processing (tie_id, value, valid_from, valid_to) VALUES (-999, true, '2026-01-01', NULL)$$, '23503');
CALL pg_temp.expect_rejection('Свойство раньше связи attribute_booking_visa_requires_processing', $$INSERT INTO anchor.attribute_booking_visa_requires_processing (tie_id, value, valid_from, valid_to) VALUES ((SELECT tie_id FROM anchor.tie_booking_visa WHERE valid_to IS NULL), true, '2026-01-01', '2026-01-31')$$, '23514');

CALL pg_temp.expect_rejection('Отрицательная цена', $$UPDATE anchor.attribute_hotel_price SET value = -1 WHERE valid_to IS NULL$$, '23514');
CALL pg_temp.expect_rejection('Цена NaN', $$UPDATE anchor.attribute_hotel_price SET value = 'NaN' WHERE valid_to IS NULL$$, '23514');
CALL pg_temp.expect_rejection('Неверная звёздность', $$UPDATE anchor.attribute_hotel_stars SET value = 6 WHERE valid_to IS NULL$$, '23514');
CALL pg_temp.expect_rejection('Несуществующий справочник', $$UPDATE anchor.attribute_booking_status SET value = -1 WHERE valid_to IS NULL$$, '23503');

-- Проверяем также обратное направление: нельзя закрыть связь, оставив открытые свойства.
CALL pg_temp.expect_rejection('Закрытие связи при открытых свойствах tour_hotel', $$UPDATE anchor.tie_tour_hotel SET valid_to = '2026-03-31' WHERE valid_to IS NULL$$, '23514');
CALL pg_temp.expect_rejection('Закрытие связи при открытых свойствах tour_flight', $$UPDATE anchor.tie_tour_flight SET valid_to = '2026-03-31' WHERE valid_to IS NULL$$, '23514');
CALL pg_temp.expect_rejection('Закрытие связи при открытых свойствах booking_flight', $$UPDATE anchor.tie_booking_flight SET valid_to = '2026-03-31' WHERE valid_to IS NULL$$, '23514');
CALL pg_temp.expect_rejection('Закрытие связи при открытых свойствах booking_visa', $$UPDATE anchor.tie_booking_visa SET valid_to = '2026-03-31' WHERE valid_to IS NULL$$, '23514');

-- В одной транзакции сначала можно закрыть связь, затем её свойства.
SET CONSTRAINTS ALL DEFERRED;
UPDATE anchor.tie_tour_hotel SET valid_to = '2026-03-31' WHERE valid_to IS NULL;
UPDATE anchor.attribute_tour_hotel_checkin SET valid_to = '2026-03-31' WHERE valid_to IS NULL;
UPDATE anchor.attribute_tour_hotel_checkout SET valid_to = '2026-03-31' WHERE valid_to IS NULL;
SET CONSTRAINTS ALL IMMEDIATE;
INSERT INTO ddl_test_results VALUES ('Атомарное закрытие связи и свойств', 'пройдено');

INSERT INTO staging.load_batches (load_date) VALUES ('2026-01-01');
CALL pg_temp.expect_rejection('Дубль пакета', $$INSERT INTO staging.load_batches (load_date) VALUES ('2026-01-01')$$, '23505');
CALL pg_temp.expect_rejection('Готовность без времени', $$UPDATE staging.load_batches SET status = 'ready'$$, '23514');
INSERT INTO staging.tour_hotels (load_date, tour_bk, hotel_slot, operation, hotel_bk, checkin, checkout)
VALUES ('2026-01-01', 'T1', 'stay', 'upsert', 'H1', '2026-06-01', '2026-06-08');
CALL pg_temp.expect_rejection('Дубль ключа в пакете', $$INSERT INTO staging.tour_hotels (load_date, tour_bk, hotel_slot, operation) VALUES ('2026-01-01', 'T1', 'stay', 'delete')$$, '23505');
CALL pg_temp.expect_rejection('Некорректные даты проживания', $$UPDATE staging.tour_hotels SET checkout = checkin$$, '23514');
CALL pg_temp.expect_rejection('Удаление с участником', $$INSERT INTO staging.tour_hotels (load_date, tour_bk, hotel_slot, operation, hotel_bk) VALUES ('2026-01-01', 'T1', 'other', 'delete', 'H1')$$, '23514');
CALL pg_temp.expect_rejection('Неполный upsert', $$INSERT INTO staging.tour_flights (load_date, tour_bk, flight_slot, operation) VALUES ('2026-01-01', 'T1', 'outbound', 'upsert')$$, '23514');
INSERT INTO staging.tour_hotels (load_date, tour_bk, hotel_slot, operation)
VALUES ('2026-01-01', 'T1', 'other', 'delete');
INSERT INTO ddl_test_results VALUES ('Явное удаление отношения', 'пройдено');

INSERT INTO audit.etl_runs (airflow_run_id, load_date, status, finished_at)
VALUES ('test-success', '2026-01-01', 'success', clock_timestamp());
CALL pg_temp.expect_rejection('Второй успешный запуск пакета', $$INSERT INTO audit.etl_runs (airflow_run_id, load_date, status, finished_at) VALUES ('test-second-success', '2026-01-01', 'success', clock_timestamp())$$, '23505');
CALL pg_temp.expect_rejection('Ошибка без описания', $$INSERT INTO audit.etl_runs (airflow_run_id, load_date, status, finished_at) VALUES ('test-failed', '2026-01-01', 'failed', clock_timestamp())$$, '23514');
INSERT INTO audit.etl_runs (airflow_run_id, load_date, status, finished_at)
VALUES ('test-repeat', '2026-01-01', 'skipped', clock_timestamp());
INSERT INTO ddl_test_results VALUES ('Повторная попытка без второго успеха', 'пройдено');

-- Ни один тест не должен оставить отложенную ошибку до окончания транзакции.
SET CONSTRAINTS ALL IMMEDIATE;
SELECT count(*) AS passed_checks FROM ddl_test_results;
ROLLBACK;
