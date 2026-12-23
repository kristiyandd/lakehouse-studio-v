import { MutationCache, QueryCache, QueryClient } from "@tanstack/react-query";

import { isUnauthorized, retryable } from "../shared/api/http";
import { queryKeys } from "../shared/api/keys";

export function createQueryClient(): QueryClient {
  const client: QueryClient = new QueryClient({
    queryCache: new QueryCache({ onError: showSignInOn401 }),
    mutationCache: new MutationCache({ onError: showSignInOn401 }),
    defaultOptions: {
      queries: { retry: retryable, staleTime: 30_000 },
      mutations: { retry: false },
    },
  });

  function showSignInOn401(error: unknown) {
    if (isUnauthorized(error)) client.setQueryData(queryKeys.session, null);
  }

  return client;
}
