Written for: engineers reviewing this submission.

# P1: Schema, normal forms and locking

The schema is in [sql/01_schema.sql](../sql/01_schema.sql). Sample rows are in [sql/02_sample_data.sql](../sql/02_sample_data.sql). The constraint tests are in [sql/05_constraint_checks.sql](../sql/05_constraint_checks.sql). Everything runs on MySQL 8.0 (checked on `mysql:8.0`).

## 1. Entities

The nouns in the brief, and what happened to each:

| Noun | Becomes | Why |
|---|---|---|
| Theatre | `theatres` | Has a name, address and city. |
| City | `cities` | Several theatres share one city. Storing the city name on each theatre would repeat it. |
| Screen | `screens` | A theatre has several screens, and each screen has its own seats and show times. |
| Seat | `seats` | Each physical seat has a row, a number and a category. |
| Movie | `movies` | A title is shown in many shows, so it is stored once. |
| Show | `shows` | The event the brief is about: one movie, on one screen, at one start time. |
| Show price | `show_prices` | Price depends on the show and the seat category. It is not a property of a seat. |
| Show seat | `show_seats` | One row per seat per show. Seat availability is per show, so this is the lock target. |
| User | `users` | Has name, email and phone. |
| Booking | `bookings` | A customer's order for seats at one show. Has a status and, while pending, an expiry. |
| Payment | `payments` | Money received for a booking. The provider's reference is unique. |
| Webhook event | `payment_webhook_events` | Each webhook delivery from the payment provider. Stored so that a repeat delivery can be recognised. |
| Hold | not a table | A hold is a pending booking. Its seats have status `held` and its expiry is on the booking. |
| Seat category | a column (`seats.seat_category`, `show_prices.seat_category`) | Three values only (`regular`, `premium`, `recliner`). Not worth a table. |

## 2. Tables and keys

| Table | Primary key | Other keys | Columns |
|---|---|---|---|
| `cities` | `id` | unique (`name`, `state`) | name, state |
| `theatres` | `id` | `city_id` → cities; unique (`city_id`, `name`) | name, address |
| `screens` | `id` | `theatre_id` → theatres; unique (`theatre_id`, `name`) | name |
| `seats` | `id` | `screen_id` → screens; unique (`screen_id`, `row_label`, `seat_number`) | row_label, seat_number, seat_category |
| `movies` | `id` | | title, language, duration_minutes, certificate |
| `shows` | `id` | `screen_id` → screens, `movie_id` → movies; unique (`screen_id`, `starts_at`) | starts_at |
| `show_prices` | (`show_id`, `seat_category`) | `show_id` → shows | price_paise |
| `show_seats` | `id` | unique (`show_id`, `seat_id`); `seat_id` → seats; (`booking_id`, `show_id`) → bookings | status, booking_id |
| `users` | `id` | unique `email`, unique `phone` | name, email, phone |
| `bookings` | `id` | `user_id` → users, `show_id` → shows; unique (`id`, `show_id`) | status, amount_paise, expires_at, created_at |
| `payments` | `id` | `booking_id` → bookings; unique (`provider`, `provider_payment_id`) | provider, provider_payment_id, amount_paise, status, created_at |
| `payment_webhook_events` | `id` | unique (`provider`, `event_id`) | event_type, payload (JSON), received_at, processed_at |

Money is `INT UNSIGNED` in paise, so there are no floats. Timestamps are `DATETIME`. Show times are stored as the theatre's local time with no time zone, so a show's date is the calendar date it starts on. `bookings.created_at` uses the database clock (set the session time zone to UTC).

## 3. Cardinality

