SELECT COUNT(*) AS customers FROM analytics.v_customer_profile;
SELECT COUNT(*) AS bookings,COUNT(*) FILTER (WHERE reconstructed_total<>contract_total) AS cost_mismatches FROM analytics.v_booking_cost;
SELECT * FROM analytics.v_booking_cost WHERE reconstructed_total<>contract_total;
SELECT * FROM analytics.v_hotel_price_history WHERE hotel_bk='H001' ORDER BY valid_from;
SELECT * FROM analytics.v_tour_cost_dynamics WHERE tour_bk='T001' ORDER BY valid_from;
