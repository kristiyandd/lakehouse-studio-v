export type Check = (value: unknown) => boolean;

export class ShapeError extends Error {
  constructor(what: string) {
    super(`The API sent ${what} in an unexpected shape.`);
    this.name = "ShapeError";
  }
}

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

export const str: Check = (value) => typeof value === "string";
export const num: Check = (value) => typeof value === "number" && Number.isFinite(value);
export const bool: Check = (value) => typeof value === "boolean";

export function nullable(check: Check): Check {
  return (value) => value === null || check(value);
}

export function optional(check: Check): Check {
  return (value) => value === undefined || check(value);
}

export function oneOf(...allowed: readonly string[]): Check {
  return (value) => typeof value === "string" && allowed.includes(value);
}

export function arrayOf(check: Check): Check {
  return (value) => Array.isArray(value) && value.every((item) => check(item));
}

export function shape(spec: Record<string, Check>): Check {
  return (value) => isRecord(value) && Object.entries(spec).every(([key, check]) => check(value[key]));
}

export function checked<T>(value: unknown, guard: (value: unknown) => value is T, what: string): T {
  if (guard(value)) return value;
  throw new ShapeError(what);
}
