"""
LAB Company Orders API: a small REST API over the Orders database (../10-sql/orders.db),
written with the Python standard library only, so it runs anywhere Python 3 runs.

    python orders_api.py            # listens on http://127.0.0.1:8085

Endpoints
  GET  /api/v1/health                       service and database status (no token)
  GET  /api/v1/orders?status=&page=&per_page=  list orders, 50 per page by default
  GET  /api/v1/orders/{id}                  one order
  POST /api/v1/orders                       create an order (needs scope orders:write)

Rules it enforces, like a real API
  - Authorization: Bearer <token>  -> 401 if missing, wrong scheme or expired
  - scopes per token               -> 403 if the token may not do this
  - JSON body validated            -> 400 with the list of field errors
  - 20 requests per 10 s per token -> 429 with Retry-After
  - every response has X-Request-Id; every error is written to logs/api.log
Tokens are created at start-up in api_tokens.local.json (not in the repository).
"""
import json, os, secrets, sqlite3, threading, time, uuid
from datetime import datetime, timedelta
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import urlparse, parse_qs

HERE = os.path.dirname(os.path.abspath(__file__))
DB = os.path.join(HERE, "..", "10-sql", "orders.db")
LOG = os.path.join(HERE, "logs", "api.log")
TOKENS_FILE = os.path.join(HERE, "api_tokens.local.json")
PORT = int(os.environ.get("ORDERS_API_PORT", "8085"))
RATE_LIMIT, RATE_WINDOW = 20, 10
FAULTS = {"db_down": False}          # switched by the scenarios through /api/v1/_lab/fault

now = datetime.now()
TOKENS = {
    secrets.token_hex(16): {"name": "reporting-tool", "scopes": ["orders:read"], "expires": now + timedelta(days=30)},
    secrets.token_hex(16): {"name": "shop-integration", "scopes": ["orders:read", "orders:write"], "expires": now + timedelta(days=30)},
    secrets.token_hex(16): {"name": "old-integration", "scopes": ["orders:read"], "expires": now - timedelta(days=2)},
}
with open(TOKENS_FILE, "w", encoding="utf-8") as f:
    json.dump({v["name"]: k for k, v in TOKENS.items()}, f, indent=2)

hits, hits_lock = {}, threading.Lock()
os.makedirs(os.path.dirname(LOG), exist_ok=True)


def log(level, rid, msg):
    with open(LOG, "a", encoding="utf-8") as f:
        f.write(f"{datetime.now().isoformat(' ', 'seconds')} {level:<5} {rid} {msg}\n")