| Relationship | Cardinality | Where the foreign key sits |
|---|---|---|
| City → theatre | 1:M | `theatres.city_id` (the many side) |
| Theatre → screen | 1:M | `screens.theatre_id` |
| Screen → seat | 1:M | `seats.screen_id` |
| Screen → show | 1:M | `shows.screen_id` |
| Movie → show | 1:M | `shows.movie_id` |
| Show → show price | 1:M (one per seat category) | `show_prices.show_id`, which is also part of its key |
| Show ↔ seat | M:N, with a per-show status | `show_seats` is the mapping table. It also holds the status, so it is a full entity. |
| User → booking | 1:M | `bookings.user_id` |
| Show → booking | 1:M | `bookings.show_id` |
| Booking → show seat | 1:M (a booking has several seats, a seat row belongs to at most one booking) | `show_seats.booking_id` (the many side) |
| Booking → payment | 1:M (a retry can create another payment) | `payments.booking_id` |

Theatre is not stored on `shows`. A show reaches its theatre through its screen (`shows → screens → theatres`). Storing it twice would allow a show to name one theatre and sit on a screen of another.

## 4. ER diagram

```mermaid
erDiagram
  cities ||--o{ theatres : "has"
  theatres ||--o{ screens : "has"
  screens ||--o{ seats : "has"
  screens ||--o{ shows : "hosts"
  movies ||--o{ shows : "is shown as"
  shows ||--o{ show_prices : "priced by"
  shows ||--o{ show_seats : "has inventory"
  seats ||--o{ show_seats : "is inventory for"
  users ||--o{ bookings : "makes"
  shows ||--o{ bookings : "sold for"
  bookings |o--o{ show_seats : "holds"
  bookings ||--o{ payments : "paid by"
```

## 5. Normal forms

**1NF.** Every column holds one value. A seat is stored as `row_label` plus `seat_number`, not as "A4". Shows are rows, not columns per date. The one exception is `payment_webhook_events.payload`, which is a JSON document. It is stored as received and never searched by its parts, so it does not break 1NF in practice.

**2NF.** Every non-key column depends on the whole key. Only two tables have composite keys. `show_prices` has (`show_id`, `seat_category`), and its price depends on both. `show_seats` is keyed by `id`, and (`show_id`, `seat_id`) is a unique key, so there are no partial dependencies.

**3NF.** No non-key column depends on another non-key column. Each fact is stored once:
- `theatre` is reached through `screen`, so it is not repeated on `shows`.
- `seat_category` belongs to the seat, so `show_seats` does not repeat it.
- A user's name lives only in `users`.

Two places bend 3NF on purpose:
- **`bookings.amount_paise`** can be recomputed from `show_prices` and the booking's seats. It is stored as a snapshot because prices can change later, and a booking's price must stay as it was when it was made.
- **`show_seats.status`** can be derived from `bookings.status`. It is stored so the lock check reads one row. The CHECK constraint keeps it consistent with `booking_id`, and the booking code changes both in one transaction.

**BCNF.** Every table is in BCNF except `show_seats`. In `show_seats`, `booking_id` determines `show_id`. A seat's booking is for the same show as the seat, so `show_id` follows from `booking_id`. `booking_id` is not a candidate key, so this is a BCNF violation, although it satisfies 3NF because `show_id` is part of a candidate key.

I kept the violation on purpose. The composite foreign key (`booking_id`, `show_id`) → `bookings` is what makes a seat from show 2 attached to a show 1 booking impossible, and it is checked by the database. The alternative is a `booking_seats` table with a trigger that checks the show. That gives full BCNF but moves the rule into a trigger that can be bypassed. The cost is a small amount of redundancy in `show_seats`.

Every other table is in BCNF. Each determinant is a candidate key: `id`, or a unique key (for example `(provider, provider_payment_id)` or `(show_id, seat_id)`).

## 6. Locking strategy

**Pessimistic locking with row locks.** The request locks the `show_seats` rows it needs with `SELECT ... FOR UPDATE`, checks their status, then updates them, all in one transaction. See [sql/04_booking_flow.sql](../sql/04_booking_flow.sql).

