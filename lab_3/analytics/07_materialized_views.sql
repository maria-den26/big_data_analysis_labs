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
