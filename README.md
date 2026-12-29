# Stockroom

[![CI](https://github.com/diogoalvespinto/stockroom/actions/workflows/ci.yml/badge.svg)](https://github.com/diogoalvespinto/stockroom/actions/workflows/ci.yml)

Lot-based inventory management for a small organisation with several storage locations,
built with Rails 8.1 and PostgreSQL 18 as a showcase of automated testing.

Stock is received in lots with an expiry date, issued first-expiry-first-out, moved between
warehouses and adjusted with a reason. Every change is a row in an append-only ledger, and
the current stock is always derived from it.

It was built with Claude Code: I planned it and made the design decisions, and Claude Code
wrote most of the code. See [How it was built](#how-it-was-built).

## Contents

- [Domain rules](#domain-rules)
- [Architecture decisions](#architecture-decisions)
- [Running it](#running-it)
- [API](#api)
- [Testing strategy](#testing-strategy)
- [How it was built](#how-it-was-built)
- [Next steps](#next-steps)

## Domain rules

- **Stock never goes negative**, per lot and per warehouse.
- **Issues are allocated FEFO** (first expiry, first out). One request can be split across
  several lots. Lots without an expiry date are used last.
- **Expired lots are never issued.** A lot is still usable on its expiry date. Expired lots
  can still be transferred, for example into quarantine.
- **A transfer is atomic**: the `transfer_out` and `transfer_in` movements are written in one
  database transaction and share a `transfer_id`.
- **Adjustments require a reason.**
- **Two simultaneous issues cannot overdraw a lot.** This is covered by a spec that runs two
  threads at once.
- **Creating movements through the API is idempotent** via the `Idempotency-Key` header.
- **Reports**: stock on hand per warehouse and lot, lots expiring within N days, and items whose
  usable stock is below their reorder level.
- **A daily job** (Active Job on Solid Queue, no Redis) flags lots expiring within 30 days and
  emails a digest.

## Architecture decisions

### A ledger instead of a balance

`stock_movements` is the only source of truth. Quantities are signed (receipts and incoming
transfers are positive, issues and outgoing transfers negative), so a balance is
`SUM(quantity)` for a lot in a warehouse. There is no mutable balance column to drift, every
movement records who made it (and why, for adjustments), and the stock at any past date can be
reconstructed.

The ledger is protected at two levels:

- `StockMovement#readonly?` is true once a movement is persisted.
- A PL/pgSQL trigger rejects every `UPDATE` and `DELETE`, so `update_all`, `delete_all` or raw
  SQL cannot rewrite history either. Mistakes are corrected with a compensating adjustment.
  The trigger is why the schema is dumped as `db/structure.sql`.

Every rule lives in the model *and* in the database: `NOT NULL`, unique indexes, foreign keys
and check constraints, including one that ties the sign of the quantity to the movement kind.
Validations give good error messages; constraints hold even when the model is bypassed. The
model specs test both, saving with `validate: false` to prove the constraint fires.

**The cost is that balances are sums.** It was measured with one million movements over
20,000 lots, on a laptop with the data cached in memory:

| Query | Result |
| --- | --- |
| FEFO balances of an item's 200 lots | 10,600 → 650 buffer reads after adding `INCLUDE (quantity)` to the `(warehouse_id, lot_id)` index (an index-only scan) |
| Stock on hand, one page of 50 lots | 110 ms in the UI, 7 ms through the API (see [Paginating the stock list](#paginating-the-stock-list)) |
| Lots expiring within 30 days | 30 ms |
| Items below reorder level | 38 ms |

Before measuring, we weighed snapshots, a materialized view and a trigger-maintained balance
table. Snapshots were ruled out because a movement id is assigned at insert time, not at
commit time, so a slow transaction can be missed by a snapshot's cut-off. A materialized view is
stale between refreshes, so it can never decide whether an issue may proceed. A projection
table maintained by a trigger would be fast, but it is a stored balance. The numbers above
did not justify any of them.

### FEFO and row locking

`Stock::Issue` locks the item's usable lots with `SELECT … FOR UPDATE`, always in FEFO order
so two issues can never deadlock. Only then does it read the balances and let
`Stock::Allocation` split the request. `Stock::Allocation` is a plain Ruby object whose spec
runs in milliseconds without Rails or a database.

The concurrency spec forces the worst interleaving. A barrier holds each thread right after
it reads the balances: without the lock, both threads issue 7 from a lot holding 10 and the
lot ends at −4. With the lock, the second thread waits, sees 3 and is refused.

Locking per lot means two issues of the same item in different warehouses also wait for each
other. That keeps the design simple; see [Next steps](#next-steps).

### Idempotent API

`POST` endpoints that create movements require an `Idempotency-Key` header. `IdempotentRequest`
claims the key with `INSERT … ON CONFLICT DO NOTHING` in the *same transaction* as the
movements. As a result:

- a retry gets the stored response replayed byte for byte, with `Idempotent-Replayed: true`;
- a concurrent duplicate waits on the unique index, then replays;
- a failed request rolls back its key, so the client can retry once the cause is fixed;
- reusing a key with a different body is refused;
- keys are scoped per user and purged after 24 hours.

### Paginating the stock list

The stock list is a `SUM` grouped by warehouse and lot, and Postgres only knows whether a lot
has stock after summing its movements. Which kind of pagination pays off depends on the order
of the list, so the UI and the API page differently:

- **The UI uses an offset.** People read stock by warehouse, SKU and expiry. That is not the
  order of any index, so Postgres sums and sorts every lot before it can cut a page, with an
  offset or a cursor alike. Skipping sorted rows is cheap, and a lot running out between two
  clicks costs a person a refresh at most. The page links read `1 … 12 13 14 15 16 17 18 … 300`,
  so the UI needs the number of lots in stock: `COUNT(*) OVER ()` counts them in the same pass
  as the page, for about 5% more time, where a separate `COUNT` query would sum everything
  twice.
- **The API uses a cursor.** A system syncing stock does not care about the order, so the API
  sorts by `(warehouse_id, lot_id)`, the order of the balance index. With
  `WHERE (warehouse_id, lot_id) > (last seen)`, Postgres reads that index from the cursor, sums
  lot by lot and stops after one page. A client walking every page cannot miss a lot because
  one on an earlier page ran out, which a spec checks.

Measured through `StockOnHandReport`, with one million movements over 20,000 lots:

| | Before | Page 1 | Page 400 |
| --- | --- | --- | --- |
| UI, every warehouse (offset) | 510 ms | 110 ms | 133 ms |
| UI, one warehouse (offset) | 126 ms | 22 ms | 29 ms (page 80) |
| API (cursor) | 510 ms | 7 ms | 4 ms |

The shape of the query mattered as much as the kind of pagination: summing the movements in
a subquery before joining warehouses, lots and items made the offset query five times faster
than joining first.

### At five million movements

The same code was measured again with 5 million movements over 100,000 lots, 5,000 items and
10 warehouses (200,000 lot and warehouse pairs in stock):

| | Time | Grows with |
| --- | --- | --- |
| Issue goods (FEFO, lock and insert) | 3 ms | the item's lots |
| API: stock, items or expiring lots, any page | 1–5 ms | nothing: an index gives the starting point |
| Daily expiry job, finding the lots | 25 ms | the lots that expire in the window |
| UI: expiring lots, 30 days | 85 ms | the lots that expire in the window |
| UI: stock in one warehouse | 60 ms | the warehouse's movements |
| UI: items below reorder level | 255 ms | the ledger |
| UI: stock in every warehouse | 570 ms, 870 ms on page 400 | the ledger |

The expiring lots API used to load every lot in the window, 1.2 s for a year. It now walks an
index on `(expiry_date, id)` and sums each lot in a `LATERAL` join, so it stops as soon as the
page is full. Two pages still sum the whole ledger. That is the price of having no stored
balance, and the first place to look if the ledger outgrows it.

### Other choices

- **Service objects** (`Stock::Receive`, `Issue`, `Transfer`, `Adjust`) hold the business rules,
  and controllers, form objects, seeds and specs all call them.
- **Plain serializer classes** build the API JSON instead of Jbuilder views, so each payload is
  tested directly.
- **Form objects** (`ReceiptForm`, `IssueForm`) turn domain errors into form errors, so
  controllers stay a plain save-or-render.
- **Report objects** (`StockOnHandReport`, `ExpiringLotsReport`, `BelowReorderLevelReport`) feed
  both the UI and the API.
- **Hotwire**: filters are plain GET forms targeting a Turbo Frame, with a ten-line Stimulus
  controller that submits on change. They still work without JavaScript.
- **The issue form** only offers items with usable stock, then the warehouses that hold the chosen
  item, each with its quantity, which also caps the quantity field. That is a convenience: the
  service still decides, under the lot locks, because stock can change after the page loads.
- **API tokens** are random 32-character strings stored as SHA-256 digests. The plain token is
  shown once, and the last use is recorded at most once a minute, so reads do not become
  writes. Revoking one sets `revoked_at` instead of deleting it, so the list keeps a record
  of every token and when it stopped working.
- **Limits**: one movement holds at most 1,000,000 units, and reasons, lot numbers and token
  names have a maximum length, in the service, the model and a check constraint. The ledger's
  constraints are added `NOT VALID`: rows that predate them can never be corrected, so only new
  rows are checked.
- **Rate limits**: 600 API requests per minute for each token, and 10 sign-in or password reset
  attempts in 3 minutes for each address.
- **Sessions** last 30 days on the server, not only in the cookie. Resetting a password ends them all.
- **Strict input**: a quantity of `010` is ten, not eight in octal, and an expiry date must be
  `YYYY-MM-DD`, because `03/04/2027` means two different days depending on who reads it.
- **Content Security Policy**: scripts and styles load only from the app or carry a nonce that
  changes on every response, so an injected `<script>` would not run even if escaping failed.

## Running it

Requirements: Ruby 4.0.10 (see `.ruby-version`), Docker, and Google Chrome for the browser specs.

```bash
docker compose up -d   # PostgreSQL 18 on localhost:5433
bin/setup              # installs gems, creates and seeds the databases, starts the server
```

Open http://localhost:3000 and sign in as `demo@example.com` with the password `password`.
The seeds go through the stock services, so the demo data obeys the same rules: one issue
split across two lots, a transfer, an adjustment, an expired lot, lots about to expire and
items below their reorder level.

In production, set `APP_HOST` to the public host name: requests for any other host are refused.

## API

Create a token on the **API tokens** page, or from the command line. Either way the token is
shown once:

```bash
bin/rails api_tokens:create EMAIL=demo@example.com NAME=laptop
```

The full description is in [`doc/openapi.yaml`](doc/openapi.yaml) (OpenAPI 3.2). It is generated
from the request specs, and CI fails when it no longer matches them:

```bash
OPENAPI=1 bin/rspec spec/requests/api --order defined
```

```bash
TOKEN=...
curl -H "Authorization: Bearer $TOKEN" localhost:3000/api/v1/stock

curl -X POST localhost:3000/api/v1/issues \
  -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" \
  -H "Idempotency-Key: $(uuidgen)" \
  -d '{"item_id": 1, "warehouse_id": 1, "quantity": 5, "reason": "ward 3"}'
```

| Method | Path | Notes |
| --- | --- | --- |
| GET | `/api/v1/warehouses` | |
| GET | `/api/v1/items` | by SKU, 100 per page |
| GET | `/api/v1/items/:item_id/lots` | in FEFO order, 100 per page |
| GET | `/api/v1/stock` | by warehouse and lot id, 50 per page; `?warehouse_id=` optional |
| GET | `/api/v1/reports/expiring_lots` | soonest first, 50 per page; `?days=` from 1 to 365, default 30 |
| GET | `/api/v1/reports/below_reorder_level` | |
| POST | `/api/v1/receipts` | `item_id, warehouse_id, lot_number, expiry_date, quantity` |
| POST | `/api/v1/issues` | `item_id, warehouse_id, quantity, reason` |
| POST | `/api/v1/transfers` | `lot_id, from_warehouse_id, to_warehouse_id, quantity` |
| POST | `/api/v1/adjustments` | `lot_id, warehouse_id, quantity, reason` (quantity is signed) |

Every `POST` requires `Idempotency-Key` and answers `201` with `{ "movements": [...] }`.

The paged lists answer with a `next_cursor`, for example `{ "stock": [...], "next_cursor": "..." }`.
Send it back as `?after=` to get the next page. It is `null` on the last one.

Every error has the same shape:

```json
{ "error": { "code": "insufficient_stock", "message": "Requested 20 but only 13 available",
             "details": { "requested": 20, "available": 13 } } }
```

| Status | When |
| --- | --- |
| `400` | malformed JSON, a missing or malformed field, an invalid `Idempotency-Key` or an unknown cursor |
| `401` | a missing, unknown or revoked token |
| `404` | an unknown record or path |
| `422` | a business-rule or validation failure, or a reused idempotency key |
| `429` | more than 600 requests in a minute with the same token; `Retry-After` says when to try again |
| `500` | an unexpected failure, still in the same JSON shape |

## Testing strategy

```bash
bin/rspec        # the suite; coverage report in coverage/index.html
CI=1 bin/rspec   # as CI runs it: eager loading and coverage thresholds
bin/ci           # RuboCop, bundler-audit, importmap audit, Brakeman and RSpec

SHOW_BROWSER=1 bin/rspec spec/system   # watch the browser specs in a visible Chrome
```

| Layer | Examples | What it proves |
| --- | --- | --- |
| Models | 89 | validations and associations (shoulda-matchers), plus the database constraints and the append-only trigger with validations bypassed |
| Services | 62 | every business rule: FEFO, expiry, atomic transfers and idempotency, with three thread-based concurrency specs |
| Requests | 87 | the API contract, authentication, rate limits, paging, malformed input, the error format and idempotent replays, plus the sign-in and password reset flows |
| System | 27 | UI flows with `rack_test`; Turbo Frames and Stimulus in headless Chrome |
| Reports, forms, jobs, mailers and others | 56 | query objects, form objects, the daily job, emails, `recurring.yml`, seeds and the rake task |

Principles followed:

- **Red before green.** Each important spec was seen failing for the right reason first: the
  concurrency spec without the lock, the idempotency spec without the key, the atomic transfer
  without its transaction.
- **Specs that can fail.** When a spec passed on its first run, the code was broken on
  purpose to confirm the spec catches it.
- **Committed data only where needed.** Concurrency specs run outside the test transaction,
  because each thread has its own connection, and clean up with `TRUNCATE`. `DELETE` is
  blocked by the trigger.
- **Browser specs only for JavaScript.** `rack_test` is the default driver; Chrome runs only for
  examples tagged `js: true`. Those specs mark an element outside the Turbo Frame to prove the
  page was not replaced.
- **Flaky specs are diagnosed, not retried.** Chrome's password manager was wiping fields
  typed into the sign-in form. The fix (incognito mode) is explained in the commit that made it.

**Coverage**: 100% of lines and 99% of branches at the time of writing. CI fails below 95% of
lines or 90% of branches. Line coverage only says a line ran, which is why branches are
measured and the threshold is a floor rather than a target.

**CI** (GitHub Actions) runs RuboCop, Brakeman, bundler-audit, importmap audit and the full
suite against a PostgreSQL 18 service. The coverage report is kept as a build artifact.

## How it was built

Stockroom was built with [Claude Code](https://claude.com/claude-code), Anthropic's coding
agent, in phases that I reviewed one at a time.

- **My part.** The domain and its rules come from my experience with stock management at
  work. The code is written from scratch and shares nothing with any employer's codebase. I
  wrote the brief: the data model, the business rules, the stack, the test-first workflow and
  a plan in seven phases, from the app skeleton to CI. I reviewed every phase before the next
  one started, made the design decisions below, tested the UI by hand and wrote some of the
  specs.
- **Claude Code's part.** Most of the code, the specs, the CI workflow and this README. It
  proposed the options for each decision with their trade-offs and ran the benchmarks.

The decisions we discussed:

| Decision | Options weighed | Outcome |
| --- | --- | --- |
| Current stock | a mutable balance, or deriving it from the movements | the ledger only, as an audit trail |
| Protecting the ledger | the model alone, or a PL/pgSQL trigger as well | the trigger, so `update_all` and raw SQL cannot rewrite history either |
| Stock at volume | snapshots, a materialized view, a trigger-maintained balance table, or the plain sum | the plain sum, after benchmarking it at one million movements |

## Next steps

- **Finer locks.** `pg_advisory_xact_lock` on (warehouse, lot) would let issues of the same item
  in different warehouses run in parallel, if contention ever showed up.
- **Item search**: the receive form lists every item in a dropdown, and the issue form every item in stock, which stops being
  practical at a few thousand items.
- **Roles**: today every signed-in user can do everything.
