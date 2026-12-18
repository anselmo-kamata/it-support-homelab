"""
API support incidents against the Orders API (orders_api.py must be running).
Each request is printed as the curl command you would type, then the real status,
the headers that matter and the body. Tokens are shown as variables, never in clear.
    python api_scenarios.py 3      # one scenario
    python api_scenarios.py all    # all, writes evidence/api-00N.txt
"""
import json, os, sys, time, urllib.request, urllib.error

HERE = os.path.dirname(os.path.abspath(__file__))
BASE = "http://127.0.0.1:" + os.environ.get("ORDERS_API_PORT", "8085")
TOK = json.load(open(os.path.join(HERE, "api_tokens.local.json"), encoding="utf-8"))
VAR = {"reporting-tool": "$TOKEN_REPORTING", "shop-integration": "$TOKEN_SHOP", "old-integration": "$TOKEN_OLD"}
SHOW = ("X-Request-Id", "WWW-Authenticate", "Retry-After", "X-RateLimit-Remaining", "Location", "Content-Type")


def call(method, path, token=None, scheme="Bearer", body=None, raw=None, ctype="application/json", quiet=False, show_body=True):
    headers, curl = {}, [f"curl -i -X {method} \"{BASE}{path}\""]
    if token:
        headers["Authorization"] = f"{scheme} {TOK[token]}"
        curl.append(f"-H \"Authorization: {scheme} {VAR[token]}\"")
    data = None
    if body is not None or raw is not None:
        data = raw.encode() if raw is not None else json.dumps(body).encode()
        headers["Content-Type"] = ctype
        curl.append(f"-H \"Content-Type: {ctype}\" -d '{data.decode()}'")
    req = urllib.request.Request(BASE + path, data=data, headers=headers, method=method)
    try:
        r = urllib.request.urlopen(req)
        status, hdrs, text = r.status, r.headers, r.read().decode()
    except urllib.error.HTTPError as e:
        status, hdrs, text = e.code, e.headers, e.read().decode()
    js = json.loads(text) if text else {}
    if not quiet:
        print("$ " + " \\\n    ".join(curl))
        print(f"HTTP {status}")
        for h in SHOW:
            if hdrs.get(h):
                print(f"{h}: {hdrs.get(h)}")
        if show_body:
            out = json.dumps(js, indent=2)
            lines = out.splitlines()
            print("\n".join(lines[:22]) + ("\n  ..." if len(lines) > 22 else ""))
        print()
    return status, hdrs, js


def note(t):
    print("# " + t + "\n")


# ---------------------------------------------------------------- API-001
def a1():
    note("API-001  Old integration stopped syncing overnight: 'API returns 401'. Reproduce with the same call it makes.")
    call("GET", "/api/v1/orders/1", token="old-integration", show_body=True)
    note("401 with error 'token_expired' and the WWW-Authenticate header: the token ran out, the API is fine. "
         "Also check the other common 401 cause, the wrong scheme:")
    call("GET", "/api/v1/orders/1", token="reporting-tool", scheme="Token")
    note("Fix: the integration owner issued a new token and stored it in the integration's settings. Same call with a valid token:")
    call("GET", "/api/v1/orders/1", token="reporting-tool")


# ---------------------------------------------------------------- API-002
def a2():
    note("API-002  Reporting tool gets 403 when it tries to create a test order.")
    call("POST", "/api/v1/orders", token="reporting-tool", body={"customer_id": 12, "total": 49.9})
    note("401 = who are you; 403 = I know you, but you may not do this. The token only has orders:read. "
         "Not a bug: creating orders is the shop integration's job. Explained to the requester; no scope change without the API owner's approval.")


# ---------------------------------------------------------------- API-003
def a3():
    note("API-003  Shop integration: 'orders from the new checkout page are rejected'. Ask for the exact request body and replay it.")
    call("POST", "/api/v1/orders", token="shop-integration", body={"customer_id": "12", "total": "49,90", "currency": "PLZ"})
    note("Three field errors: customer_id sent as text, total with a comma as decimal separator, currency typo. Also seen in the same release:")
    call("POST", "/api/v1/orders", token="shop-integration", raw='{"customer_id": 12, "total": 49.9,}')
    note("Trailing comma = not valid JSON. Sent both findings to the checkout developers. Corrected request:")
    call("POST", "/api/v1/orders", token="shop-integration", body={"customer_id": 12, "total": 49.9, "currency": "PLN"})


