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
