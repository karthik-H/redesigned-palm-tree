import { Router } from "express";
import { authenticate } from "../auth.js";
import type { DB } from "../db.js";
import type { Order } from "../schemas.js";

export function ordersRouter(db: DB): Router {
  const router = Router();
  const cols =
    "id, user_id AS userId, product_id AS productId, quantity, unit_price_cents AS unitPriceCents, quantity * unit_price_cents AS totalCents, created_at AS createdAt";
  const all = db.prepare(`SELECT ${cols} FROM orders ORDER BY id`);
  const forUser = db.prepare(`SELECT ${cols} FROM orders WHERE user_id = ? ORDER BY id`);

  // Admins see every order; customers see only their own.
  router.get("/", authenticate(db), (req, res) => {
    const user = req.user!;
    const orders = (user.role === "admin" ? all.all() : forUser.all(user.id)) as Order[];
    res.json(orders);
  });

  return router;
}
