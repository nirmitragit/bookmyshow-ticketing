-- P1: schema for a ticketing platform. Runs on MySQL 8.0.16 or later (CHECK constraints are enforced).
-- Every table uses InnoDB, so row locks (SELECT ... FOR UPDATE) and foreign keys work.

CREATE DATABASE IF NOT EXISTS bookmyshow
  CHARACTER SET utf8mb4
  COLLATE utf8mb4_0900_ai_ci;
USE bookmyshow;

-- Locations -------------------------------------------------------------------

CREATE TABLE cities (
  id     INT UNSIGNED NOT NULL AUTO_INCREMENT,
  name   VARCHAR(100) NOT NULL,
  state  VARCHAR(100) NOT NULL,
  PRIMARY KEY (id),
  UNIQUE KEY uq_cities_name_state (name, state)
) ENGINE = InnoDB;

CREATE TABLE theatres (
  id       INT UNSIGNED NOT NULL AUTO_INCREMENT,
  city_id  INT UNSIGNED NOT NULL,
  name     VARCHAR(150) NOT NULL,
  address  VARCHAR(255) NOT NULL,
  PRIMARY KEY (id),
  UNIQUE KEY uq_theatres_city_name (city_id, name),
  CONSTRAINT fk_theatres_city FOREIGN KEY (city_id) REFERENCES cities (id)
) ENGINE = InnoDB;

CREATE TABLE screens (
  id          INT UNSIGNED NOT NULL AUTO_INCREMENT,
  theatre_id  INT UNSIGNED NOT NULL,
  name        VARCHAR(50)  NOT NULL,
  PRIMARY KEY (id),
  UNIQUE KEY uq_screens_theatre_name (theatre_id, name),
  CONSTRAINT fk_screens_theatre FOREIGN KEY (theatre_id) REFERENCES theatres (id)
) ENGINE = InnoDB;

-- Physical layout: one row per seat in a screen.
CREATE TABLE seats (
  id             INT UNSIGNED NOT NULL AUTO_INCREMENT,
  screen_id      INT UNSIGNED NOT NULL,
  row_label      VARCHAR(4)   NOT NULL,
  seat_number    SMALLINT UNSIGNED NOT NULL,
  seat_category  ENUM('regular', 'premium', 'recliner') NOT NULL,
  PRIMARY KEY (id),
  UNIQUE KEY uq_seats_position (screen_id, row_label, seat_number),
  CONSTRAINT fk_seats_screen FOREIGN KEY (screen_id) REFERENCES screens (id)
) ENGINE = InnoDB;

-- Catalogue -------------------------------------------------------------------

CREATE TABLE movies (
  id                INT UNSIGNED NOT NULL AUTO_INCREMENT,
  title             VARCHAR(200) NOT NULL,
  language          VARCHAR(40)  NOT NULL,
  duration_minutes  SMALLINT UNSIGNED NOT NULL,
  certificate       VARCHAR(5)   NOT NULL,
  PRIMARY KEY (id)
) ENGINE = InnoDB;

-- A show is one movie on one screen at one start time.
-- The theatre is reached through screens; it is not stored here, so it cannot disagree with the screen.
CREATE TABLE shows (
  id         BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  screen_id  INT UNSIGNED NOT NULL,
  movie_id   INT UNSIGNED NOT NULL,
  starts_at  DATETIME NOT NULL,
  PRIMARY KEY (id),
  UNIQUE KEY uq_shows_screen_start (screen_id, starts_at),
  KEY ix_shows_movie (movie_id),
  CONSTRAINT fk_shows_screen FOREIGN KEY (screen_id) REFERENCES screens (id),
  CONSTRAINT fk_shows_movie  FOREIGN KEY (movie_id)  REFERENCES movies (id)
) ENGINE = InnoDB;

-- Price depends on the show and the seat category, not on the individual seat.
CREATE TABLE show_prices (
  show_id        BIGINT UNSIGNED NOT NULL,
  seat_category  ENUM('regular', 'premium', 'recliner') NOT NULL,
  price_paise    INT UNSIGNED NOT NULL,
  PRIMARY KEY (show_id, seat_category),
  CONSTRAINT fk_show_prices_show FOREIGN KEY (show_id) REFERENCES shows (id),
  CONSTRAINT chk_show_prices_positive CHECK (price_paise > 0)
) ENGINE = InnoDB;

