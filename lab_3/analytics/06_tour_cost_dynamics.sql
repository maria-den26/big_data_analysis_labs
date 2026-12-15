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
