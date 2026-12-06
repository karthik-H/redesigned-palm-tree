import { Router } from "express";
import type { DB } from "../db.js";
import { notFound } from "../errors.js";
import { CreateUserBody, IdParam, type User } from "../schemas.js";

export function usersRouter(db: DB): Router {
  const router = Router();
  const insert = db.prepare("INSERT INTO users (name, role) VALUES (?, ?)");
  const byId = db.prepare(
    "SELECT id, name, role, created_at AS createdAt FROM users WHERE id = ?",
  );

  router.post("/", (req, res) => {
    const { name, role } = CreateUserBody.parse(req.body);
    const { lastInsertRowid } = insert.run(name, role);
    res.status(201).json(byId.get(lastInsertRowid) as User);
  });

  router.get("/:id", (req, res) => {
    const user = byId.get(IdParam.parse(req.params.id)) as User | undefined;
    if (!user) throw notFound("User");
    res.json(user);
  });

  return router;
}
