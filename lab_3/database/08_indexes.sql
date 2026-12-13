-- GiST-индексы исключающих ограничений уже поддерживают ключ и поиск по интервалу.
-- Частичные уникальные индексы дополнительно фиксируют единственность открытой версии.

CREATE UNIQUE INDEX IF NOT EXISTS attribute_customer_full_name_open_idx
    ON anchor.attribute_customer_full_name (customer_id) WHERE valid_to IS NULL;
CREATE UNIQUE INDEX IF NOT EXISTS attribute_customer_passport_open_idx
    ON anchor.attribute_customer_passport (customer_id) WHERE valid_to IS NULL;
CREATE UNIQUE INDEX IF NOT EXISTS attribute_tour_name_open_idx
    ON anchor.attribute_tour_name (tour_id) WHERE valid_to IS NULL;
CREATE UNIQUE INDEX IF NOT EXISTS attribute_tour_start_date_open_idx
    ON anchor.attribute_tour_start_date (tour_id) WHERE valid_to IS NULL;
CREATE UNIQUE INDEX IF NOT EXISTS attribute_tour_end_date_open_idx
    ON anchor.attribute_tour_end_date (tour_id) WHERE valid_to IS NULL;
CREATE UNIQUE INDEX IF NOT EXISTS attribute_tour_destination_open_idx
    ON anchor.attribute_tour_destination (tour_id) WHERE valid_to IS NULL;
CREATE UNIQUE INDEX IF NOT EXISTS attribute_hotel_name_open_idx
    ON anchor.attribute_hotel_name (hotel_id) WHERE valid_to IS NULL;
CREATE UNIQUE INDEX IF NOT EXISTS attribute_hotel_address_open_idx
    ON anchor.attribute_hotel_address (hotel_id) WHERE valid_to IS NULL;
CREATE UNIQUE INDEX IF NOT EXISTS attribute_hotel_stars_open_idx
    ON anchor.attribute_hotel_stars (hotel_id) WHERE valid_to IS NULL;
CREATE UNIQUE INDEX IF NOT EXISTS attribute_hotel_price_open_idx
    ON anchor.attribute_hotel_price (hotel_id) WHERE valid_to IS NULL;
CREATE UNIQUE INDEX IF NOT EXISTS attribute_flight_number_open_idx
    ON anchor.attribute_flight_number (flight_id) WHERE valid_to IS NULL;
CREATE UNIQUE INDEX IF NOT EXISTS attribute_flight_date_open_idx
    ON anchor.attribute_flight_date (flight_id) WHERE valid_to IS NULL;
CREATE UNIQUE INDEX IF NOT EXISTS attribute_flight_airline_open_idx
    ON anchor.attribute_flight_airline (flight_id) WHERE valid_to IS NULL;
CREATE UNIQUE INDEX IF NOT EXISTS attribute_visa_country_open_idx
    ON anchor.attribute_visa_country (visa_id) WHERE valid_to IS NULL;
CREATE UNIQUE INDEX IF NOT EXISTS attribute_visa_type_open_idx
    ON anchor.attribute_visa_type (visa_id) WHERE valid_to IS NULL;
CREATE UNIQUE INDEX IF NOT EXISTS attribute_visa_issue_date_open_idx
    ON anchor.attribute_visa_issue_date (visa_id) WHERE valid_to IS NULL;
CREATE UNIQUE INDEX IF NOT EXISTS attribute_visa_expiry_date_open_idx
    ON anchor.attribute_visa_expiry_date (visa_id) WHERE valid_to IS NULL;
CREATE UNIQUE INDEX IF NOT EXISTS attribute_visa_status_open_idx
    ON anchor.attribute_visa_status (visa_id) WHERE valid_to IS NULL;
CREATE UNIQUE INDEX IF NOT EXISTS attribute_visa_price_open_idx
    ON anchor.attribute_visa_price (visa_id) WHERE valid_to IS NULL;
CREATE UNIQUE INDEX IF NOT EXISTS attribute_booking_creation_date_open_idx
    ON anchor.attribute_booking_creation_date (booking_id) WHERE valid_to IS NULL;
CREATE UNIQUE INDEX IF NOT EXISTS attribute_booking_status_open_idx
    ON anchor.attribute_booking_status (booking_id) WHERE valid_to IS NULL;
CREATE UNIQUE INDEX IF NOT EXISTS attribute_booking_total_open_idx
    ON anchor.attribute_booking_total (booking_id) WHERE valid_to IS NULL;
