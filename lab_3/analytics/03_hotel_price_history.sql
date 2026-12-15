CREATE OR REPLACE VIEW analytics.v_hotel_price_history AS
SELECT h.hotel_bk, p.value AS price_per_night, p.valid_from, p.valid_to
FROM anchor.anchor_hotel h JOIN anchor.attribute_hotel_price p USING(hotel_id);
SELECT * FROM analytics.v_hotel_price_history WHERE hotel_bk='H001' ORDER BY valid_from;
