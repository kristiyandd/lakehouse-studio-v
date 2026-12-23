import { ShapeError } from "./checked";
import { isApiErrorBody } from "./guards";

const BASE = "/api/v1";
const MAX_RETRIES = 3;
const READ_TIMEOUT_MS = 20_000;
const UPLOAD_GRACE_MS = 60_000;
const SLOWEST_UPLOAD_BYTES_PER_MS = 32;

export function uploadTimeout(bytes: number): number {
  return UPLOAD_GRACE_MS + Math.ceil(bytes / SLOWEST_UPLOAD_BYTES_PER_MS);
}

const FALLBACK_MESSAGES: Record<number, string> = {
  401: "Sign in to continue.",
  403: "This action is not allowed.",
  404: "Not found.",
  409: "This changed in the meantime. The page now shows its current state.",
  413: "The file is over the 50 MB limit.",
  415: "Only CSV or plain-text files can be imported.",
  422: "The request was refused.",
  429: "Too many attempts. Wait a few minutes, then try again.",
  500: "The server hit an error. Try again in a moment.",
  502: "The server is not answering. Try again in a moment.",
  503: "The server is busy or being updated. Try again in a moment.",
  504: "The server took too long to answer. Try again in a moment.",
};

const OFFLINE = "Cannot reach the server. Check the connection, then try again.";
const TIMED_OUT = "The server did not answer in time. Try again.";
const MISMATCH =
  "The server sent data this page does not understand. Reload the page; if it stays, report it.";

export class ApiError extends Error {
  readonly status: number;
  readonly details: Record<string, unknown> | undefined;

  constructor(status: number, message: string, details?: Record<string, unknown>) {
    super(message);
    this.name = "ApiError";
    this.status = status;
    this.details = details;
  }
}

export class NetworkError extends Error {
  constructor(message: string) {
    super(message);
    this.name = "NetworkError";
  }
}

export function isUnauthorized(error: unknown): boolean {
  return error instanceof ApiError && error.status === 401;
}

export function hasStatus(error: unknown, status: number): boolean {
  return error instanceof ApiError && error.status === status;
}

export function retryable(failureCount: number, error: unknown): boolean {
  if (error instanceof ShapeError) return false;
  if (error instanceof ApiError && error.status >= 400 && error.status < 500) return false;
  return failureCount < MAX_RETRIES;
}

export function errorMessage(error: unknown): string {
  if (error instanceof ShapeError) return MISMATCH;
  if (error instanceof Error) return error.message;
  return "Something went wrong.";
}

export function fieldErrors(error: unknown, field: string): string[] {
  if (!(error instanceof ApiError) || error.details === undefined) return [];
  const value = error.details[field];
  return Array.isArray(value) ? value.filter((item) => typeof item === "string") : [];
}

interface RequestOptions {
  method?: "GET" | "POST" | "DELETE";
  json?: unknown;
  form?: FormData;
  signal?: AbortSignal;
  timeoutMs?: number;
}

function deadline(options: RequestOptions): AbortSignal {
  const timeout = AbortSignal.timeout(options.timeoutMs ?? READ_TIMEOUT_MS);
  return options.signal === undefined ? timeout : AbortSignal.any([options.signal, timeout]);
}

function buildInit(options: RequestOptions, signal: AbortSignal): RequestInit {
  const init: RequestInit = {
    method: options.method ?? "GET",
    credentials: "same-origin",
    headers: { Accept: "application/json" },
    signal,
  };
  if (options.json !== undefined) {
    init.headers = { Accept: "application/json", "Content-Type": "application/json" };
    init.body = JSON.stringify(options.json);
  } else if (options.form !== undefined) {
    init.body = options.form;
  } else if (init.method !== "GET") {
    init.headers = { Accept: "application/json", "Content-Type": "application/json" };
  }
  return init;
}

async function readBody(response: Response): Promise<unknown> {
  const text = await response.text();
  if (text === "") return null;
  try {
    const parsed: unknown = JSON.parse(text);
    return parsed;
  } catch {
    return null;
  }
}

export function withQuery(path: string, params: Record<string, string | number | null | undefined>): string {
  const search = new URLSearchParams();
  for (const [key, value] of Object.entries(params)) {
    if (value !== null && value !== undefined && value !== "") search.set(key, String(value));
  }
  const query = search.toString();
  return query === "" ? path : `${path}?${query}`;
}

function failure(error: unknown, options: RequestOptions, signal: AbortSignal): unknown {
  if (options.signal?.aborted === true) return error;
  if (signal.aborted) return new NetworkError(TIMED_OUT);
  if (error instanceof TypeError) return new NetworkError(OFFLINE);
  return error;
}

async function exchange(path: string, options: RequestOptions): Promise<[Response, unknown]> {
  const signal = deadline(options);
  try {
    const response = await fetch(`${BASE}${path}`, buildInit(options, signal));
    return [response, await readBody(response)];
  } catch (error) {
    throw failure(error, options, signal);
  }
}

export async function request(path: string, options: RequestOptions = {}): Promise<unknown> {
  const [response, body] = await exchange(path, options);
  if (response.ok) return body;
  if (isApiErrorBody(body)) throw new ApiError(response.status, body.error, body.details);
  throw new ApiError(
    response.status,
    FALLBACK_MESSAGES[response.status] ?? `Request failed (${String(response.status)}).`,
  );
}