CREATE UNIQUE INDEX IF NOT EXISTS attribute_booking_commission_open_idx
    ON anchor.attribute_booking_commission (booking_id) WHERE valid_to IS NULL;
CREATE UNIQUE INDEX IF NOT EXISTS attribute_tour_hotel_checkin_open_idx
    ON anchor.attribute_tour_hotel_checkin (tie_id) WHERE valid_to IS NULL;
CREATE UNIQUE INDEX IF NOT EXISTS attribute_tour_hotel_checkout_open_idx
    ON anchor.attribute_tour_hotel_checkout (tie_id) WHERE valid_to IS NULL;
CREATE UNIQUE INDEX IF NOT EXISTS attribute_tour_flight_class_open_idx
    ON anchor.attribute_tour_flight_class (tie_id) WHERE valid_to IS NULL;
CREATE UNIQUE INDEX IF NOT EXISTS attribute_tour_flight_price_open_idx
    ON anchor.attribute_tour_flight_price (tie_id) WHERE valid_to IS NULL;
CREATE UNIQUE INDEX IF NOT EXISTS attribute_booking_flight_seat_open_idx
    ON anchor.attribute_booking_flight_seat (tie_id) WHERE valid_to IS NULL;
CREATE UNIQUE INDEX IF NOT EXISTS attribute_booking_visa_requires_processing_open_idx
    ON anchor.attribute_booking_visa_requires_processing (tie_id) WHERE valid_to IS NULL;

-- Индексы target_idx поддерживают обратный поиск: например, все бронирования клиента или туры отеля.
CREATE UNIQUE INDEX IF NOT EXISTS tie_customer_booking_open_idx
    ON anchor.tie_customer_booking (booking_id) WHERE valid_to IS NULL;
CREATE INDEX IF NOT EXISTS tie_customer_booking_target_idx
    ON anchor.tie_customer_booking (customer_id, valid_from);

CREATE UNIQUE INDEX IF NOT EXISTS tie_tour_booking_open_idx
    ON anchor.tie_tour_booking (booking_id) WHERE valid_to IS NULL;
CREATE INDEX IF NOT EXISTS tie_tour_booking_target_idx
    ON anchor.tie_tour_booking (tour_id, valid_from);

CREATE UNIQUE INDEX IF NOT EXISTS tie_customer_visa_open_idx
    ON anchor.tie_customer_visa (visa_id) WHERE valid_to IS NULL;
CREATE INDEX IF NOT EXISTS tie_customer_visa_target_idx
    ON anchor.tie_customer_visa (customer_id, valid_from);

CREATE UNIQUE INDEX IF NOT EXISTS tie_tour_hotel_open_idx
    ON anchor.tie_tour_hotel (tour_id, hotel_slot) WHERE valid_to IS NULL;
CREATE INDEX IF NOT EXISTS tie_tour_hotel_target_idx
    ON anchor.tie_tour_hotel (hotel_id, valid_from);

CREATE UNIQUE INDEX IF NOT EXISTS tie_tour_flight_open_idx
    ON anchor.tie_tour_flight (tour_id, flight_slot) WHERE valid_to IS NULL;
CREATE INDEX IF NOT EXISTS tie_tour_flight_target_idx
    ON anchor.tie_tour_flight (flight_id, valid_from);

CREATE UNIQUE INDEX IF NOT EXISTS tie_booking_flight_open_idx
    ON anchor.tie_booking_flight (booking_id, flight_slot) WHERE valid_to IS NULL;
CREATE INDEX IF NOT EXISTS tie_booking_flight_target_idx
    ON anchor.tie_booking_flight (flight_id, valid_from);

CREATE UNIQUE INDEX IF NOT EXISTS tie_booking_visa_open_idx
    ON anchor.tie_booking_visa (booking_id, visa_slot) WHERE valid_to IS NULL;
CREATE INDEX IF NOT EXISTS tie_booking_visa_target_idx
    ON anchor.tie_booking_visa (visa_id, valid_from);

CREATE INDEX IF NOT EXISTS etl_runs_load_date_idx ON audit.etl_runs (load_date, status);
CREATE INDEX IF NOT EXISTS etl_changes_run_idx ON audit.etl_changes (run_id, table_name);
-- Отдельный запуск успешно завершает пакет только один раз; повторы помечаются skipped.
CREATE UNIQUE INDEX IF NOT EXISTS etl_runs_success_date_idx
    ON audit.etl_runs (load_date) WHERE status = 'success';
