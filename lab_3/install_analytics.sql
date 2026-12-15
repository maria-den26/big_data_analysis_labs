BEGIN;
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

CREATE OR REPLACE VIEW analytics.v_customer_profile AS
SELECT c.customer_bk, fn.value AS full_name, p.value AS passport,
 COUNT(DISTINCT cb.booking_id) FILTER (WHERE ks.code='Completed') AS completed_tours
FROM anchor.anchor_customer c
JOIN anchor.attribute_customer_full_name fn ON fn.customer_id=c.customer_id AND CURRENT_DATE BETWEEN fn.valid_from AND COALESCE(fn.valid_to, 'infinity'::date)
JOIN anchor.attribute_customer_passport p ON p.customer_id=c.customer_id AND CURRENT_DATE BETWEEN p.valid_from AND COALESCE(p.valid_to, 'infinity'::date)
LEFT JOIN anchor.tie_customer_booking cb ON cb.customer_id=c.customer_id AND CURRENT_DATE BETWEEN cb.valid_from AND COALESCE(cb.valid_to, 'infinity'::date)
LEFT JOIN anchor.attribute_booking_status bs ON bs.booking_id=cb.booking_id AND CURRENT_DATE BETWEEN bs.valid_from AND COALESCE(bs.valid_to, 'infinity'::date)
LEFT JOIN anchor.knot_booking_status ks ON ks.booking_status_id=bs.value
GROUP BY c.customer_bk, fn.value, p.value;
SELECT * FROM analytics.v_customer_profile ORDER BY customer_bk;

CREATE OR REPLACE VIEW analytics.v_booking_cost AS
SELECT b.booking_id, b.booking_bk, t.tour_bk, bd.value AS booking_date,
 ts.value AS departure_date, kc.name AS destination,
 costs.hotel_cost, costs.flight_cost, COALESCE(v.visa_cost,0) AS visa_cost,
 bc.value AS commission, costs.hotel_cost+costs.flight_cost+COALESCE(v.visa_cost,0)+bc.value AS reconstructed_total,
 bt.value AS contract_total
FROM anchor.anchor_booking b
JOIN anchor.attribute_booking_creation_date bd ON bd.booking_id=b.booking_id AND CURRENT_DATE BETWEEN bd.valid_from AND COALESCE(bd.valid_to, 'infinity'::date)
JOIN anchor.tie_tour_booking tb ON tb.booking_id=b.booking_id AND bd.value BETWEEN tb.valid_from AND COALESCE(tb.valid_to, 'infinity'::date)
JOIN anchor.anchor_tour t ON t.tour_id=tb.tour_id
JOIN anchor.attribute_tour_start_date ts ON ts.tour_id=t.tour_id AND bd.value BETWEEN ts.valid_from AND COALESCE(ts.valid_to, 'infinity'::date)
JOIN anchor.attribute_tour_destination td ON td.tour_id=t.tour_id AND bd.value BETWEEN td.valid_from AND COALESCE(td.valid_to, 'infinity'::date)
JOIN anchor.knot_country kc ON kc.country_id=td.value
JOIN anchor.attribute_booking_total bt ON bt.booking_id=b.booking_id AND bd.value BETWEEN bt.valid_from AND COALESCE(bt.valid_to, 'infinity'::date)
JOIN anchor.attribute_booking_commission bc ON bc.booking_id=b.booking_id AND bd.value BETWEEN bc.valid_from AND COALESCE(bc.valid_to, 'infinity'::date)
CROSS JOIN LATERAL analytics.tour_cost_at(t.tour_id,bd.value) costs
LEFT JOIN LATERAL (SELECT SUM(vp.value) AS visa_cost FROM anchor.tie_booking_visa bv
JOIN anchor.attribute_booking_visa_requires_processing rp ON rp.tie_id=bv.tie_id AND bd.value BETWEEN rp.valid_from AND COALESCE(rp.valid_to, 'infinity'::date)
JOIN anchor.attribute_visa_price vp ON vp.visa_id=bv.visa_id AND bd.value BETWEEN vp.valid_from AND COALESCE(vp.valid_to, 'infinity'::date)
WHERE bv.booking_id=b.booking_id AND bd.value BETWEEN bv.valid_from AND COALESCE(bv.valid_to, 'infinity'::date) AND rp.value) v ON true;
SELECT *, reconstructed_total-contract_total AS difference FROM analytics.v_booking_cost ORDER BY booking_date, booking_bk;

CREATE OR REPLACE VIEW analytics.v_hotel_price_history AS
SELECT h.hotel_bk, p.value AS price_per_night, p.valid_from, p.valid_to
FROM anchor.anchor_hotel h JOIN anchor.attribute_hotel_price p USING(hotel_id);
SELECT * FROM analytics.v_hotel_price_history WHERE hotel_bk='H001' ORDER BY valid_from;

CREATE OR REPLACE VIEW analytics.v_visa_problems AS
SELECT b.booking_id,b.booking_bk,c.customer_bk,fn.value AS full_name,
 f.flight_bk, fd.value AS departure_date, av.visa_bk, ve.value AS expiry_date,
 (fd.value-ve.value) AS days_expired
