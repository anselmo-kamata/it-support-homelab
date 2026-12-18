# 11 · REST API support

LAB Company's shop and reporting tools talk to the **Orders API**, a small REST API over the same database as [10-sql](../10-sql/). I wrote it with the Python standard library so it behaves like a real API: bearer tokens with scopes, input validation, rate limiting, pagination, request IDs and an error log. Then I worked six tickets against it, the way an L2 or application support engineer would: reproduce the exact call, read the status code and the error body, find the cause, fix or route it.

| File | What it does |
|---|---|
| `orders_api.py` | The API on `http://127.0.0.1:8085`. Creates three tokens at start-up in `api_tokens.local.json` (not in the repository) |
| `api_scenarios.py N` | Runs ticket N. Each request is printed as the `curl` command, then the real status, headers and body |
| `api_scenarios.py all` | Runs all six and saves the output in [`evidence/`](evidence/) |
| `orders-api.postman_collection.json` | The same requests for Postman |

Run it yourself: `python ../10-sql/build_db.py`, then `python orders_api.py` in one window and `python api_scenarios.py all` in another.

## Endpoints

| Method | Path | Token scope |
|---|---|---|
| GET | `/api/v1/health` | none |
| GET | `/api/v1/orders?status=&page=&per_page=` | `orders:read` |
| GET | `/api/v1/orders/{id}` | `orders:read` |
| POST | `/api/v1/orders` | `orders:write` |

## Status codes I check first

| Code | Meaning | First question |
|---|---|---|
| 400 | Bad request | What exactly did the client send? Read `details`. |
| 401 | Not authenticated | Token missing, wrong scheme or expired? Read `WWW-Authenticate`. |
| 403 | Authenticated, not allowed | Which scopes does the token have? |
| 404 | Not found | Right path and ID? |
| 415 | Wrong content type | `Content-Type: application/json` sent? |
| 422 | Valid JSON, invalid data | Does the referenced record exist? |
| 429 | Too many requests | Respect `Retry-After`; can the client batch or page? |
| 500 | Server error | Take the `request_id` to the server log. |
| 503 | Service degraded | Check `/health` and the dependencies. |

## Tickets

### API-001 · "The integration stopped syncing overnight: 401"
- **Diagnosis:** replayed the integration's call. 401 with `token_expired` and `WWW-Authenticate: ... error_description="expired"`: the token ran out two days ago. Also showed the other usual 401, `Authorization: Token ...` instead of `Bearer`.
- **Fix:** the integration owner issued a new token; the same call returns 200.
- Evidence: [api-001.txt](evidence/api-001.txt)

### API-002 · "403 when the reporting tool creates a test order"
- **Diagnosis:** 401 means "who are you", 403 means "I know you, but you may not". The token has only `orders:read`.
- **Action:** working as designed; explained to the requester. Scope changes need the API owner's approval.
- Evidence: [api-002.txt](evidence/api-002.txt)

### API-003 · "Orders from the new checkout page are rejected"
- **Diagnosis:** replayed the exact body. 400 `validation_failed` with three field errors: `customer_id` as text, `total` as `"49,90"` with a comma, currency `PLZ`. A second request failed with `invalid_json` because of a trailing comma.
- **Fix:** findings sent to the checkout developers; the corrected request returns 201 with a `Location` header.
- Evidence: [api-003.txt](evidence/api-003.txt)

### API-004 · "Nightly export fails half-way with 429"
- **Diagnosis:** the script made one call per order with no pause. 30 calls: 20 × 200, then 10 × 429 with `Retry-After: 10`. The limit is 20 requests per 10 seconds.
- **Fix:** wait `Retry-After` seconds on 429, and read 200 orders per page instead of one per call.
- Evidence: [api-004.txt](evidence/api-004.txt)

### API-005 · "The export has only 50 cancelled orders"
- **Diagnosis:** the list is paginated: `total` 11,957, `total_pages` 240, and a `next` link. The export read only page 1.
- **Fix:** loop on `next` until it is null, with `per_page=200`: 60 calls, 11,957 orders, matching the API total.
- Evidence: [api-005.txt](evidence/api-005.txt)

### API-006 · "Something went wrong" for several users
- **Diagnosis:** the 500 body only says to quote the `request_id`. That ID in `logs/api.log` shows `database error: unable to open database file`. `/api/v1/health` returns 503 `degraded`.
- **Action:** a dependency outage, not one user: raised as a major incident to the database team with the request IDs and start time. After the fix, health is 200 and the same call works.
- Evidence: [api-006.txt](evidence/api-006.txt)
