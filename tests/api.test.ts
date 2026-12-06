import Database from "better-sqlite3";
import { mkdtempSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import request from "supertest";
import { beforeEach, describe, expect, it } from "vitest";
import { createApp } from "../src/app.js";
import { openDb } from "../src/db.js";

let app: ReturnType<typeof createApp>;
let adminId: number;
let customerId: number;
let otherCustomerId: number;

const as = (id: number) => ({ "X-User-Id": String(id) });

async function createUser(name: string, role: "admin" | "customer") {
  const res = await request(app).post("/users").send({ name, role }).expect(201);
  return res.body.id as number;
}

async function createProduct(initialQuantity = 0, priceCents = 1999) {
  const res = await request(app)
    .post("/products")
    .set(as(adminId))
    .send({ title: "Widget", description: "A fine widget", priceCents, initialQuantity })
    .expect(201);
  return res.body.id as number;
}

beforeEach(async () => {
  app = createApp(openDb(":memory:"));
  adminId = await createUser("Alice", "admin");
  customerId = await createUser("Bob", "customer");
  otherCustomerId = await createUser("Carol", "customer");
});

describe("users", () => {
  it("creates and fetches a user", async () => {
    const res = await request(app).get(`/users/${adminId}`).expect(200);
    expect(res.body).toMatchObject({ id: adminId, name: "Alice", role: "admin" });
  });

  it("rejects invalid role and empty name", async () => {
    await request(app).post("/users").send({ name: "X", role: "superuser" }).expect(400);
    await request(app).post("/users").send({ name: "  ", role: "customer" }).expect(400);
  });

  it("404s for unknown user", async () => {
    await request(app).get("/users/999").expect(404);
  });
});

describe("auth", () => {
  it("401 without header or with unknown user", async () => {
    await request(app).post("/products").send({ title: "T" }).expect(401);
    await request(app).post("/products").set(as(999)).send({ title: "T" }).expect(401);
    await request(app).post("/products").set({ "X-User-Id": "abc" }).send({ title: "T" }).expect(401);
  });
});

describe("products & inventory", () => {
  it("admin creates a product with initial stock; anyone can list it", async () => {
    const id = await createProduct(5);
    const res = await request(app).get(`/products/${id}`).expect(200);
    expect(res.body).toMatchObject({
      id,
      title: "Widget",
      description: "A fine widget",
      priceCents: 1999,
      quantity: 5,
    });
    const list = await request(app).get("/products").expect(200);
    expect(list.body).toHaveLength(1);
  });

  it("defaults stock to 0", async () => {
    const id = await createProduct();
    const res = await request(app).get(`/products/${id}`).expect(200);
    expect(res.body.quantity).toBe(0);
  });

  it("customer cannot create a product or add stock", async () => {
    const id = await createProduct();
    await request(app).post("/products").set(as(customerId)).send({ title: "T" }).expect(403);
    await request(app).post(`/products/${id}/inventory`).set(as(customerId)).send({ quantity: 1 }).expect(403);
  });

  it("admin adds stock", async () => {
    const id = await createProduct(2);
    const res = await request(app)
      .post(`/products/${id}/inventory`)
      .set(as(adminId))
      .send({ quantity: 3 })
      .expect(200);
    expect(res.body.quantity).toBe(5);
  });

  it("validates input", async () => {
    const id = await createProduct();
    await request(app).post("/products").set(as(adminId)).send({ title: "" }).expect(400);
    await request(app).post("/products").set(as(adminId)).send({ title: "T", priceCents: 100, initialQuantity: -1 }).expect(400);
    for (const quantity of [0, -2, 1.5, "3"]) {
      await request(app).post(`/products/${id}/inventory`).set(as(adminId)).send({ quantity }).expect(400);
    }
  });

  it("requires a non-negative whole-cent price", async () => {
    for (const priceCents of [undefined, -1, 9.99, "100"]) {
      await request(app).post("/products").set(as(adminId)).send({ title: "T", priceCents }).expect(400);
    }
    const free = await request(app).post("/products").set(as(adminId)).send({ title: "Free", priceCents: 0 }).expect(201);
    expect(free.body.priceCents).toBe(0);
  });

  it("404s for unknown product", async () => {
    await request(app).get("/products/999").expect(404);
    await request(app).post("/products/999/inventory").set(as(adminId)).send({ quantity: 1 }).expect(404);
    await request(app).post("/products/999/purchase").set(as(customerId)).send({ quantity: 1 }).expect(404);
  });
});

describe("purchase", () => {
  it("customer purchase deducts stock and records an order", async () => {
    const id = await createProduct(5);
    const res = await request(app)
      .post(`/products/${id}/purchase`)
      .set(as(customerId))
      .send({ quantity: 2 })
      .expect(201);
    expect(res.body.order).toMatchObject({
      userId: customerId,
      productId: id,
      quantity: 2,
      unitPriceCents: 1999,
      totalCents: 3998,
    });
    expect(res.body.product.quantity).toBe(3);
  });

  it("can buy the exact remaining stock", async () => {
    const id = await createProduct(2);
    const res = await request(app).post(`/products/${id}/purchase`).set(as(customerId)).send({ quantity: 2 }).expect(201);
    expect(res.body.product.quantity).toBe(0);
  });

  it("rejects overselling with 409 and leaves stock unchanged", async () => {
    const id = await createProduct(1);
    const res = await request(app)
      .post(`/products/${id}/purchase`)
      .set(as(customerId))
      .send({ quantity: 2 })
      .expect(409);
    expect(res.body.details).toEqual({ requested: 2, available: 1 });
    const after = await request(app).get(`/products/${id}`).expect(200);
    expect(after.body.quantity).toBe(1);
    const orders = await request(app).get("/orders").set(as(customerId)).expect(200);
    expect(orders.body).toHaveLength(0);
  });

  it("admin cannot purchase", async () => {
    const id = await createProduct(5);
    await request(app).post(`/products/${id}/purchase`).set(as(adminId)).send({ quantity: 1 }).expect(403);
  });

  it("rejects invalid purchase quantity", async () => {
    const id = await createProduct(5);
    await request(app).post(`/products/${id}/purchase`).set(as(customerId)).send({ quantity: 0 }).expect(400);
  });
});

describe("orders", () => {
  it("customers see only their own orders; admin sees all", async () => {
    const id = await createProduct(10);
    await request(app).post(`/products/${id}/purchase`).set(as(customerId)).send({ quantity: 1 }).expect(201);
    await request(app).post(`/products/${id}/purchase`).set(as(otherCustomerId)).send({ quantity: 2 }).expect(201);

    const mine = await request(app).get("/orders").set(as(customerId)).expect(200);
    expect(mine.body).toHaveLength(1);
    expect(mine.body[0].userId).toBe(customerId);

    const all = await request(app).get("/orders").set(as(adminId)).expect(200);
    expect(all.body).toHaveLength(2);
  });

  it("requires auth", async () => {
    await request(app).get("/orders").expect(401);
  });
});

describe("database migration", () => {
  it("adds price columns to a database created before prices existed", async () => {
    const dir = mkdtempSync(join(tmpdir(), "ecom-"));
    const file = join(dir, "old.db");
    try {
      const old = new Database(file);
      old.exec(`
        CREATE TABLE products (id INTEGER PRIMARY KEY AUTOINCREMENT, title TEXT NOT NULL,
          description TEXT NOT NULL, created_at TEXT NOT NULL DEFAULT 'x');
        CREATE TABLE inventory (product_id INTEGER PRIMARY KEY, quantity INTEGER NOT NULL,
          updated_at TEXT NOT NULL DEFAULT 'x');
        CREATE TABLE orders (id INTEGER PRIMARY KEY AUTOINCREMENT, user_id INTEGER NOT NULL,
          product_id INTEGER NOT NULL, quantity INTEGER NOT NULL, created_at TEXT NOT NULL DEFAULT 'x');
        INSERT INTO products (title, description) VALUES ('Old', '');
        INSERT INTO inventory (product_id, quantity) VALUES (1, 3);
      `);
      old.close();

      const migrated = createApp(openDb(file));
      const res = await request(migrated).get("/products/1").expect(200);
      expect(res.body).toMatchObject({ title: "Old", priceCents: 0, quantity: 3 });
    } finally {
      rmSync(dir, { recursive: true, force: true });
    }
  });
});

describe("misc", () => {
  it("malformed JSON returns 400", async () => {
    await request(app)
      .post("/users")
      .set("Content-Type", "application/json")
      .send("{bad json")
      .expect(400);
  });

  it("unknown route returns 404", async () => {
    await request(app).get("/nope").expect(404);
  });
});
