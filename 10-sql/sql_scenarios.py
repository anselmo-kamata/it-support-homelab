"""
Application support incidents on the Orders database (orders.db, built by build_db.py).
Each scenario breaks the data the way it happens in real life, then works the ticket:
every query is printed with its real result, like a ticket work log.
    python sql_scenarios.py 1        # one scenario
    python sql_scenarios.py all      # all of them, writes evidence/sql-00N.txt
"""
import os, sqlite3, sys, time

HERE = os.path.dirname(os.path.abspath(__file__))
DB = os.path.join(HERE, "orders.db")


def show(con, sql, params=(), limit=12):
    """Print the query and its result as a small table."""
    print("sql> " + " ".join(sql.split()))
    cur = con.execute(sql, params)
    if cur.description is None:
        print(f"     ({cur.rowcount} row(s) affected)\n" if cur.rowcount >= 0 else "     (done)\n")
        return None
    cols = [d[0] for d in cur.description]
    rows = cur.fetchall()
    widths = [max(len(str(c)), *(len(str(r[i])) for r in rows[:limit])) if rows else len(str(c)) for i, c in enumerate(cols)]
    print("     " + " | ".join(str(c).ljust(w) for c, w in zip(cols, widths)))
    print("     " + "-+-".join("-" * w for w in widths))
    for r in rows[:limit]:
        print("     " + " | ".join(str(v).ljust(w) for v, w in zip(r, widths)))
    if len(rows) > limit:
        print(f"     ... {len(rows) - limit} more row(s)")
    print()
    return rows


def note(text):
    print("# " + text + "\n")


# ---------------------------------------------------------------- SQL-001
def s1(con):
    con.execute("UPDATE app_users SET status='LOCKED', failed_logins=5 WHERE username='joao.santos'"); con.commit()
    note("SQL-001  'I can't log in to the Orders app' (joao.santos). AD account is fine, so check the app's own user table.")
    show(con, "SELECT username, status, failed_logins, last_login FROM app_users WHERE username = ?", ("joao.santos",))
    note("Locked by the app after 5 wrong passwords. Identity confirmed by phone, so unlock: SELECT first, then UPDATE with the same WHERE, inside a transaction.")
    con.execute("BEGIN")
    show(con, "UPDATE app_users SET status = 'ACTIVE', failed_logins = 0 WHERE username = ? AND status = 'LOCKED'", ("joao.santos",))
    con.execute("COMMIT")
    show(con, "SELECT username, status, failed_logins FROM app_users WHERE username = ?", ("joao.santos",))


# ---------------------------------------------------------------- SQL-002
def s2(con):
    # A payment provider outage: payments were captured but the callback never reached the app
    con.execute("""UPDATE orders SET status='PENDING_PAYMENT'
                   WHERE id IN (SELECT order_id FROM payments WHERE status='CAPTURED' ORDER BY order_id DESC LIMIT 37)""")
    con.commit()
    note("SQL-002  Customers say they paid, but their orders still show 'Waiting for payment'.")
    show(con, "SELECT status, COUNT(*) AS orders FROM orders GROUP BY status ORDER BY orders DESC")
    note("Which pending orders already have a captured payment?")
    show(con, """SELECT o.id, o.status, o.total, p.status AS payment, p.provider_ref, p.created_at AS paid_at
                 FROM orders o JOIN payments p ON p.order_id = o.id
                 WHERE o.status = 'PENDING_PAYMENT' AND p.status = 'CAPTURED'
                 ORDER BY o.id LIMIT 5""")
    show(con, """SELECT COUNT(*) AS stuck_orders, ROUND(SUM(o.total), 2) AS value
                 FROM orders o JOIN payments p ON p.order_id = o.id
                 WHERE o.status = 'PENDING_PAYMENT' AND p.status = 'CAPTURED'""")
    note("Fix approved by the app owner (change ticket). Back up the rows first, then update only orders with a captured payment.")
    show(con, "DROP TABLE IF EXISTS backup_sql002")
    show(con, """CREATE TABLE backup_sql002 AS SELECT * FROM orders
                 WHERE status = 'PENDING_PAYMENT' AND id IN (SELECT order_id FROM payments WHERE status = 'CAPTURED')""")
    con.execute("BEGIN")
    show(con, """UPDATE orders SET status = 'PAID', updated_at = datetime('now')
                 WHERE status = 'PENDING_PAYMENT' AND id IN (SELECT order_id FROM payments WHERE status = 'CAPTURED')""")
    con.execute("COMMIT")
    show(con, "SELECT COUNT(*) AS still_stuck FROM orders WHERE status = 'PENDING_PAYMENT'")
    note("Root cause (payment callback failures) escalated to the development team with the 37 order IDs from backup_sql002.")


# ---------------------------------------------------------------- SQL-003
def s3(con):
    # Payment retries wrote a second CAPTURED row for some orders
    con.execute("""INSERT INTO payments (order_id, status, amount, provider_ref, created_at)
                   SELECT order_id, status, amount, provider_ref, created_at FROM payments
                   WHERE order_id % 500 = 0 AND status = 'CAPTURED'""")
    con.commit()
    note("SQL-003  Finance: 'November revenue in the report is higher than in the bank statement.'")
    show(con, """SELECT ROUND(SUM(o.total), 2) AS revenue_report
                 FROM orders o JOIN payments p ON p.order_id = o.id
                 WHERE o.status IN ('PAID','SHIPPED') AND o.created_at < '2026-12-01'""")
    note("The report joins orders to payments. If an order has two payment rows, the join counts it twice. Look for duplicates:")
    show(con, """SELECT order_id, COUNT(*) AS payment_rows, provider_ref
                 FROM payments GROUP BY order_id HAVING COUNT(*) > 1 ORDER BY order_id LIMIT 5""")
    show(con, "SELECT COUNT(*) AS orders_with_duplicates FROM (SELECT order_id FROM payments GROUP BY order_id HAVING COUNT(*) > 1)")
    note("Correct figure: count each order once.")
    show(con, """SELECT ROUND(SUM(total), 2) AS revenue_correct
                 FROM orders WHERE status IN ('PAID','SHIPPED') AND created_at < '2026-12-01'
                 AND id IN (SELECT order_id FROM payments WHERE status = 'CAPTURED')""")
    note("Sent both numbers and the duplicate list to Finance; report query fix and duplicate clean-up handed to the app team (same provider_ref = retry, not a second payment).")


