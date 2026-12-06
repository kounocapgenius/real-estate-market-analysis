/* Проект первого модуля: анализ данных для агентства недвижимости
 * Часть 2. Решаем ad hoc задачи
 * 
 * Автор:
 * Дата:
*/



-- Задача 1: Время активности объявлений
-- Определим аномальные значения (выбросы) по значению перцентилей:
with limits as (
select
	PERCENTILE_DISC(0.99) within group (order by total_area) as total_area_limit,
	PERCENTILE_DISC(0.99) within group (order by rooms) as rooms_limit,
	PERCENTILE_DISC(0.99) within group (order by balcony) as balcony_limit,
	PERCENTILE_DISC(0.99) within group (order by ceiling_height) as ceiling_height_limit_h,
	PERCENTILE_DISC(0.01) within group (order by ceiling_height) as ceiling_height_limit_l
from
	real_estate.flats     
),
-- Найдём id объявлений, которые не содержат выбросы:
filtered_id AS(
    SELECT id
    FROM real_estate.flats  
    WHERE 
        total_area < (SELECT total_area_limit FROM limits)
        AND (rooms < (SELECT rooms_limit FROM limits) OR rooms IS NULL)
        AND (balcony < (SELECT balcony_limit FROM limits) OR balcony IS NULL)
        AND ((ceiling_height < (SELECT ceiling_height_limit_h FROM limits)
            AND ceiling_height > (SELECT ceiling_height_limit_l FROM limits)) OR ceiling_height IS NULL)
    ) ,
category as(
select
case
	when city= 'Санкт-Петербург'
	then 'Санкт-Петербург'
	else 'ЛенОбл'
end as city_nev,
CASE
            WHEN ad.days_exposition <= 30 THEN '1-30 day'
            WHEN ad.days_exposition <= 90 THEN '31-90 day'
            WHEN ad.days_exposition <= 180 THEN '91-180 day'
            WHEN ad.days_exposition > 180 THEN '181+ days'
            ELSE 'нет значения'
        END AS day_activ,
last_price, 
total_area,
rooms, 
balcony,
floor,
is_apartment
from real_estate.advertisement as ad
LEFT JOIN real_estate.flats as f using (id)
LEFT JOIN  real_estate.city as c using (city_id)
LEFT JOIN real_estate.type as t using (type_id)    
WHERE
    type = 'город'
    AND id IN (SELECT id FROM filtered_id)
    AND EXTRACT(YEAR FROM ad.first_day_exposition) BETWEEN 2015 AND 2018
)
select city_nev, day_activ, COUNT (*), (sum(count (*)) over (partition by city_nev,day_activ)/ SUM(count (*)) over (partition by city_nev) * 100)::numeric(8,2) as count_share,
  ROUND(AVG(last_price  / total_area)::numeric, 3) as avg_metrs,
  round (avg (total_area):: numeric,3) as avg_total_areal,
  FLOOR (PERCENTILE_CONT (0.5) WITHIN GROUP (ORDER BY rooms)) AS mediana_room,
  PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY floor) AS mediana_floor,
  PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY balcony) AS mediana_balcony,
  ROUND (AVG (is_apartment)*100::numeric,3)
from category
group by city_nev, day_activ;


-- Задача 2: Сезонность объявлений
-- Определим аномальные значения (выбросы) по значению перцентилей:
WITH limits AS (
SELECT
	PERCENTILE_DISC(0.99) WITHIN GROUP(ORDER BY total_area) total_area_limit,
	PERCENTILE_DISC(0.99) WITHIN GROUP(ORDER BY rooms) rooms_limit,
	PERCENTILE_DISC(0.99) WITHIN GROUP(ORDER BY balcony) balcony_limit,
	PERCENTILE_DISC(0.99) WITHIN GROUP(ORDER BY ceiling_height) ceiling_height_limit_h,
	PERCENTILE_DISC(0.01) WITHIN GROUP(ORDER BY ceiling_height) ceiling_height_limit_l
FROM
	real_estate.flats
),
filtered_id AS (
SELECT
	id
FROM
	real_estate.flats
WHERE
	total_area<(
	SELECT
		total_area_limit
	FROM
		limits)
	AND (rooms<(
	SELECT
		rooms_limit
	FROM
		limits)
	OR rooms IS NULL)
	AND (balcony<(
	SELECT
		balcony_limit
	FROM
		limits)
	OR balcony IS NULL)
	AND(
(ceiling_height<(SELECT ceiling_height_limit_h FROM limits)
AND ceiling_height>(SELECT ceiling_height_limit_l FROM limits))
OR ceiling_height IS NULL
)
),
first_day AS (
SELECT
	TO_CHAR(first_day_exposition, 'Month') AS month_nw,
	COUNT(*) AS publication_count,
	ROUND(
COUNT(*)* 100.0 /
SUM(COUNT(*)) OVER(), 2
) AS publication_share,
	ROUND(AVG(last_price / total_area)::NUMERIC, 3) AS avg_metrs,
	ROUND(AVG(total_area)::NUMERIC, 3) AS avg_total_area,
	RANK() OVER(ORDER BY COUNT(*) DESC) AS publication_rank
FROM
	real_estate.advertisement
JOIN real_estate.flats
		USING(id)
JOIN real_estate.type t
		USING(type_id)
WHERE
	id IN (
	SELECT
		id
	FROM
		filtered_id)
	AND TYPE = 'город'
	AND EXTRACT(YEAR FROM first_day_exposition) BETWEEN 2015 AND 2018
GROUP BY
	month_nw
),
finish_day AS (
SELECT
	TO_CHAR(first_day_exposition::date + days_exposition::integer, 'Month') AS month_nw,
	COUNT(*) AS finish_count,
	ROUND(
COUNT(*)* 100.0 /
SUM(COUNT(*)) OVER(), 2
) AS finish_share,
	ROUND(AVG(last_price / total_area)::NUMERIC, 3) AS avg_metrs,
	ROUND(AVG(total_area)::NUMERIC, 3) AS avg_total_area,
	RANK() OVER(ORDER BY COUNT(*) DESC) AS finish_rank
FROM
	real_estate.advertisement
JOIN real_estate.flats
		USING(id)
JOIN real_estate.type t
		USING(type_id)
WHERE
	id IN (
	SELECT
		id
	FROM
		filtered_id)
	AND days_exposition IS NOT NULL
	AND TYPE = 'город'
	AND EXTRACT(YEAR FROM first_day_exposition) BETWEEN 2015 AND 2018
GROUP BY
	month_nw
)
SELECT
	f.month_nw,
	publication_count,
	publication_share,
	f.avg_metrs AS publication_avg_price,
	f.avg_total_area AS publication_avg_area,
	publication_rank,
	finish_count,
	finish_share,
	s.avg_metrs AS finish_avg_price,
	s.avg_total_area AS finish_avg_area,
	finish_rank
FROM
	first_day f
JOIN finish_day s
		USING(month_nw);