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
