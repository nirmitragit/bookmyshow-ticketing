-- Each statement below is an invalid write. The database must reject every one.
-- Run with: mysql --force < 05_constraint_checks.sql   (--force keeps going after each expected error).
-- Run after 01, 02 and 04.
USE bookmyshow;

-- 1. A seat cannot be held or booked without a booking. (CHECK chk_show_seats_state)
INSERT INTO show_seats (show_id, seat_id, status, booking_id) VALUES (2, 1, 'held', NULL);

-- 2. A seat cannot be attached to a booking for a different show. Booking 1 is for show 1, this seat is for show 2.
--    (composite FK to bookings (id, show_id))
UPDATE show_seats SET status = 'booked', booking_id = 1 WHERE show_id = 2 AND seat_id = 1;

-- 3. The same seat cannot appear twice in one show. (UNIQUE uq_show_seats_show_seat)
INSERT INTO show_seats (show_id, seat_id) VALUES (1, 1);

-- 4. A pending booking must have an expiry. (CHECK chk_bookings_pending_has_expiry)
INSERT INTO bookings (user_id, show_id, status, amount_paise, expires_at)
VALUES (1, 2, 'pending', 25000, NULL);

-- 5. The same payment reference from the provider cannot be stored twice. (UNIQUE uq_payments_provider_ref)
INSERT INTO payments (booking_id, provider, provider_payment_id, amount_paise, status)
VALUES (1, 'PayGate', 'pay_0001', 50000, 'succeeded');

-- 6. A webhook event that arrives twice is stored once. (UNIQUE uq_webhook_provider_event)
INSERT INTO payment_webhook_events (provider, event_id, event_type, payload)
VALUES ('PayGate', 'evt_1001', 'payment.captured', JSON_OBJECT('payment_id', 'pay_0001'));

-- 7. A price must be positive. (CHECK chk_show_prices_positive)
INSERT INTO show_prices (show_id, seat_category, price_paise) VALUES (2, 'premium', 0);

-- 8. A seat row cannot be booked by a booking that is not in the database. (FK fk_show_seats_booking)
UPDATE show_seats SET status = 'booked', booking_id = 999 WHERE id = 2;

-- 9. A held seat cannot be attached to a booking for a different show. Booking 2 is for show 1.
--    (composite FK to bookings (id, show_id))
UPDATE show_seats SET status = 'held', booking_id = 2 WHERE show_id = 2 AND seat_id = 2;

-- 10. A booking can be cancelled, but its status must still be one of the allowed values. (ENUM)
UPDATE bookings SET status = 'refunded' WHERE id = 1;

-- Final state: the good data is unchanged by the rejected writes above.
SELECT 'bookings' AS table_name, COUNT(*) AS rows_now FROM bookings
UNION ALL SELECT 'show_seats', COUNT(*) FROM show_seats
UNION ALL SELECT 'payments', COUNT(*) FROM payments
UNION ALL SELECT 'payment_webhook_events', COUNT(*) FROM payment_webhook_events;
