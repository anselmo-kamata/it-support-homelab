"""
Builds orders.db: the database behind LAB Company's internal "Orders" app that the service desk supports.
Same seed every time, so the incidents and their evidence are reproducible.
    python build_db.py
"""
import random, sqlite3, os
from datetime import datetime, timedelta

DB = os.path.join(os.path.dirname(os.path.abspath(__file__)), "orders.db")
random.seed(42)
if os.path.exists(DB):
    os.remove(DB)
con = sqlite3.connect(DB)
cur = con.cursor()
cur.executescript("""
CREATE TABLE customers (
  id INTEGER PRIMARY KEY, name TEXT NOT NULL, email TEXT, country TEXT, created_at TEXT);
CREATE TABLE app_users (
  id INTEGER PRIMARY KEY, username TEXT UNIQUE NOT NULL, full_name TEXT, department TEXT,
  status TEXT NOT NULL DEFAULT 'ACTIVE',            -- ACTIVE / LOCKED / DISABLED
  failed_logins INTEGER NOT NULL DEFAULT 0, last_login TEXT);
CREATE TABLE orders (
  id INTEGER PRIMARY KEY, customer_id INTEGER REFERENCES customers(id),
  status TEXT NOT NULL,                              -- NEW / PENDING_PAYMENT / PAID / SHIPPED / CANCELLED
  total REAL NOT NULL, created_at TEXT NOT NULL, updated_at TEXT NOT NULL);
CREATE TABLE payments (
  id INTEGER PRIMARY KEY, order_id INTEGER REFERENCES orders(id),
  status TEXT NOT NULL,                              -- CAPTURED / FAILED
  amount REAL NOT NULL, provider_ref TEXT, created_at TEXT NOT NULL);
CREATE TABLE app_log (
  id INTEGER PRIMARY KEY, ts TEXT NOT NULL, level TEXT NOT NULL, service TEXT, request_id TEXT, message TEXT);
""")

first = ["Anna", "Piotr", "Ewa", "Maria", "Jan", "Kasia", "Marek", "Joao", "Tomek", "Adam", "Ola", "Lena", "Pawel", "Ines", "Rui"]
last = ["Nowak", "Lis", "Kowalska", "Silva", "Wojcik", "Zielinska", "Duda", "Santos", "Mazur", "Krol", "Costa", "Kurek"]
countries = ["PL", "PL", "PL", "DE", "PT", "UK", "FR"]
start = datetime(2026, 11, 1)

customers = []
for i in range(1, 2001):
    n = f"{random.choice(first)} {random.choice(last)}"
    email = f"customer{i}@example.com" if i % 97 else None      # a few customers have no email
    customers.append((i, n, email, random.choice(countries), (start - timedelta(days=random.randint(0, 400))).isoformat(" ", "seconds")))
cur.executemany("INSERT INTO customers VALUES (?,?,?,?,?)", customers)

users = [("anna.nowak", "Anna Nowak", "Finance"), ("piotr.lis", "Piotr Lis", "Finance"), ("kasia.zielinska", "Kasia Zielinska", "Sales"),
         ("joao.santos", "Joao Santos", "Sales"), ("marek.duda", "Marek Duda", "Sales"), ("tomek.mazur", "Tomek Mazur", "IT")]
for u, fn, d in users:
    cur.execute("INSERT INTO app_users (username, full_name, department, last_login) VALUES (?,?,?,?)",
                (u, fn, d, (start + timedelta(days=45, hours=random.randint(7, 17))).isoformat(" ", "seconds")))

order_rows, pay_rows, pid = [], [], 1
for oid in range(1, 200001):
    created = start + timedelta(minutes=random.randint(0, 60 * 24 * 46))
    total = round(random.uniform(15, 900), 2)
    status = random.choices(["PAID", "SHIPPED", "CANCELLED", "NEW"], [45, 45, 6, 4])[0]
    order_rows.append((oid, random.randint(1, 1850), status, total, created.isoformat(" ", "seconds"), created.isoformat(" ", "seconds")))
    if status in ("PAID", "SHIPPED"):
        pay_rows.append((pid, oid, "CAPTURED", total, f"PSP-{oid:07d}", created.isoformat(" ", "seconds"))); pid += 1
cur.executemany("INSERT INTO orders VALUES (?,?,?,?,?,?)", order_rows)
cur.executemany("INSERT INTO payments VALUES (?,?,?,?,?,?)", pay_rows)

log = []
for i in range(3000):
    ts = start + timedelta(days=46, minutes=random.randint(0, 600))
    log.append((ts.isoformat(" ", "seconds"), "INFO", random.choice(["orders-api", "web", "payments"]), f"req-{random.randint(100000, 999999)}", "request completed"))
cur.executemany("INSERT INTO app_log (ts, level, service, request_id, message) VALUES (?,?,?,?,?)", log)
con.commit()
print(f"orders.db built: {len(customers)} customers, {len(order_rows)} orders, {len(pay_rows)} payments, {len(log)} log lines")
