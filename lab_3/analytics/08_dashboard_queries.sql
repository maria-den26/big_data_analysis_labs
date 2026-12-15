-- Dashboard 1: операционные метрики
SELECT * FROM analytics.mv_daily_booking_stats ORDER BY booking_date;
SELECT ROUND(AVG(reconstructed_total),2) AS avg_booking_cost FROM analytics.v_booking_cost;
SELECT destination,COUNT(*) AS booking_count FROM analytics.v_booking_cost GROUP BY destination ORDER BY booking_count DESC,destination LIMIT 5;
-- Dashboard 2: загрузка отелей
SELECT * FROM analytics.mv_monthly_hotel_stats ORDER BY month_start,hotel_bk;
SELECT hotel_bk,hotel_name,ROUND(AVG(nights),2) AS avg_stay_nights FROM analytics.v_hotel_stays GROUP BY hotel_bk,hotel_name ORDER BY avg_stay_nights DESC;
-- Dashboard 4: исторические тренды
SELECT * FROM analytics.mv_monthly_flight_prices ORDER BY month_start;
SELECT * FROM analytics.mv_seasonal_tour_stats ORDER BY quarter_start;
-- Дополнительно: стоимость тура по историческим интервалам
SELECT * FROM analytics.v_tour_cost_dynamics WHERE tour_bk='T001' ORDER BY valid_from;