# ---------------------------------------------------------------- SQL-004
def s4(con):
    note("SQL-004  Sales: 'Customers with no orders are missing from the follow-up list.'")
    show(con, """SELECT COUNT(DISTINCT c.id) AS customers_in_report
                 FROM customers c JOIN orders o ON o.customer_id = c.id""")
    show(con, "SELECT COUNT(*) AS customers_total FROM customers")
    note("INNER JOIN keeps only customers that have orders. LEFT JOIN keeps everyone; customers without orders get NULLs.")
    show(con, """SELECT c.id, c.name, c.country, COUNT(o.id) AS orders
                 FROM customers c LEFT JOIN orders o ON o.customer_id = c.id
                 GROUP BY c.id HAVING COUNT(o.id) = 0 LIMIT 5""")
    show(con, "SELECT COUNT(*) AS customers_without_email FROM customers WHERE email IS NULL")
    note("Also: 'WHERE email = NULL' returns nothing; NULL needs IS NULL. Sent the corrected query to Sales.")
    show(con, "SELECT COUNT(*) AS wrong_way FROM customers WHERE email = NULL")


# ---------------------------------------------------------------- SQL-005
def s5(con):
    con.execute("DROP INDEX IF EXISTS ix_orders_customer"); con.commit()
    note("SQL-005  'The customer screen takes ages to load.' The screen runs this query:")
    q = "SELECT id, status, total, created_at FROM orders WHERE customer_id = 1234 ORDER BY created_at DESC"
    show(con, "EXPLAIN QUERY PLAN " + q)
    t = time.perf_counter()
    for _ in range(50):
        con.execute(q).fetchall()
    before = (time.perf_counter() - t) / 50 * 1000
    note(f"SCAN = reads all 200,000 orders. Average {before:.1f} ms per call (50 runs).")
    note("Index on the column in the WHERE clause (done in the maintenance window, agreed with the app owner):")
    show(con, "CREATE INDEX ix_orders_customer ON orders(customer_id)")
    show(con, "EXPLAIN QUERY PLAN " + q)
    t = time.perf_counter()
    for _ in range(50):
        con.execute(q).fetchall()
    after = (time.perf_counter() - t) / 50 * 1000
    note(f"SEARCH USING INDEX. Average {after:.2f} ms per call, about {before / after:.0f}x faster.")


# ---------------------------------------------------------------- SQL-006
def s6(con):
    con.execute("""INSERT INTO app_log (ts, level, service, request_id, message) VALUES
        ('2026-12-17 09:12:04','ERROR','payments','req-778201','timeout calling payment provider after 30s'),
        ('2026-12-17 09:12:41','ERROR','payments','req-778245','timeout calling payment provider after 30s'),
        ('2026-12-17 09:13:02','ERROR','payments','req-778290','timeout calling payment provider after 30s'),
        ('2026-12-17 09:13:30','ERROR','orders-api','req-778301','order 104233: payment status unknown'),
        ('2026-12-17 09:14:11','WARN','payments','req-778350','retrying payment provider (attempt 2)'),
        ('2026-12-17 09:20:55','ERROR','payments','req-778610','timeout calling payment provider after 30s')""")
    con.commit()
    note("SQL-006  User sent a screenshot with 'Something went wrong, reference req-778301'. Find it in the app log:")
    show(con, "SELECT ts, level, service, message FROM app_log WHERE request_id = ?", ("req-778301",))
    note("Is it only this user? Errors per service and minute around that time:")
    show(con, """SELECT substr(ts, 1, 16) AS minute, service, COUNT(*) AS errors
                 FROM app_log WHERE level = 'ERROR' AND ts >= '2026-12-17 09:00'
                 GROUP BY minute, service ORDER BY minute""")
    note("Several timeouts to the payment provider in the same minutes: not a single-user issue. Raised as a major incident to L2/payments with the request IDs and times.")


SCENARIOS = {1: s1, 2: s2, 3: s3, 4: s4, 5: s5, 6: s6}

if __name__ == "__main__":
    arg = sys.argv[1] if len(sys.argv) > 1 else "all"
    ids = SCENARIOS.keys() if arg == "all" else [int(arg)]
    for i in ids:
        con = sqlite3.connect(DB, isolation_level=None)
        if arg == "all":
            out = open(os.path.join(HERE, "evidence", f"sql-00{i}.txt"), "w", encoding="utf-8", newline="\n")
            sys.stdout = out
        print(f"# SQL-00{i} - orders.db (SQLite {sqlite3.sqlite_version}) - {time.strftime('%Y-%m-%d %H:%M')}\n")
        SCENARIOS[i](con)
        con.close()
        if arg == "all":
            sys.stdout = sys.__stdout__
            out.close()
            print(f"evidence/sql-00{i}.txt written")