-- Customers and orders --------------------------------------------------------

CREATE TABLE users (
  id     BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  name   VARCHAR(100) NOT NULL,
  email  VARCHAR(255) NOT NULL,
  phone  VARCHAR(20)  NOT NULL,
  PRIMARY KEY (id),
  UNIQUE KEY uq_users_email (email),
  UNIQUE KEY uq_users_phone (phone)
) ENGINE = InnoDB;

-- A booking is the customer's order for seats at one show.
-- expires_at is set while the booking is pending. A timer releases its seats when it passes.
CREATE TABLE bookings (
  id            BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  user_id       BIGINT UNSIGNED NOT NULL,
  show_id       BIGINT UNSIGNED NOT NULL,
  status        ENUM('pending', 'confirmed', 'cancelled', 'expired') NOT NULL,
  amount_paise  INT UNSIGNED NOT NULL,   -- snapshot of the prices at booking time
  expires_at    DATETIME NULL,
  created_at    DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  -- Lets show_seats reference (booking, show) together, so a seat cannot point at a booking for another show.
  UNIQUE KEY uq_bookings_id_show (id, show_id),
  KEY ix_bookings_user (user_id),
  KEY ix_bookings_status_expiry (status, expires_at),
  CONSTRAINT fk_bookings_user FOREIGN KEY (user_id) REFERENCES users (id),
  CONSTRAINT fk_bookings_show FOREIGN KEY (show_id) REFERENCES shows (id),
  CONSTRAINT chk_bookings_pending_has_expiry CHECK (
    status <> 'pending' OR expires_at IS NOT NULL
  )
) ENGINE = InnoDB;

-- The inventory table. One row per (show, seat). This is the table the locks are taken on.
-- A seat is held or booked only while it belongs to a booking for this same show.
CREATE TABLE show_seats (
  id          BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  show_id     BIGINT UNSIGNED NOT NULL,
  seat_id     INT UNSIGNED NOT NULL,
  status      ENUM('available', 'held', 'booked') NOT NULL DEFAULT 'available',
  booking_id  BIGINT UNSIGNED NULL,
  PRIMARY KEY (id),
  UNIQUE KEY uq_show_seats_show_seat (show_id, seat_id),
  KEY ix_show_seats_booking (booking_id),
  CONSTRAINT fk_show_seats_show    FOREIGN KEY (show_id) REFERENCES shows (id),
  CONSTRAINT fk_show_seats_seat    FOREIGN KEY (seat_id) REFERENCES seats (id),
  CONSTRAINT fk_show_seats_booking FOREIGN KEY (booking_id, show_id) REFERENCES bookings (id, show_id),
  CONSTRAINT chk_show_seats_state CHECK (
       (status = 'available' AND booking_id IS NULL)
    OR (status IN ('held', 'booked') AND booking_id IS NOT NULL)
  )
) ENGINE = InnoDB;

-- Payments and webhooks -------------------------------------------------------

CREATE TABLE payments (
  id                    BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  booking_id            BIGINT UNSIGNED NOT NULL,
  provider              VARCHAR(30)  NOT NULL,
  provider_payment_id   VARCHAR(100) NOT NULL,
  amount_paise         INT UNSIGNED NOT NULL,
  status                ENUM('succeeded', 'failed', 'refunded') NOT NULL,
  created_at            DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  UNIQUE KEY uq_payments_provider_ref (provider, provider_payment_id),
  KEY ix_payments_booking (booking_id),
  CONSTRAINT fk_payments_booking FOREIGN KEY (booking_id) REFERENCES bookings (id)
) ENGINE = InnoDB;

-- Every webhook delivery is stored once. A provider that resends the same event hits the unique key.
CREATE TABLE payment_webhook_events (
  id            BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  provider      VARCHAR(30)  NOT NULL,
  event_id      VARCHAR(100) NOT NULL,
  event_type    VARCHAR(60)  NOT NULL,
  payload       JSON NOT NULL,
  received_at   DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  processed_at  DATETIME NULL,
  PRIMARY KEY (id),
  UNIQUE KEY uq_webhook_provider_event (provider, event_id)
) ENGINE = InnoDB;
