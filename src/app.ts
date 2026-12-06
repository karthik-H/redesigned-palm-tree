import express, { type Express } from "express";
import type { DB } from "./db.js";
import { errorHandler, HttpError } from "./errors.js";
import { ordersRouter } from "./routes/orders.js";
import { productsRouter } from "./routes/products.js";
import { usersRouter } from "./routes/users.js";

export function createApp(db: DB): Express {
  const app = express();
  app.use(express.json());

  app.get("/health", (_req, res) => {
    res.json({ ok: true });
  });
  app.use("/users", usersRouter(db));
  app.use("/products", productsRouter(db));
  app.use("/orders", ordersRouter(db));

  app.use((_req, _res, next) => next(new HttpError(404, "Route not found")));
  app.use(errorHandler);
  return app;
}
