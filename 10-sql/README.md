# 10 · SQL for application support

LAB Company uses an internal **Orders** app. Its data lives in a SQLite database (`orders.db`) with 2,000 customers, 200,000 orders, 180,000 payments, app users and an application log. These are six tickets an application support engineer gets about that app, solved with SQL: find the rows, understand the cause, fix the data safely, check the result.

| Script | What it does |
|---|---|
| `build_db.py` | Builds `orders.db` from a fixed seed, so every run gives the same data |
| `sql_scenarios.py N` | Breaks the data for ticket N, then prints every query and its real result, like a ticket work log |
| `sql_scenarios.py all` | Runs all six and saves the output in [`evidence/`](evidence/) |

Run it yourself: `python build_db.py && python sql_scenarios.py all` (Python 3 only, no extra packages). You can open `orders.db` in DB Browser for SQLite or any SQL client and run the same queries.

**Tables:** `customers`, `app_users`, `orders`, `payments`, `app_log`

## How I change data in production

1. `SELECT` with the exact `WHERE` first, and check the row count.
2. Back up the rows I am about to change (`CREATE TABLE backup_<ticket> AS SELECT ...`).
3. `UPDATE` / `DELETE` inside a transaction, with the same `WHERE`, and compare the rows affected with step 1.
4. `SELECT` again to verify, then `COMMIT`. Data fixes need the app owner's approval in the ticket.

## Tickets

### SQL-001 · "I can't log in to the Orders app"
- **Diagnosis:** the Windows account is fine, so I checked the app's own user table: `status = LOCKED`, `failed_logins = 5`.
- **Fix:** identity confirmed by phone, then `UPDATE app_users SET status='ACTIVE', failed_logins=0 WHERE username=? AND status='LOCKED'` in a transaction: 1 row affected.
- Evidence: [sql-001.txt](evidence/sql-001.txt)

### SQL-002 · "I paid, but my order still says waiting for payment"
- **Diagnosis:** `GROUP BY status` shows 37 orders in `PENDING_PAYMENT`. A `JOIN` with `payments` shows all 37 have a `CAPTURED` payment: the payment provider's callback never reached the app.
- **Fix:** backup table, then one `UPDATE` limited to pending orders that have a captured payment: 37 rows, 0 left. The 37 order IDs went to the developers for the callback bug.
- Evidence: [sql-002.txt](evidence/sql-002.txt)

### SQL-003 · "November revenue in the report is higher than the bank statement"
- **Diagnosis:** the report joins orders to payments. `GROUP BY order_id HAVING COUNT(*) > 1` finds 358 orders with two payment rows and the same `provider_ref`: payment retries, not second payments. The join counted those orders twice.
- **Fix:** gave Finance the correct figure (each order counted once) and both numbers side by side; report query and duplicate clean-up handed to the app team.
- Evidence: [sql-003.txt](evidence/sql-003.txt)

### SQL-004 · "Customers with no orders are missing from the follow-up list"
- **Diagnosis:** the list used `INNER JOIN`, which drops the 150 customers without orders. `LEFT JOIN ... HAVING COUNT(o.id) = 0` finds them.
- **Also:** `WHERE email = NULL` returns 0 rows; `WHERE email IS NULL` returns the 20 customers without an email.
- Evidence: [sql-004.txt](evidence/sql-004.txt)

### SQL-005 · "The customer screen takes ages to load"
- **Diagnosis:** `EXPLAIN QUERY PLAN` shows `SCAN orders`: the query reads all 200,000 rows to find one customer's orders.
- **Fix:** `CREATE INDEX ix_orders_customer ON orders(customer_id)` in the maintenance window. The plan becomes `SEARCH ... USING INDEX` and the query is about 70 times faster (17.5 ms to 0.23 ms, average of 50 runs).
- Evidence: [sql-005.txt](evidence/sql-005.txt)

### SQL-006 · "Something went wrong, reference req-778301"
- **Diagnosis:** the reference from the user's screenshot leads to one log line: `payment status unknown`. Counting errors per minute and service shows several payment provider timeouts in the same minutes.
- **Action:** not a single-user problem, so raised as a major incident to the payments team with the request IDs and times.
- Evidence: [sql-006.txt](evidence/sql-006.txt)

## SQL used

`SELECT`, `WHERE`, `ORDER BY`, `LIMIT`, `COUNT` / `SUM` / `ROUND`, `GROUP BY` + `HAVING`, `INNER JOIN` and `LEFT JOIN`, subqueries with `IN`, `IS NULL`, `UPDATE` in a transaction, `CREATE TABLE AS SELECT` for backups, `CREATE INDEX`, `EXPLAIN QUERY PLAN`, parameterised queries.
