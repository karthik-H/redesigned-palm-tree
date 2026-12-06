# redesigned-palm-tree

TypeScript e-commerce API: users (customer / admin), products, inventory, and purchases.
Express 5 + zod + SQLite (`better-sqlite3`).

## Run

```bash
npm install
npm run dev          # watch mode on http://localhost:3000
npm test             # integration tests (in-memory DB)
npm run build && npm start
```

Env: `PORT` (default 3000), `DB_FILE` (default `ecommerce.db`).

## Auth

Send `X-User-Id: <id>` on protected routes; the server looks up the user and uses their stored role.
**Placeholder only** — it trusts the header. Replace with real auth (JWT/sessions) before production.

## Endpoints

Prices are whole numbers in the smallest currency unit (`priceCents: 1999` = 19.99), so there is no floating-point rounding.
Each order stores the price at the time of purchase.


| Method | Path | Role | Body |
|---|---|---|---|
| POST | `/users` | public | `{ name, role: "customer" \| "admin" }` |
| GET | `/users/:id` | public | |
| GET | `/products` | public | lists products with `priceCents` and `quantity` in stock |
| GET | `/products/:id` | public | |
| POST | `/products` | admin | `{ title, priceCents, description?, initialQuantity? }` |
| POST | `/products/:id/inventory` | admin | `{ quantity }` — adds stock |
| POST | `/products/:id/purchase` | customer | `{ quantity }` — deducts stock, records an order with `unitPriceCents` and `totalCents` |
| GET | `/orders` | any user | customers: own orders; admins: all |

Errors: `400` validation, `401` missing/unknown user, `403` wrong role, `404` not found,
`409` insufficient stock (`details: { requested, available }`; stock is unchanged).

Stock can never go negative: a purchase checks and decrements in a single
`UPDATE … WHERE quantity >= ?` inside a transaction with the order insert.