FROM anchor.anchor_booking b
JOIN anchor.tie_booking_flight bf ON bf.booking_id=b.booking_id AND bf.flight_slot='outbound'
JOIN anchor.anchor_flight f ON f.flight_id=bf.flight_id
JOIN anchor.attribute_flight_date fd ON fd.flight_id=f.flight_id AND LEAST(fd.value,CURRENT_DATE) BETWEEN fd.valid_from AND COALESCE(fd.valid_to, 'infinity'::date) AND LEAST(fd.value,CURRENT_DATE) BETWEEN bf.valid_from AND COALESCE(bf.valid_to, 'infinity'::date)
JOIN anchor.tie_customer_booking cb ON cb.booking_id=b.booking_id AND LEAST(fd.value,CURRENT_DATE) BETWEEN cb.valid_from AND COALESCE(cb.valid_to, 'infinity'::date)
JOIN anchor.anchor_customer c ON c.customer_id=cb.customer_id
JOIN anchor.attribute_customer_full_name fn ON fn.customer_id=c.customer_id AND LEAST(fd.value,CURRENT_DATE) BETWEEN fn.valid_from AND COALESCE(fn.valid_to, 'infinity'::date)
JOIN anchor.attribute_booking_status bs ON bs.booking_id=b.booking_id AND LEAST(fd.value,CURRENT_DATE) BETWEEN bs.valid_from AND COALESCE(bs.valid_to, 'infinity'::date)
JOIN anchor.knot_booking_status ks ON ks.booking_status_id=bs.value AND ks.code <> 'Cancelled'
JOIN anchor.tie_booking_visa bv ON bv.booking_id=b.booking_id AND LEAST(fd.value,CURRENT_DATE) BETWEEN bv.valid_from AND COALESCE(bv.valid_to, 'infinity'::date)
JOIN anchor.anchor_visa av ON av.visa_id=bv.visa_id
JOIN anchor.attribute_visa_expiry_date ve ON ve.visa_id=av.visa_id AND LEAST(fd.value,CURRENT_DATE) BETWEEN ve.valid_from AND COALESCE(ve.valid_to, 'infinity'::date)
WHERE ve.value < fd.value;
SELECT * FROM analytics.v_visa_problems ORDER BY departure_date, booking_bk;

CREATE OR REPLACE VIEW analytics.v_hotel_stays AS
SELECT b.booking_bk,h.hotel_bk,hn.value AS hotel_name,th.hotel_slot,
 ci.value AS checkin,co.value AS checkout,co.value-ci.value AS nights
FROM anchor.anchor_booking b
JOIN anchor.attribute_booking_status bs ON bs.booking_id=b.booking_id AND CURRENT_DATE BETWEEN bs.valid_from AND COALESCE(bs.valid_to, 'infinity'::date)
JOIN anchor.knot_booking_status ks ON ks.booking_status_id=bs.value AND ks.code IN ('Confirmed','Completed')
JOIN anchor.tie_tour_booking tb ON tb.booking_id=b.booking_id AND CURRENT_DATE BETWEEN tb.valid_from AND COALESCE(tb.valid_to, 'infinity'::date)
JOIN anchor.tie_tour_hotel th ON th.tour_id=tb.tour_id AND CURRENT_DATE BETWEEN th.valid_from AND COALESCE(th.valid_to, 'infinity'::date)
JOIN anchor.anchor_hotel h ON h.hotel_id=th.hotel_id
JOIN anchor.attribute_hotel_name hn ON hn.hotel_id=h.hotel_id AND CURRENT_DATE BETWEEN hn.valid_from AND COALESCE(hn.valid_to, 'infinity'::date)
JOIN anchor.attribute_tour_hotel_checkin ci ON ci.tie_id=th.tie_id AND CURRENT_DATE BETWEEN ci.valid_from AND COALESCE(ci.valid_to, 'infinity'::date)
JOIN anchor.attribute_tour_hotel_checkout co ON co.tie_id=th.tie_id AND CURRENT_DATE BETWEEN co.valid_from AND COALESCE(co.valid_to, 'infinity'::date)
WHERE co.value>ci.value;
CREATE OR REPLACE VIEW analytics.v_monthly_hotel_stats AS
SELECT hotel_bk, hotel_name, m.month_start::date AS month_start,
 SUM(LEAST(checkout,(m.month_start+interval '1 month')::date)-GREATEST(checkin,m.month_start::date)) AS booked_nights
FROM analytics.v_hotel_stays
CROSS JOIN LATERAL generate_series(date_trunc('month',checkin::timestamp),date_trunc('month',(checkout-1)::timestamp),interval '1 month') m(month_start)
GROUP BY hotel_bk,hotel_name,m.month_start;
SELECT * FROM analytics.v_monthly_hotel_stats ORDER BY month_start,hotel_bk;
-- Последние 12 календарных месяцев, включая текущий; ночи после сегодняшнего дня исключены.
SELECT hotel_bk,hotel_name,SUM(LEAST(checkout,CURRENT_DATE+1)-GREATEST(checkin,(CURRENT_DATE-interval '1 year')::date)) AS booked_nights
FROM analytics.v_hotel_stays
WHERE checkout>(CURRENT_DATE-interval '1 year')::date AND checkin<=CURRENT_DATE
GROUP BY hotel_bk,hotel_name ORDER BY booked_nights DESC,hotel_bk LIMIT 5;

