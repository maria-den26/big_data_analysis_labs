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
