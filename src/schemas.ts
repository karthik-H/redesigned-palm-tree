import { z } from "zod";

export const Role = z.enum(["customer", "admin"]);
export type Role = z.infer<typeof Role>;

const positiveInt = z.number().int().positive();

export const CreateUserBody = z.object({
  name: z.string().trim().min(1, "name is required").max(200),
  role: Role,
});

export const CreateProductBody = z.object({
  title: z.string().trim().min(1, "title is required").max(200),
  description: z.string().trim().max(5000).default(""),
  /** Price in the smallest currency unit (e.g. cents), to avoid floating-point rounding. */
  priceCents: z.number().int().nonnegative(),
  initialQuantity: z.number().int().nonnegative().default(0),
});

export const QuantityBody = z.object({ quantity: positiveInt });

export const IdParam = z.coerce.number().int().positive();

export interface User {
  id: number;
  name: string;
  role: Role;
  createdAt: string;
}

export interface ProductWithStock {
  id: number;
  title: string;
  description: string;
  priceCents: number;
  quantity: number;
  createdAt: string;
  updatedAt: string;
}

export interface Order {
  id: number;
  userId: number;
  productId: number;
  quantity: number;
  unitPriceCents: number;
  totalCents: number;
  createdAt: string;
}
