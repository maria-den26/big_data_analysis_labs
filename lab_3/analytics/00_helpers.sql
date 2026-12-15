CREATE SCHEMA IF NOT EXISTS analytics;
-- Цена каталожного тура: перелеты и проживание. Персональные визы и комиссия считаются отдельно.
CREATE OR REPLACE FUNCTION analytics.tour_cost_at(p_tour_id bigint, p_day date)
RETURNS TABLE(hotel_cost numeric, flight_cost numeric)
LANGUAGE sql STABLE AS $$
SELECT COALESCE((SELECT SUM((co.value-ci.value)*hp.value)
FROM anchor.tie_tour_hotel th
JOIN anchor.attribute_tour_hotel_checkin ci ON ci.tie_id=th.tie_id AND p_day BETWEEN ci.valid_from AND COALESCE(ci.valid_to, 'infinity'::date)
JOIN anchor.attribute_tour_hotel_checkout co ON co.tie_id=th.tie_id AND p_day BETWEEN co.valid_from AND COALESCE(co.valid_to, 'infinity'::date)
JOIN anchor.attribute_hotel_price hp ON hp.hotel_id=th.hotel_id AND p_day BETWEEN hp.valid_from AND COALESCE(hp.valid_to, 'infinity'::date)
WHERE th.tour_id=p_tour_id AND p_day BETWEEN th.valid_from AND COALESCE(th.valid_to, 'infinity'::date)),0),
COALESCE((SELECT SUM(fp.value) FROM anchor.tie_tour_flight tf
JOIN anchor.attribute_tour_flight_price fp ON fp.tie_id=tf.tie_id AND p_day BETWEEN fp.valid_from AND COALESCE(fp.valid_to, 'infinity'::date)
WHERE tf.tour_id=p_tour_id AND p_day BETWEEN tf.valid_from AND COALESCE(tf.valid_to, 'infinity'::date)),0);
$$;
