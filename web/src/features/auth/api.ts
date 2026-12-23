import { checked } from "../../shared/api/checked";
import { isSessionResponse } from "../../shared/api/guards";
import { isUnauthorized, request } from "../../shared/api/http";
import type { User } from "../../shared/api/types";

export async function fetchSession(signal: AbortSignal): Promise<User | null> {
  try {
    const body = await request("/session", { signal });
    return checked(body, isSessionResponse, "the session").user;
  } catch (error) {
    if (isUnauthorized(error)) return null;
    throw error;
  }
}

export async function signIn(email: string, password: string): Promise<User> {
  const body = await request("/session", { method: "POST", json: { email, password } });
  return checked(body, isSessionResponse, "the session").user;
}

export async function signOut(): Promise<void> {
  await request("/session", { method: "DELETE" });
}