Why pessimistic:
- A popular show has many users aiming at the same few seats. Under optimistic locking (a `version` column, retry when it changes), most of those writes would fail and retry together. Pessimistic locking queues them instead.
- Users are slow between steps (they choose seats, then pay). A short row lock is held only for the duration of one transaction, not across the payment.

Protections, in layers:
1. **Row lock.** Another request for the same seat waits until the first commits.
2. **Status check under the lock.** The status is read with `FOR UPDATE`, so it is the latest committed value, not an old snapshot.
3. **Guarded update.** `UPDATE ... WHERE status = 'available'`, then check that the row count is the number of seats requested. This still protects if the check in code is skipped.
4. **CHECK and foreign keys** reject a held or booked seat with no booking, and a seat attached to another show's booking.

**Deadlocks.** Every path locks `show_seats` rows in ascending `id` order, then the `bookings` row. Two transactions that want the same seats therefore take the locks in the same order and cannot wait on each other in a cycle. The timer that releases holds follows the same order.

**Lost holds.** A hold is a pending booking with `expires_at`. A timer runs every minute and, in one transaction, sets the seats of expired pending bookings back to `available` and marks the bookings `expired`. A seat can stay held for up to a minute after its hold expires. This is the trade-off for not checking expiry on every read.

**Isolation level.** InnoDB defaults to REPEATABLE READ. The locking reads (`FOR UPDATE`) always read the latest committed row, so the default level is enough. I did not use SERIALIZABLE, because it would add locks to ordinary reads, and the row locks already prevent double booking.

## 7. Sample rows

The full sample is in [sql/02_sample_data.sql](../sql/02_sample_data.sql). Excerpts, as the database returns them:

**`cities`**
```
| id | name      | state       |
|  1 | Bengaluru | Karnataka   |
|  2 | Mumbai    | Maharashtra |
```

**`theatres`**
```
| id | city_id | name                        | address                            |
|  1 |       1 | Galaxy Cinemas Forum        | Forum Mall, Koramangala, Bengaluru |
|  2 |       2 | Starlight Multiplex Phoenix | Phoenix Mall, Lower Parel, Mumbai  |
```

**`screens`**
```
| id | theatre_id | name     |
|  1 |          1 | Screen 1 |
|  2 |          1 | Screen 2 |
|  3 |          2 | Screen 1 |
```

**`seats`** (screen 1 only)
```
| id | screen_id | row_label | seat_number | seat_category |
|  1 |         1 | A         |           1 | regular       |
|  4 |         1 | A         |           4 | regular       |
|  5 |         1 | B         |           1 | recliner      |
```

**`movies`**
```
| id | title            | language | duration_minutes | certificate |
|  1 | The Last Monsoon | Hindi    |              128 | UA          |
|  2 | Starfall         | English  |              142 | UA          |
|  3 | Ek Raat          | Hindi    |              115 | A           |
```

**`shows`**
```
| id | screen_id | movie_id | starts_at           |
|  1 |         1 |        1 | 2026-12-20 10:30:00 |
|  2 |         1 |        2 | 2026-12-20 14:00:00 |
|  3 |         1 |        3 | 2026-12-20 18:30:00 |
|  4 |         2 |        2 | 2026-12-20 12:00:00 |
|  5 |         3 |        3 | 2026-12-20 11:00:00 |
|  6 |         1 |        1 | 2026-12-21 14:00:00 |
```

**`show_prices`** (show 1)
```
| show_id | seat_category | price_paise |
|       1 | regular       |       25000 |
|       1 | recliner      |       45000 |
```

**`bookings`**
```
| id | user_id | show_id | status    | amount_paise | expires_at          |
|  1 |       1 |       1 | confirmed |        50000 | NULL                |
|  2 |       2 |       1 | pending   |        25000 | 2026-12-12 21:00:00 |
|  3 |       3 |       1 | confirmed |        70000 | NULL                |
```

