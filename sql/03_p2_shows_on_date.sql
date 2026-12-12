-- P2: all shows at one theatre on one date, with their show timings.
-- Run after 01_schema.sql and 02_sample_data.sql.
USE bookmyshow;

-- Inputs. Change these two values to query another theatre or date.
SET @theatre_id = 1;
SET @show_date  = '2026-12-20';

-- Version 1: one row per show, in the order the screen shows them.
SELECT
  m.title,
  m.language,
  sc.name                          AS screen_name,
  TIME_FORMAT(sh.starts_at, '%H:%i') AS show_time,
  sh.id                            AS show_id
FROM shows sh
JOIN screens  sc ON sc.id = sh.screen_id
JOIN theatres t  ON t.id  = sc.theatre_id
JOIN movies   m  ON m.id  = sh.movie_id
WHERE t.id = @theatre_id
  AND sh.starts_at >= @show_date
  AND sh.starts_at <  DATE_ADD(@show_date, INTERVAL 1 DAY)
ORDER BY m.title, sh.starts_at;

-- Version 2: one row per movie, with its timings in a list, as the date-picker page shows them.
SELECT
  m.title,
  m.language,
  GROUP_CONCAT(TIME_FORMAT(sh.starts_at, '%H:%i') ORDER BY sh.starts_at SEPARATOR ', ') AS show_times
FROM shows sh
JOIN screens  sc ON sc.id = sh.screen_id
JOIN theatres t  ON t.id  = sc.theatre_id
JOIN movies   m  ON m.id  = sh.movie_id
WHERE t.id = @theatre_id
  AND sh.starts_at >= @show_date
  AND sh.starts_at <  DATE_ADD(@show_date, INTERVAL 1 DAY)
GROUP BY m.id, m.title, m.language
ORDER BY m.title;
