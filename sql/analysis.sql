/* Рынок недвижимости: два ad hoc запроса. PostgreSQL.
 * Автор исходной работы: Евгений Ветров, июнь 2026.
 * Версия для портфолио; изменения описаны в docs/methodology.md.
 * Снятие объявления не является подтверждением продажи.
 */

-- 1. Длительность экспозиции и характеристики объявлений по территориям.
WITH limits AS (
    SELECT
        PERCENTILE_DISC(0.99) WITHIN GROUP (ORDER BY total_area) AS area_max,
        PERCENTILE_DISC(0.99) WITHIN GROUP (ORDER BY rooms) AS rooms_max,
        PERCENTILE_DISC(0.99) WITHIN GROUP (ORDER BY balcony) AS balcony_max,
        PERCENTILE_DISC(0.01) WITHIN GROUP (ORDER BY ceiling_height) AS height_min,
        PERCENTILE_DISC(0.99) WITHIN GROUP (ORDER BY ceiling_height) AS height_max
    FROM real_estate.flats
), filtered_flats AS (
    SELECT f.*
    FROM real_estate.flats AS f
    CROSS JOIN limits AS l
    WHERE f.total_area > 0 AND f.total_area < l.area_max
      AND (f.rooms < l.rooms_max OR f.rooms IS NULL)
      AND (f.balcony < l.balcony_max OR f.balcony IS NULL)
      AND ((f.ceiling_height > l.height_min AND f.ceiling_height < l.height_max)
           OR f.ceiling_height IS NULL)
), cohort AS (
    SELECT
        CASE
            WHEN c.city = 'Санкт-Петербург' THEN 'Санкт-Петербург'
            WHEN c.city IS NULL THEN 'Город не указан'
            ELSE 'Города Ленинградской области'
        END AS region,
        CASE
            WHEN a.days_exposition IS NULL THEN 5
            WHEN a.days_exposition < 0 THEN 6
            WHEN a.days_exposition <= 30 THEN 1
            WHEN a.days_exposition <= 90 THEN 2
            WHEN a.days_exposition <= 180 THEN 3
            ELSE 4
        END AS duration_group,
        a.last_price, f.total_area, f.rooms, f.balcony, f.floor, f.is_apartment
    FROM real_estate.advertisement AS a
    JOIN filtered_flats AS f ON a.id = f.id
    LEFT JOIN real_estate.city AS c ON f.city_id = c.city_id
    JOIN real_estate.type AS t ON f.type_id = t.type_id
    WHERE t.type = 'город'
      AND a.first_day_exposition >= DATE '2015-01-01'
      AND a.first_day_exposition < DATE '2019-01-01'
)
SELECT
    region,
    CASE duration_group
        WHEN 1 THEN '0–30 дней'
        WHEN 2 THEN '31–90 дней'
        WHEN 3 THEN '91–180 дней'
        WHEN 4 THEN '181+ дней'
        WHEN 5 THEN 'Срок не указан'
        ELSE 'Некорректный срок'
    END AS exposure_category,
    COUNT(*) AS listings,
    ROUND(COUNT(*)::numeric / NULLIF(SUM(COUNT(*)) OVER (PARTITION BY region), 0)
        * 100, 2) AS listings_share_pct,
    ROUND(AVG(last_price::numeric / NULLIF(total_area, 0))::numeric, 3) AS avg_price_per_sqm,
    ROUND(AVG(total_area)::numeric, 3) AS avg_total_area,
    PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY rooms) AS median_rooms,
    PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY floor) AS median_floor,
    PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY balcony) AS median_balcony,
    ROUND(AVG(is_apartment::numeric) * 100, 3) AS apartment_share_pct
FROM cohort
GROUP BY region, duration_group
ORDER BY region, duration_group;

-- 2. Сезонность публикаций и снятий когорты объявлений 2015–2018 годов.
-- Дата снятия может выходить за период публикации; это не календарь сделок.
WITH limits AS (
    SELECT
        PERCENTILE_DISC(0.99) WITHIN GROUP (ORDER BY total_area) AS area_max,
        PERCENTILE_DISC(0.99) WITHIN GROUP (ORDER BY rooms) AS rooms_max,
        PERCENTILE_DISC(0.99) WITHIN GROUP (ORDER BY balcony) AS balcony_max,
        PERCENTILE_DISC(0.01) WITHIN GROUP (ORDER BY ceiling_height) AS height_min,
        PERCENTILE_DISC(0.99) WITHIN GROUP (ORDER BY ceiling_height) AS height_max
    FROM real_estate.flats
), filtered_flats AS (
    SELECT f.*
    FROM real_estate.flats AS f
    CROSS JOIN limits AS l
    WHERE f.total_area > 0 AND f.total_area < l.area_max
      AND (f.rooms < l.rooms_max OR f.rooms IS NULL)
      AND (f.balcony < l.balcony_max OR f.balcony IS NULL)
      AND ((f.ceiling_height > l.height_min AND f.ceiling_height < l.height_max)
           OR f.ceiling_height IS NULL)
), cohort AS (
    SELECT a.first_day_exposition::date AS publication_date,
        a.days_exposition, a.last_price, f.total_area
    FROM real_estate.advertisement AS a
    JOIN filtered_flats AS f ON a.id = f.id
    JOIN real_estate.type AS t ON f.type_id = t.type_id
    WHERE t.type = 'город'
      AND a.first_day_exposition >= DATE '2015-01-01'
      AND a.first_day_exposition < DATE '2019-01-01'
), publications AS (
    SELECT
        EXTRACT(MONTH FROM publication_date)::integer AS month_number,
        COUNT(*) AS publication_count,
        ROUND(AVG(last_price::numeric / NULLIF(total_area, 0))::numeric, 3) AS avg_price,
        ROUND(AVG(total_area)::numeric, 3) AS avg_area
    FROM cohort
    GROUP BY month_number
), removals AS (
    SELECT
        EXTRACT(MONTH FROM publication_date + days_exposition::integer)::integer AS month_number,
        COUNT(*) AS removal_count,
        ROUND(AVG(last_price::numeric / NULLIF(total_area, 0))::numeric, 3) AS avg_price,
        ROUND(AVG(total_area)::numeric, 3) AS avg_area
    FROM cohort
    WHERE days_exposition IS NOT NULL AND days_exposition >= 0
    GROUP BY month_number
), months AS (
    SELECT generate_series(1, 12) AS month_number
)
SELECT
    m.month_number,
    COALESCE(p.publication_count, 0) AS publication_count,
    ROUND(COALESCE(p.publication_count, 0)::numeric
        / NULLIF(SUM(p.publication_count) OVER (), 0) * 100, 2) AS publication_share_pct,
    p.avg_price AS publication_avg_price_per_sqm,
    p.avg_area AS publication_avg_area,
    CASE WHEN p.publication_count > 0 THEN
        RANK() OVER (ORDER BY p.publication_count DESC NULLS LAST)
    END AS publication_rank,
    COALESCE(r.removal_count, 0) AS removal_count,
    ROUND(COALESCE(r.removal_count, 0)::numeric
        / NULLIF(SUM(r.removal_count) OVER (), 0) * 100, 2) AS removal_share_pct,
    r.avg_price AS removal_avg_price_per_sqm,
    r.avg_area AS removal_avg_area,
    CASE WHEN r.removal_count > 0 THEN
        RANK() OVER (ORDER BY r.removal_count DESC NULLS LAST)
    END AS removal_rank
FROM months AS m
LEFT JOIN publications AS p USING (month_number)
LEFT JOIN removals AS r USING (month_number)
ORDER BY m.month_number;
