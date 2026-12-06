const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { PGlite } = require('@electric-sql/pglite');

async function main() {
  const db = new PGlite();
  try {
    await db.exec(`
      CREATE SCHEMA real_estate;
      CREATE TABLE real_estate.city (city_id integer PRIMARY KEY, city text);
      CREATE TABLE real_estate.type (type_id integer PRIMARY KEY, type text);
      CREATE TABLE real_estate.flats (
        id integer PRIMARY KEY, city_id integer REFERENCES real_estate.city,
        type_id integer REFERENCES real_estate.type, total_area numeric,
        rooms integer, balcony integer, ceiling_height numeric,
        floor integer, is_apartment integer
      );
      CREATE TABLE real_estate.advertisement (
        id integer PRIMARY KEY REFERENCES real_estate.flats,
        first_day_exposition date, days_exposition numeric, last_price bigint
      );
      INSERT INTO real_estate.city VALUES (1, 'Санкт-Петербург'), (2, 'Всеволожск');
      INSERT INTO real_estate.type VALUES (1, 'город'), (2, 'посёлок');
      INSERT INTO real_estate.flats
      SELECT i, CASE WHEN i IN (10,30,60) THEN 1 ELSE 2 END,
        CASE WHEN i = 70 THEN 2 ELSE 1 END,
        i, i % 5, i % 4, 2 + i::numeric / 100, 3, 0
      FROM generate_series(1,100) AS s(i);
      UPDATE real_estate.flats SET rooms = 2 WHERE id IN (10,20,30,40,50,60,70,90);
      INSERT INTO real_estate.advertisement VALUES
        (10, '2015-01-10', 30, 1000001),
        (20, '2015-03-01', 31, 2000002),
        (30, '2018-12-20', 30, 3000003),
        (40, '2015-02-01', NULL, 4000004),
        (50, '2014-12-31', 60, 5000005),
        (60, '2016-01-01', 181, 12000006),
        (70, '2015-05-01', 10, 7000007),
        (90, '2015-09-01', -1, 9000009),
        (100, '2015-10-01', 100, 10000010);
    `);
    const sql = fs.readFileSync(path.join(__dirname, '../sql/analysis.sql'), 'utf8');
    const results = await db.exec(sql);
    assert.equal(results.length, 2);
    const [activity, season] = results.map(r => r.rows);
    assert.equal(activity.reduce((sum, r) => sum + Number(r.listings), 0), 6);
    const cityFast = activity.find(r => r.region === 'Санкт-Петербург' && r.exposure_category === '0–30 дней');
    assert.equal(Number(cityFast.listings), 2);
    assert.equal(Number(cityFast.listings_share_pct), 66.67);
    assert.equal(Number(cityFast.avg_price_per_sqm), 100000.1);
    assert.equal(Number(cityFast.median_rooms), 2);
    assert.equal(Number(activity.find(r => r.exposure_category === 'Срок не указан').listings), 1);
    assert.equal(Number(activity.find(r => r.exposure_category === 'Некорректный срок').listings), 1);
    assert.equal(season.length, 12);
    assert.deepEqual(season.map(r => Number(r.month_number)), Array.from({length:12}, (_,i) => i+1));
    assert.equal(season.reduce((sum, r) => sum + Number(r.publication_count), 0), 6);
    assert.equal(season.reduce((sum, r) => sum + Number(r.removal_count), 0), 4);
    assert.equal(Number(season[0].publication_count), 2);
    assert.equal(Number(season[0].removal_count), 1); // Removal in January 2019 is retained.
    assert.equal(Number(season[2].publication_count), 1);
    assert.equal(Number(season[2].removal_count), 0); // Publication-only month is retained.
    assert.equal(Number(season[3].publication_count), 0);
    assert.equal(Number(season[3].removal_count), 1); // Removal-only month is retained.
    assert.equal(Number(season[6].publication_count), 0);
    assert.equal(season[6].publication_rank, null);
    assert.equal(Number(season[0].publication_rank), 1);

    // Zero area must not cause division by zero.
    await db.exec('UPDATE real_estate.flats SET total_area = 0 WHERE id = 10;');
    const withoutZeroArea = await db.exec(sql);
    assert.equal(withoutZeroArea[0].rows.reduce((s, r) => s + Number(r.listings), 0), 5);

    await db.exec('TRUNCATE real_estate.advertisement;');
    const empty = await db.exec(sql);
    assert.equal(empty[0].rows.length, 0);
    assert.equal(empty[1].rows.length, 12);
    assert.ok(empty[1].rows.every(r => Number(r.publication_count) === 0 && r.publication_share_pct === null));
    assert.ok(empty[1].rows.every(r => Number(r.removal_count) === 0 && r.removal_share_pct === null));
    console.log('PASS: both queries; cohort filters, percentiles, categories, numeric prices, all 12 months, unknown/negative durations, zero area and empty cohort.');
  } finally { await db.close(); }
}
main().catch(error => { console.error(error); process.exitCode = 1; });
