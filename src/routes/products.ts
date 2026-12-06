import { Router } from "express";
import { authenticate, requireRole } from "../auth.js";
import type { DB } from "../db.js";
import { HttpError, notFound } from "../errors.js";
import {
  CreateProductBody,
  IdParam,
  QuantityBody,
  type Order,
  type ProductWithStock,
} from "../schemas.js";

const PRODUCT_SELECT = `
  SELECT p.id, p.title, p.description, p.price_cents AS priceCents, i.quantity,
         p.created_at AS createdAt, i.updated_at AS updatedAt
  FROM products p JOIN inventory i ON i.product_id = p.id`;

export function productsRouter(db: DB): Router {
  const router = Router();
  const auth = authenticate(db);

  const list = db.prepare(`${PRODUCT_SELECT} ORDER BY p.id`);
  const byId = db.prepare(`${PRODUCT_SELECT} WHERE p.id = ?`);
  const insertProduct = db.prepare("INSERT INTO products (title, description, price_cents) VALUES (?, ?, ?)");
  const insertInventory = db.prepare("INSERT INTO inventory (product_id, quantity) VALUES (?, ?)");
  const addStock = db.prepare(`
    UPDATE inventory
    SET quantity = quantity + ?, updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now')
    WHERE product_id = ?`);
  // Check-and-decrement in one statement: never lets stock go negative.
  const takeStock = db.prepare(`
    UPDATE inventory
    SET quantity = quantity - ?, updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now')
    WHERE product_id = ? AND quantity >= ?`);
  const insertOrder = db.prepare(
    "INSERT INTO orders (user_id, product_id, quantity, unit_price_cents) VALUES (?, ?, ?, ?)",
  );
  const orderById = db.prepare(
    `SELECT id, user_id AS userId, product_id AS productId, quantity, unit_price_cents AS unitPriceCents, quantity * unit_price_cents AS totalCents, created_at AS createdAt
     FROM orders WHERE id = ?`,
  );

  const getProduct = (id: number) => byId.get(id) as ProductWithStock | undefined;

  const createProduct = db.transaction(
    (title: string, description: string, priceCents: number, quantity: number) => {
      const { lastInsertRowid } = insertProduct.run(title, description, priceCents);
      insertInventory.run(lastInsertRowid, quantity);
      return Number(lastInsertRowid);
    },
  );

  const purchase = db.transaction((userId: number, productId: number, quantity: number) => {
    const product = getProduct(productId);
    if (!product) throw notFound("Product");
    if (takeStock.run(quantity, productId, quantity).changes === 0) {
      throw new HttpError(409, "Insufficient stock", {
        requested: quantity,
        available: product.quantity,
      });
    }
    const { lastInsertRowid } = insertOrder.run(userId, productId, quantity, product.priceCents);
    return {
      order: orderById.get(lastInsertRowid) as Order,
      product: getProduct(productId)!,
    };
  });

  router.get("/", (_req, res) => {
    res.json(list.all() as ProductWithStock[]);
  });

  router.get("/:id", (req, res) => {
    const product = getProduct(IdParam.parse(req.params.id));
    if (!product) throw notFound("Product");
    res.json(product);
  });

  router.post("/", auth, requireRole("admin"), (req, res) => {
    const { title, description, priceCents, initialQuantity } = CreateProductBody.parse(req.body);
    const id = createProduct(title, description, priceCents, initialQuantity);
    res.status(201).json(getProduct(id));
  });

  router.post("/:id/inventory", auth, requireRole("admin"), (req, res) => {
    const id = IdParam.parse(req.params.id);
    const { quantity } = QuantityBody.parse(req.body);
    if (addStock.run(quantity, id).changes === 0) throw notFound("Product");
    res.json(getProduct(id));
  });

  router.post("/:id/purchase", auth, requireRole("customer"), (req, res) => {
    const id = IdParam.parse(req.params.id);
    const { quantity } = QuantityBody.parse(req.body);
    res.status(201).json(purchase(req.user!.id, id, quantity));
  });

  return router;
}
