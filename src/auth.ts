import type { RequestHandler } from "express";
import type { DB } from "./db.js";
import { HttpError } from "./errors.js";
import type { Role, User } from "./schemas.js";

declare global {
  // eslint-disable-next-line @typescript-eslint/no-namespace
  namespace Express {
    interface Request {
      user?: User;
    }
  }
}

/**
 * Identifies the caller from the X-User-Id header.
 * NOTE: placeholder auth — it trusts the header. Swap for JWT/sessions before production.
 */
export function authenticate(db: DB): RequestHandler {
  const find = db.prepare(
    "SELECT id, name, role, created_at AS createdAt FROM users WHERE id = ?",
  );
  return (req, _res, next) => {
    const raw = req.header("x-user-id");
    const id = Number(raw);
    if (!raw || !Number.isInteger(id) || id <= 0) {
      return next(new HttpError(401, "Missing or invalid X-User-Id header"));
    }
    const user = find.get(id) as User | undefined;
    if (!user) return next(new HttpError(401, "Unknown user"));
    req.user = user;
    next();
  };
}

export function requireRole(...roles: Role[]): RequestHandler {
  return (req, _res, next) => {
    if (!req.user || !roles.includes(req.user.role)) {
      return next(new HttpError(403, `Requires role: ${roles.join(" or ")}`));
    }
    next();
  };
}
