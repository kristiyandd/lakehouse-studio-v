import { lazy, Suspense, useEffect, useRef } from "react";

import { useSession, useSignOut } from "../features/auth/session";
import { SignInForm } from "../features/auth/SignInForm";
import type { User } from "../shared/api/types";
import { errorMessage } from "../shared/api/http";
import { Link, useRoute } from "../shared/router/navigation";
import { paths } from "../shared/router/routes";
import type { Route } from "../shared/router/routes";
import { ErrorBoundary } from "../shared/ui/ErrorBoundary";
import { ErrorNote, Loading } from "../shared/ui/QueryStates";

const SourcesPage = lazy(async () => ({
  default: (await import("../features/sources/SourcesPage")).SourcesPage,
}));
const SourcePage = lazy(async () => ({ default: (await import("./SourcePage")).SourcePage }));
const ImportDetail = lazy(async () => ({
  default: (await import("../features/imports/ImportDetail")).ImportDetail,
}));
const OrdersPage = lazy(async () => ({
  default: (await import("../features/orders/OrdersPage")).OrdersPage,
}));

function View({ route }: { route: Route }) {
  switch (route.name) {
    case "sources":
      return <SourcesPage />;
    case "source":
      return <SourcePage sourceId={route.id} />;
    case "import":
      return <ImportDetail importId={route.id} />;
    case "orders":
      return <OrdersPage sourceId={route.sourceId} />;
    case "notFound":
      return (
        <>
          <h1>Page not found</h1>
          <p>
            <Link to={paths.sources()}>Go to your sources</Link>
          </p>
        </>
      );
  }
}

function routeKey(route: Route): string {
  return JSON.stringify(route);
}

function routeTitle(route: Route): string {
  switch (route.name) {
    case "sources":
      return "Sources";
    case "source":
      return `Source #${String(route.id)}`;
    case "import":
      return `Import #${String(route.id)}`;
    case "orders":
      return "Orders";
    case "notFound":
      return "Page not found";
  }
}

function useRouteFocus(route: Route) {
  const main = useRef<HTMLElement>(null);
  const key = routeKey(route);
  const first = useRef(true);
  useEffect(() => {
    document.title = `${routeTitle(route)} · CSV Triage`;
    if (first.current) {
      first.current = false;
      return;
    }
    window.scrollTo(0, 0);
    main.current?.focus();
  }, [key, route]);
  return main;
}

function Shell({ user }: { user: User }) {
  const route = useRoute();
  const signOut = useSignOut();
  const main = useRouteFocus(route);

  return (
    <>
      <a href="#main" className="skip-link">
        Skip to content
      </a>
      <header className="topbar">
        <Link to={paths.sources()} className="brand">
          CSV Triage
        </Link>
        <nav aria-label="Main">
          <ul>
            <li>
              <Link to={paths.sources()} aria-current={route.name === "sources" ? "page" : undefined}>
                Sources
              </Link>
            </li>
            <li>
              <Link to={paths.orders()} aria-current={route.name === "orders" ? "page" : undefined}>
                Orders
              </Link>
            </li>
          </ul>
        </nav>
        <span className="who">{user.email}</span>
        <button
          type="button"
          className="button button-quiet"
          disabled={signOut.isPending}
          onClick={() => {
            signOut.mutate();
          }}
        >
          {signOut.isPending ? "Signing out…" : "Sign out"}
        </button>
        {signOut.isError ? (
          <p role="alert" className="field-error">
            {errorMessage(signOut.error)}
          </p>
        ) : null}
      </header>
      <main id="main" className="page" ref={main} tabIndex={-1}>
        <ErrorBoundary key={routeKey(route)}>
          <Suspense fallback={<Loading label="Loading…" />}>
            <View route={route} />
          </Suspense>
        </ErrorBoundary>
      </main>
    </>
  );
}

export function App() {
  const session = useSession();

  if (session.isPending) return <Loading label="Checking your session…" />;
  if (session.isError) {
    return (
      <main className="page">
        <ErrorNote
          error={session.error}
          onRetry={() => {
            void session.refetch();
          }}
        />
      </main>
    );
  }
  if (session.data === null) return <SignInForm />;
  return <Shell user={session.data} />;
}