**`show_seats`** (show 1, the first eight seats)
```
| id | show_id | seat_id | status    | booking_id |
|  1 |       1 |       1 | booked    |          1 |
|  2 |       1 |       2 | booked    |          1 |
|  3 |       1 |       3 | held      |          2 |
|  4 |       1 |       4 | booked    |          3 |
|  5 |       1 |       5 | booked    |          3 |
|  6 |       1 |       6 | available |       NULL |
|  7 |       1 |       7 | available |       NULL |
|  8 |       1 |       8 | available |       NULL |
```

**`payments`**
```
| id | booking_id | provider | provider_payment_id | amount_paise | status    |
|  1 |          1 | PayGate  | pay_0001            |        50000 | succeeded |
|  2 |          3 | PayGate  | pay_0002            |        70000 | succeeded |
```

**`payment_webhook_events`**
```
| id | provider | event_id | event_type       | processed_at        |
|  1 | PayGate  | evt_1001 | payment.captured | 2026-12-12 20:05:00 |
```

Rows for `users` and the sample `show_seats` counts are in the sample file. Booking 2 is a live hold that expires at 21:00. Booking 3 is from the booking-flow test in `04_booking_flow.sql`, which ran after the sample data was loaded.

## 8. P2: shows on a date at a theatre

The query is in [sql/03_p2_shows_on_date.sql](../sql/03_p2_shows_on_date.sql). With `@theatre_id = 1` and `@show_date = '2026-12-20'` it returns:

```
| title            | language | screen_name | show_time | show_id |
| Ek Raat          | Hindi    | Screen 1    | 18:30     |       3 |
| Starfall         | English  | Screen 2    | 12:00     |       4 |
| Starfall         | English  | Screen 1    | 14:00     |       2 |
| The Last Monsoon | Hindi    | Screen 1    | 10:30     |       1 |
```

The second query in the same file groups the times by movie, which matches the date-picker screenshot:

```
| title            | language | show_times   |
| Ek Raat          | Hindi    | 18:30        |
| Starfall         | English  | 12:00, 14:00 |
| The Last Monsoon | Hindi    | 10:30        |
```

**Why the query is shaped this way.** The date filter is a range on `starts_at` (`>= date` and `< date + 1 day`), not `DATE(starts_at) = date`. Wrapping the column in `DATE()` would stop the database from using an index on it. The theatre is reached by joining `screens` and `theatres`, which keeps the theatre off `shows`.

**Indexing.** The unique key `(screen_id, starts_at)` on `shows` serves the range search for each screen. At this sample size (6 shows) the optimizer reads the whole `shows` table, which is cheaper than using an index. At production size, the expected plan is: read the theatre's screens, then use `(screen_id, starts_at)` for each screen's date range. I did not measure this at scale. The query runs correctly on the sample data.

## 9. Verification

Run on `mysql:8.0` in Docker:
- `01_schema.sql` and `02_sample_data.sql` load with no errors.
- `03_p2_shows_on_date.sql` returns the rows above.
- `04_booking_flow.sql` holds seats 4 and 5 for booking 3, confirms it, and the seats show `booked`.
- `05_constraint_checks.sql` produces an error on each of its 10 invalid writes. The errors are a CHECK constraint (3819, three times), a foreign key (1452, three times), a unique key (1062, three times), and an ENUM value that is not allowed (1265, once). Each error names the constraint or column it failed on.

## 10. Limits and what I would do next

- The schema holds one currency (INR) and one timezone for show times.
- `show_seats` is not in BCNF (see section 5). The trade-off is stated there.
- `ends_at` for a show is not stored. It is `starts_at` plus the movie's duration plus the cleaning gap, and it would need a rule for cleaning time, which the brief does not give.
- The hold timer releases seats up to a minute late. A stricter version would check expiry in the hold path too.
- The brief's Redis holds and the load test are not in this submission. This submission covers P1 and P2 only.
