-- The locking flow for one booking, written out as SQL. Run after 01 and 02.
-- Rule: always lock show_seats rows in ascending id order, then the booking row. Every path follows this order,
-- so two transactions cannot wait on each other in a cycle (a deadlock).
USE bookmyshow;

-- Step 1: hold seats A4 (seat 4) and B1 (seat 5) for user 3 on show 1, for 5 minutes.
START TRANSACTION;

-- Lock the requested seat rows. Another request for the same seats waits here until this transaction ends.
SELECT id, status FROM show_seats
 WHERE show_id = 1 AND seat_id IN (4, 5)
 ORDER BY id
 FOR UPDATE;

-- The application checks that both rows say 'available'. If one does not, ROLLBACK and tell the user.
-- The guarded UPDATE below is a second check: it only changes rows that are still available.
INSERT INTO bookings (user_id, show_id, status, amount_paise, expires_at)
VALUES (3, 1, 'pending', 70000, DATE_ADD(NOW(), INTERVAL 5 MINUTE));
SET @booking_id = LAST_INSERT_ID();

UPDATE show_seats
   SET status = 'held', booking_id = @booking_id
 WHERE show_id = 1 AND seat_id IN (4, 5) AND status = 'available';
-- The application checks that this UPDATE changed exactly 2 rows (ROW_COUNT() = 2). If not, ROLLBACK.

COMMIT;

SELECT @booking_id AS held_booking_id;

-- Step 2: confirm the booking after the payment webhook arrives.
-- Lock the seats first (same order as step 1), then the booking.
START TRANSACTION;

SELECT id FROM show_seats WHERE booking_id = @booking_id ORDER BY id FOR UPDATE;
SELECT id, status, expires_at FROM bookings WHERE id = @booking_id FOR UPDATE;
-- The application checks: status = 'pending' and expires_at > NOW(). If not, ROLLBACK and refund the payment.

UPDATE show_seats SET status = 'booked' WHERE booking_id = @booking_id AND status = 'held';
UPDATE bookings   SET status = 'confirmed', expires_at = NULL WHERE id = @booking_id AND status = 'pending';
INSERT INTO payments (booking_id, provider, provider_payment_id, amount_paise, status)
VALUES (@booking_id, 'PayGate', 'pay_0002', 70000, 'succeeded');

COMMIT;

-- Step 3: a second user tries to hold seat A4 for the same show. The row lock makes it wait.
-- Once the first booking is confirmed, the seat is 'booked', so the guarded UPDATE changes 0 rows
-- and the application rolls back. The check below shows the seat state a second user would see.
SELECT ss.id, s.row_label, s.seat_number, ss.status, ss.booking_id
  FROM show_seats ss JOIN seats s ON s.id = ss.seat_id
 WHERE ss.show_id = 1 AND ss.seat_id IN (4, 5)
 ORDER BY ss.id;

-- Step 4: the timer that releases expired holds. It is run every minute.
-- Lock the seats of expired pending bookings first, then update both tables in one transaction.
START TRANSACTION;

SELECT ss.id
  FROM show_seats ss
  JOIN bookings b ON b.id = ss.booking_id
 WHERE b.status = 'pending' AND b.expires_at <= NOW()
 ORDER BY ss.id
 FOR UPDATE;

UPDATE show_seats
   SET status = 'available', booking_id = NULL
 WHERE booking_id IN (SELECT id FROM bookings WHERE status = 'pending' AND expires_at <= NOW());

UPDATE bookings
   SET status = 'expired'
 WHERE status = 'pending' AND expires_at <= NOW();

COMMIT;
