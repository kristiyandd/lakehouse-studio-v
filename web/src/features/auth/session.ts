import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";

import { isUnauthorized } from "../../shared/api/http";
import { queryKeys } from "../../shared/api/keys";
import { fetchSession, signIn, signOut } from "./api";

export function useSession() {
  return useQuery({
    queryKey: queryKeys.session,
    queryFn: ({ signal }) => fetchSession(signal),
    staleTime: Infinity,
  });
}

export function useSignIn() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: ({ email, password }: { email: string; password: string }) => signIn(email, password),
    onSuccess: async (user) => {
      client.setQueryData(queryKeys.session, user);
      await client.invalidateQueries({ predicate: (query) => query.queryKey[0] !== queryKeys.session[0] });
    },
  });
}

export function useSignOut() {
  const client = useQueryClient();
  function forget() {
    client.removeQueries({ predicate: (query) => query.queryKey[0] !== queryKeys.session[0] });
    client.setQueryData(queryKeys.session, null);
  }
  return useMutation({
    mutationFn: signOut,
    onSuccess: () => {
      forget();
    },
    onError: (error) => {
      if (isUnauthorized(error)) forget();
    },
  });
}
