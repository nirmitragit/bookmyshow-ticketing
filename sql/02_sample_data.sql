-- Sample data for the P1 schema. Run after 01_schema.sql.
-- Ids are assigned in insert order, so the comments below match the rows created here.
USE bookmyshow;

INSERT INTO cities (name, state) VALUES
  ('Bengaluru', 'Karnataka'),          -- city 1
  ('Mumbai', 'Maharashtra');           -- city 2

INSERT INTO theatres (city_id, name, address) VALUES
  (1, 'Galaxy Cinemas Forum', 'Forum Mall, Koramangala, Bengaluru'),    -- theatre 1
  (2, 'Starlight Multiplex Phoenix', 'Phoenix Mall, Lower Parel, Mumbai'); -- theatre 2

INSERT INTO screens (theatre_id, name) VALUES
  (1, 'Screen 1'),   -- screen 1 (theatre 1)
  (1, 'Screen 2'),   -- screen 2 (theatre 1)
  (2, 'Screen 1');   -- screen 3 (theatre 2)

-- Screen 1: row A regular (seats 1-4), row B recliner (seats 1-4)
INSERT INTO seats (screen_id, row_label, seat_number, seat_category) VALUES
  (1, 'A', 1, 'regular'), (1, 'A', 2, 'regular'), (1, 'A', 3, 'regular'), (1, 'A', 4, 'regular'),
  (1, 'B', 1, 'recliner'), (1, 'B', 2, 'recliner'), (1, 'B', 3, 'recliner'), (1, 'B', 4, 'recliner');
-- Screen 2: row A regular (seats 1-2)
INSERT INTO seats (screen_id, row_label, seat_number, seat_category) VALUES
  (2, 'A', 1, 'regular'), (2, 'A', 2, 'regular');
-- Screen 3: row A regular (seats 1-4)
INSERT INTO seats (screen_id, row_label, seat_number, seat_category) VALUES
  (3, 'A', 1, 'regular'), (3, 'A', 2, 'regular'), (3, 'A', 3, 'regular'), (3, 'A', 4, 'regular');

INSERT INTO movies (title, language, duration_minutes, certificate) VALUES
  ('The Last Monsoon', 'Hindi', 128, 'UA'),   -- movie 1
  ('Starfall', 'English', 142, 'UA'),         -- movie 2
  ('Ek Raat', 'Hindi', 115, 'A');             -- movie 3

INSERT INTO shows (screen_id, movie_id, starts_at) VALUES
  (1, 1, '2026-12-20 10:30:00'),   -- show 1: Screen 1, The Last Monsoon
  (1, 2, '2026-12-20 14:00:00'),   -- show 2: Screen 1, Starfall
  (1, 3, '2026-12-20 18:30:00'),   -- show 3: Screen 1, Ek Raat
  (2, 2, '2026-12-20 12:00:00'),   -- show 4: Screen 2, Starfall
  (3, 3, '2026-12-20 11:00:00'),   -- show 5: Screen 3 (theatre 2), Ek Raat
  (1, 1, '2026-12-21 14:00:00');   -- show 6: Screen 1, The Last Monsoon, next day

-- Prices per show and seat category
INSERT INTO show_prices (show_id, seat_category, price_paise) VALUES
  (1, 'regular', 25000), (1, 'recliner', 45000),
  (2, 'regular', 25000), (2, 'recliner', 45000),
  (3, 'regular', 25000), (3, 'recliner', 45000),
  (4, 'regular', 25000),
  (5, 'regular', 25000),
  (6, 'regular', 25000), (6, 'recliner', 45000);

-- One inventory row per seat in each show's screen. The join takes each show's seats from its screen.
INSERT INTO show_seats (show_id, seat_id)
SELECT sh.id, se.id
FROM shows sh
JOIN seats se ON se.screen_id = sh.screen_id;

INSERT INTO users (name, email, phone) VALUES
  ('Asha Menon', 'asha@example.com', '+919800000001'),     -- user 1
  ('Rahul Verma', 'rahul@example.com', '+919800000002'),   -- user 2
  ('Priya Nair', 'priya@example.com', '+919800000003');    -- user 3

-- Booking 1: confirmed. Asha bought seats A1 and A2 for show 1 (2 x Rs 250).
INSERT INTO bookings (user_id, show_id, status, amount_paise, expires_at) VALUES
  (1, 1, 'confirmed', 50000, NULL);
-- Booking 2: pending. Rahul is holding seat A3 for show 1 until 21:00 on the 12th.
INSERT INTO bookings (user_id, show_id, status, amount_paise, expires_at) VALUES
  (2, 1, 'pending', 25000, '2026-12-12 21:00:00');

-- Seat states follow the bookings. The CHECK constraint rejects a held or booked seat with no booking.
UPDATE show_seats SET status = 'booked', booking_id = 1
 WHERE show_id = 1 AND seat_id IN (1, 2);
UPDATE show_seats SET status = 'held', booking_id = 2
 WHERE show_id = 1 AND seat_id = 3;

INSERT INTO payments (booking_id, provider, provider_payment_id, amount_paise, status) VALUES
  (1, 'PayGate', 'pay_0001', 50000, 'succeeded');

INSERT INTO payment_webhook_events (provider, event_id, event_type, payload, processed_at) VALUES
  ('PayGate', 'evt_1001', 'payment.captured',
   JSON_OBJECT('payment_id', 'pay_0001', 'booking_id', 1, 'amount_paise', 50000),
   '2026-12-12 20:05:00');
