import { useState } from "react";
import type { SubmitEvent } from "react";

import { errorMessage } from "../../shared/api/http";
import { useSignIn } from "./session";

export function SignInForm() {
  const [email, setEmail] = useState("");
  const [password, setPassword] = useState("");
  const signIn = useSignIn();

  function handleSubmit(event: SubmitEvent<HTMLFormElement>) {
    event.preventDefault();
    signIn.mutate({ email: email.trim(), password });
  }

  return (
    <main className="signin" id="main">
      <form className="signin-card" onSubmit={handleSubmit} aria-labelledby="signin-title">
        <h1 id="signin-title">CSV Triage</h1>
        <p className="muted">Sign in to check and import your shops' order files.</p>
        <label className="field">
          <span>Email</span>
          <input
            type="email"
            name="email"
            autoComplete="username"
            required
            value={email}
            onChange={(event) => {
              setEmail(event.target.value);
            }}
          />
        </label>
        <label className="field">
          <span>Password</span>
          <input
            type="password"
            name="password"
            autoComplete="current-password"
            required
            value={password}
            onChange={(event) => {
              setPassword(event.target.value);
            }}
          />
        </label>
        {signIn.isError ? (
          <p role="alert" className="field-error">
            {errorMessage(signIn.error)}
          </p>
        ) : null}
        <button type="submit" className="button button-primary" disabled={signIn.isPending}>
          {signIn.isPending ? "Signing in…" : "Sign in"}
        </button>
      </form>
    </main>
  );
}
