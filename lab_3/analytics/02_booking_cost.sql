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
