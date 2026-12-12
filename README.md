# BookMyShow ticketing: P1 and P2

Written for: engineers reviewing this submission.

This submission covers the schema (P1) and the shows-by-date query (P2). Everything is MySQL 8.0 SQL and has been run against `mysql:8.0`.

- **P1, schema:** [docs/schema.md](docs/schema.md) lists the entities, tables, keys, cardinality, normal forms, locking strategy and sample rows. The DDL is in [sql/01_schema.sql](sql/01_schema.sql).
- **P2, query:** [sql/03_p2_shows_on_date.sql](sql/03_p2_shows_on_date.sql).

## Files

| File | What it does |
|---|---|
| `sql/01_schema.sql` | Creates the `bookmyshow` database and all 12 tables |
| `sql/02_sample_data.sql` | Loads two cities, three theatres, three movies, six shows, seats, prices, users, bookings, a payment and a webhook event |
| `sql/03_p2_shows_on_date.sql` | P2: shows at one theatre on one date, with timings (two versions) |
| `sql/04_booking_flow.sql` | Hold, confirm and expiry timer, written as transactions with the row locks shown |
| `sql/05_constraint_checks.sql` | Ten invalid writes that the database must reject |
| `docs/schema.md` | The design write-up |

## Run it

You need MySQL 8.0.16 or later, because CHECK constraints are enforced from that version.

With Docker:

```bash
docker run -d --name bms-mysql -e MYSQL_ROOT_PASSWORD=root -p 3308:3306 mysql:8.0
docker exec -i -e MYSQL_PWD=root bms-mysql mysql -uroot < sql/01_schema.sql
docker exec -i -e MYSQL_PWD=root bms-mysql mysql -uroot < sql/02_sample_data.sql
docker exec -i -e MYSQL_PWD=root bms-mysql mysql -uroot --table bookmyshow < sql/03_p2_shows_on_date.sql
```

To check the constraints (each statement is expected to fail):

```bash
docker exec -i -e MYSQL_PWD=root bms-mysql mysql -uroot --force < sql/05_constraint_checks.sql
```

Scripts 04 and 05 change the sample data. To start again, drop the database and re-run 01 and 02:

```bash
docker exec -i -e MYSQL_PWD=root bms-mysql mysql -uroot -e "DROP DATABASE bookmyshow"
```

## Summary of the design

- Each seat in each show has its own row in `show_seats`. That row is what gets locked, so two people can't buy the same seat.
- Holds are pending bookings with an expiry. A timer releases them.
- Locks are always taken in the same order (seat rows by id, then the booking), so transactions don't deadlock.
- The database itself rejects bad states: a held seat with no booking, a seat attached to another show's booking, a duplicate payment reference, and a duplicate webhook event.

The trade-offs, including the one table that is not in BCNF, are in [docs/schema.md](docs/schema.md).

## Not in this submission

The brief also asks for Redis-based holds, a payment webhook handler, and a load test. This submission covers P1 and P2 only, as the task list specifies.