# ---------------------------------------------------------------- API-004
def a4():
    note("API-004  Nightly export script fails half-way with 429. Replaying its loop (one request per order, no pause):")
    codes = {}
    first429 = None
    for i in range(1, 31):
        s, h, js = call("GET", f"/api/v1/orders/{i}", token="reporting-tool", quiet=True)
        codes[s] = codes.get(s, 0) + 1
        if s == 429 and first429 is None:
            first429 = (i, h.get("Retry-After"), js)
    print(f"30 requests in a row -> {codes}")
    print(f"first 429 at request {first429[0]}, Retry-After: {first429[1]}s")
    print(json.dumps(first429[2], indent=2) + "\n")
    note("Limit is 20 per 10 s. Two fixes for the script owner: wait Retry-After seconds on 429, "
         "and fetch 200 orders per page instead of one call per order (30 calls -> 1).")
    time.sleep(int(first429[1]) + 1)
    call("GET", "/api/v1/orders?per_page=200", token="reporting-tool", show_body=False)
    s, h, js = call("GET", "/api/v1/orders?per_page=200", token="reporting-tool", quiet=True)
    print(f"one call returned {len(js['data'])} orders, X-RateLimit-Remaining: {h.get('X-RateLimit-Remaining')}\n")


# ---------------------------------------------------------------- API-005
def a5():
    note("API-005  Finance: 'the export has only 50 cancelled orders, the app shows thousands'.")
    s, h, js = call("GET", "/api/v1/orders?status=CANCELLED", token="reporting-tool", quiet=True)
    print(f"$ curl -s \"{BASE}/api/v1/orders?status=CANCELLED\" -H \"Authorization: Bearer $TOKEN_REPORTING\"")
    print(json.dumps({k: js[k] for k in ("page", "per_page", "total", "total_pages", "next")}, indent=2))
    print(f"rows in data: {len(js['data'])}\n")
    note(f"The response is paginated: total {js['total']}, {js['total_pages']} pages, and 'next' points to page 2. "
         "The export read only page 1. Following 'next' until it is null:")
    url, rows, calls = "/api/v1/orders?status=CANCELLED&per_page=200", 0, 0
    while url:
        s, h, js = call("GET", url, token="reporting-tool", quiet=True)
        if s == 429:
            time.sleep(int(h.get("Retry-After", "1")))
            continue
        rows += len(js["data"])
        calls += 1
        url = js["next"]
    print(f"{calls} calls, {rows} cancelled orders (API total: {js['total']})\n")
    note("Numbers match. Gave Finance the corrected export script (loop on 'next', per_page=200).")


# ---------------------------------------------------------------- API-006
def a6():
    note("API-006  Several users report 'Something went wrong' in the shop. Lab switch: the database becomes unreachable.")
    urllib.request.urlopen(urllib.request.Request(BASE + "/api/v1/_lab/fault?db_down=1", method="POST")).read()
    s, h, js = call("GET", "/api/v1/orders/1", token="reporting-tool")
    rid = js.get("request_id")
    note(f"The 500 says nothing useful to the user, but gives a request_id. Search the API log for {rid}:")
    with open(os.path.join(HERE, "logs", "api.log"), encoding="utf-8") as f:
        for line in f:
            if rid in line:
                print("  " + line.rstrip())
    print()
    note("Database error. Confirm with the health endpoint (no token needed), which checks the dependencies:")
    call("GET", "/api/v1/health")
    note("503 degraded, database error: not an API bug and not one user. Raised as a major incident to the database team "
         "with the request IDs and the time it started. After their fix:")
    urllib.request.urlopen(urllib.request.Request(BASE + "/api/v1/_lab/fault?db_down=0", method="POST")).read()
    call("GET", "/api/v1/health")
    call("GET", "/api/v1/orders/1", token="reporting-tool", show_body=False)


SCEN = {1: a1, 2: a2, 3: a3, 4: a4, 5: a5, 6: a6}

if __name__ == "__main__":
    arg = sys.argv[1] if len(sys.argv) > 1 else "all"
    ids = list(SCEN) if arg == "all" else [int(arg)]
    for i in ids:
        if arg == "all":
            out = open(os.path.join(HERE, "evidence", f"api-00{i}.txt"), "w", encoding="utf-8", newline="\n")
            sys.stdout = out
        print(f"# API-00{i} - Orders API {BASE} - {time.strftime('%Y-%m-%d %H:%M')}\n")
        SCEN[i]()
        if arg == "all":
            sys.stdout = sys.__stdout__
            out.close()
            print(f"evidence/api-00{i}.txt written")
            time.sleep(11)        # let the rate-limit window reset between scenarios