CREATE OR REPLACE VIEW analytics.v_tour_cost_dynamics AS
WITH boundaries AS (SELECT valid_from AS day FROM anchor.attribute_tour_name UNION SELECT valid_to+1 FROM anchor.attribute_tour_name WHERE valid_to IS NOT NULL
UNION
SELECT valid_from AS day FROM anchor.tie_tour_hotel UNION SELECT valid_to+1 FROM anchor.tie_tour_hotel WHERE valid_to IS NOT NULL
UNION
SELECT valid_from AS day FROM anchor.tie_tour_flight UNION SELECT valid_to+1 FROM anchor.tie_tour_flight WHERE valid_to IS NOT NULL
UNION
SELECT valid_from AS day FROM anchor.attribute_tour_hotel_checkin UNION SELECT valid_to+1 FROM anchor.attribute_tour_hotel_checkin WHERE valid_to IS NOT NULL
UNION
SELECT valid_from AS day FROM anchor.attribute_tour_hotel_checkout UNION SELECT valid_to+1 FROM anchor.attribute_tour_hotel_checkout WHERE valid_to IS NOT NULL
UNION
SELECT valid_from AS day FROM anchor.attribute_hotel_price UNION SELECT valid_to+1 FROM anchor.attribute_hotel_price WHERE valid_to IS NOT NULL
UNION
SELECT valid_from AS day FROM anchor.attribute_tour_flight_price UNION SELECT valid_to+1 FROM anchor.attribute_tour_flight_price WHERE valid_to IS NOT NULL),
points AS (
 SELECT t.tour_id,t.tour_bk,d.day,c.hotel_cost+c.flight_cost AS total_cost
 FROM anchor.anchor_tour t CROSS JOIN boundaries d
 CROSS JOIN LATERAL analytics.tour_cost_at(t.tour_id,d.day) c
 WHERE EXISTS (SELECT 1 FROM anchor.attribute_tour_name n WHERE n.tour_id=t.tour_id AND d.day BETWEEN n.valid_from AND COALESCE(n.valid_to, 'infinity'::date))
), changes AS (
 SELECT *,lag(total_cost) OVER(PARTITION BY tour_id ORDER BY day) AS prev_cost FROM points
), starts AS (
 SELECT tour_id,tour_bk,day,total_cost FROM changes WHERE prev_cost IS DISTINCT FROM total_cost
)
SELECT tour_bk,day AS valid_from,lead(day) OVER(PARTITION BY tour_id ORDER BY day)-1 AS valid_to,total_cost FROM starts;
SELECT * FROM analytics.v_tour_cost_dynamics WHERE tour_bk='T001' ORDER BY valid_from;

CREATE OR REPLACE VIEW analytics.v_monthly_flight_prices AS
WITH days AS (SELECT generate_series((SELECT min(valid_from) FROM anchor.attribute_tour_flight_price), CURRENT_DATE, interval '1 day')::date AS day)
SELECT date_trunc('month',d.day::timestamp)::date AS month_start,round(avg(fp.value),2) AS avg_flight_price
FROM days d JOIN anchor.attribute_tour_flight_price fp ON d.day BETWEEN fp.valid_from AND COALESCE(fp.valid_to, 'infinity'::date)
GROUP BY 1;
CREATE MATERIALIZED VIEW IF NOT EXISTS analytics.mv_daily_booking_stats AS
SELECT booking_date,COUNT(*) AS booking_count,AVG(reconstructed_total) AS avg_booking_cost FROM analytics.v_booking_cost GROUP BY booking_date;
CREATE MATERIALIZED VIEW IF NOT EXISTS analytics.mv_monthly_hotel_stats AS SELECT * FROM analytics.v_monthly_hotel_stats;
CREATE MATERIALIZED VIEW IF NOT EXISTS analytics.mv_seasonal_tour_stats AS
SELECT date_trunc('quarter',departure_date::timestamp)::date AS quarter_start,COUNT(*) AS booking_count,ROUND(AVG(reconstructed_total),2) AS avg_tour_cost
FROM analytics.v_booking_cost GROUP BY 1;
CREATE MATERIALIZED VIEW IF NOT EXISTS analytics.mv_monthly_flight_prices AS SELECT * FROM analytics.v_monthly_flight_prices;
REFRESH MATERIALIZED VIEW analytics.mv_daily_booking_stats;
REFRESH MATERIALIZED VIEW analytics.mv_monthly_hotel_stats;
REFRESH MATERIALIZED VIEW analytics.mv_seasonal_tour_stats;
REFRESH MATERIALIZED VIEW analytics.mv_monthly_flight_prices;

COMMIT;