class Handler(BaseHTTPRequestHandler):
    server_version = "OrdersAPI/1.0"

    def log_message(self, *args):       # keep the console quiet; we log to logs/api.log
        pass

    # ---------- helpers
    def send(self, status, body, extra=None):
        data = json.dumps(body, indent=2).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.send_header("X-Request-Id", self.rid)
        for k, v in (extra or {}).items():
            self.send_header(k, str(v))
        self.end_headers()
        self.wfile.write(data)
        if status >= 400:
            log("ERROR" if status >= 500 else "WARN", self.rid, f"{self.command} {self.path} -> {status} {body.get('error', '')}")

    def error(self, status, code, message, extra=None, details=None):
        body = {"error": code, "message": message, "request_id": self.rid}
        if details:
            body["details"] = details
        self.send(status, body, extra)

    def auth(self, scope):
        h = self.headers.get("Authorization", "")
        if not h:
            self.error(401, "missing_token", "Send the header Authorization: Bearer <token>.", {"WWW-Authenticate": "Bearer"})
            return None
        if not h.startswith("Bearer "):
            self.error(401, "invalid_scheme", "Authorization scheme must be Bearer.", {"WWW-Authenticate": "Bearer"})
            return None
        tok = TOKENS.get(h[7:].strip())
        if tok is None:
            self.error(401, "invalid_token", "Token not recognised.", {"WWW-Authenticate": 'Bearer error="invalid_token"'})
            return None
        if tok["expires"] < datetime.now():
            self.error(401, "token_expired", f"Token for '{tok['name']}' expired on {tok['expires']:%Y-%m-%d}.",
                       {"WWW-Authenticate": 'Bearer error="invalid_token", error_description="expired"'})
            return None
        with hits_lock:
            t = time.time()
            q = [x for x in hits.get(tok["name"], []) if t - x < RATE_WINDOW]
            if len(q) >= RATE_LIMIT:
                retry = int(RATE_WINDOW - (t - q[0])) + 1
                hits[tok["name"]] = q
                self.error(429, "rate_limited", f"Limit is {RATE_LIMIT} requests per {RATE_WINDOW} s.",
                           {"Retry-After": retry, "X-RateLimit-Limit": RATE_LIMIT, "X-RateLimit-Remaining": 0})
                return None
            q.append(t)
            hits[tok["name"]] = q
            self.remaining = RATE_LIMIT - len(q)
        if scope not in tok["scopes"]:
            self.error(403, "insufficient_scope", f"Token '{tok['name']}' has {tok['scopes']}, this call needs '{scope}'.")
            return None
        return tok

    def db(self):
        if FAULTS["db_down"]:
            raise sqlite3.OperationalError("unable to open database file")
        con = sqlite3.connect(DB)
        con.row_factory = sqlite3.Row
        return con

    # ---------- routes
    def do_GET(self):
        self.rid = "req-" + uuid.uuid4().hex[:8]
        u = urlparse(self.path)
        parts = [p for p in u.path.split("/") if p]
        try:
            if u.path == "/api/v1/health":
                try:
                    self.db().execute("SELECT 1").fetchone()
                    return self.send(200, {"status": "ok", "database": "ok"})
                except sqlite3.Error as e:
                    return self.send(503, {"status": "degraded", "database": f"error: {e}"})
            if parts[:3] == ["api", "v1", "orders"]:
                if not self.auth("orders:read"):
                    return
                rl = {"X-RateLimit-Limit": RATE_LIMIT, "X-RateLimit-Remaining": self.remaining}
                con = self.db()
                if len(parts) == 4:
                    if not parts[3].isdigit():
                        return self.error(400, "bad_id", "Order id must be a number.")
                    r = con.execute("SELECT * FROM orders WHERE id = ?", (int(parts[3]),)).fetchone()
                    if r is None:
                        return self.error(404, "not_found", f"Order {parts[3]} does not exist.")
                    return self.send(200, dict(r), rl)
                qs = parse_qs(u.query)
                page = int(qs.get("page", ["1"])[0])
                per = min(int(qs.get("per_page", ["50"])[0]), 200)
                where, args = "", []
                if "status" in qs:
                    where, args = "WHERE status = ?", [qs["status"][0]]
                total = con.execute(f"SELECT COUNT(*) FROM orders {where}", args).fetchone()[0]
                rows = con.execute(f"SELECT * FROM orders {where} ORDER BY id LIMIT ? OFFSET ?", args + [per, (page - 1) * per]).fetchall()
                pages = (total + per - 1) // per
                nxt = f"/api/v1/orders?{'status=' + qs['status'][0] + '&' if 'status' in qs else ''}page={page + 1}&per_page={per}" if page < pages else None
                return self.send(200, {"data": [dict(r) for r in rows], "page": page, "per_page": per,
                                       "total": total, "total_pages": pages, "next": nxt}, rl)
            self.error(404, "not_found", f"No route {u.path}.")
        except sqlite3.Error as e:
            log("ERROR", self.rid, f"database error: {e}")
            self.error(500, "internal_error", "Something went wrong. Quote the request_id to support.")

    def do_POST(self):
        self.rid = "req-" + uuid.uuid4().hex[:8]
        u = urlparse(self.path)
        if u.path.startswith("/api/v1/_lab/fault"):            # lab switch for scenario 6
            if self.client_address[0] != "127.0.0.1":
                return self.error(403, "forbidden", "Lab switch is local only.")
            FAULTS["db_down"] = parse_qs(u.query).get("db_down", ["0"])[0] == "1"
            return self.send(200, FAULTS)
        if u.path != "/api/v1/orders":
            return self.error(404, "not_found", f"No route {u.path}.")
        if not self.auth("orders:write"):
            return
        if "application/json" not in self.headers.get("Content-Type", ""):
            return self.error(415, "unsupported_media_type", "Send Content-Type: application/json.")
        try:
            body = json.loads(self.rfile.read(int(self.headers.get("Content-Length", 0))) or b"{}")
        except json.JSONDecodeError as e:
            return self.error(400, "invalid_json", f"Body is not valid JSON: {e.msg} at position {e.pos}.")
        errs = []
        if not isinstance(body.get("customer_id"), int):
            errs.append({"field": "customer_id", "problem": "required, must be an integer"})
        if not isinstance(body.get("total"), (int, float)) or isinstance(body.get("total"), bool) or body.get("total", 0) <= 0:
            errs.append({"field": "total", "problem": "required, must be a number greater than 0"})
        if "currency" in body and body["currency"] not in ("PLN", "EUR"):
            errs.append({"field": "currency", "problem": "must be PLN or EUR"})
        if errs:
            return self.error(400, "validation_failed", "The order was not created.", details=errs)
        try:
            con = self.db()
            if con.execute("SELECT 1 FROM customers WHERE id = ?", (body["customer_id"],)).fetchone() is None:
                return self.error(422, "unknown_customer", f"Customer {body['customer_id']} does not exist.")
            ts = datetime.now().isoformat(" ", "seconds")
            cur = con.execute("INSERT INTO orders (customer_id, status, total, created_at, updated_at) VALUES (?, 'NEW', ?, ?, ?)",
                              (body["customer_id"], body["total"], ts, ts))
            con.commit()
            self.send(201, {"id": cur.lastrowid, "status": "NEW", "customer_id": body["customer_id"], "total": body["total"]},
                      {"Location": f"/api/v1/orders/{cur.lastrowid}"})
        except sqlite3.Error as e:
            log("ERROR", self.rid, f"database error: {e}")
            self.error(500, "internal_error", "Something went wrong. Quote the request_id to support.")


if __name__ == "__main__":
    print(f"Orders API on http://127.0.0.1:{PORT}  (tokens in {os.path.basename(TOKENS_FILE)})", flush=True)
    ThreadingHTTPServer(("127.0.0.1", PORT), Handler).serve_forever()
