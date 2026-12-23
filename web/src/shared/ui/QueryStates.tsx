import type { ReactNode } from "react";

import { errorMessage, hasStatus } from "../api/http";

export function Loading({ label }: { label: string }) {
  return (
    <p className="muted" role="status">
      {label}
    </p>
  );
}

export function ErrorNote({ error, onRetry }: { error: unknown; onRetry?: () => void }) {
  return (
    <div role="alert" className="notice notice-error">
      <p>{errorMessage(error)}</p>
      {onRetry === undefined || hasStatus(error, 404) ? null : (
        <button type="button" className="button button-quiet" onClick={onRetry}>
          Try again
        </button>
      )}
    </div>
  );
}

interface Pages {
  isFetchNextPageError: boolean;
  fetchNextPage: () => Promise<unknown>;
  refetch: () => Promise<unknown>;
}

export function retryPages(query: Pages): Promise<unknown> {
  return query.isFetchNextPageError ? query.fetchNextPage() : query.refetch();
}

export function Empty({ children }: { children: ReactNode }) {
  return <p className="empty">{children}</p>;
}

interface LoadMoreProps {
  hasMore: boolean;
  loading: boolean;
  onLoad: () => void;
  label: string;
}

export function LoadMore({ hasMore, loading, onLoad, label }: LoadMoreProps) {
  if (!hasMore) return null;
  return (
    <button type="button" className="button button-quiet load-more" onClick={onLoad} disabled={loading}>
      {loading ? "Loading…" : label}
    </button>
  );
}
