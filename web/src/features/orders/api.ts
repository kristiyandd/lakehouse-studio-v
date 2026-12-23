import { useInfiniteQuery } from "@tanstack/react-query";

import { checked } from "../../shared/api/checked";
import { isOrdersPage } from "../../shared/api/guards";
import { request, withQuery } from "../../shared/api/http";
import { queryKeys } from "../../shared/api/keys";

const FIRST_PAGE: string | undefined = undefined;

export function useOrders(sourceId: number | null) {
  return useInfiniteQuery({
    queryKey: queryKeys.orders(sourceId),
    queryFn: async ({ pageParam, signal }) =>
      checked(
        await request(withQuery("/orders", { source_id: sourceId, cursor: pageParam }), { signal }),
        isOrdersPage,
        "the orders",
      ),
    initialPageParam: FIRST_PAGE,
    getNextPageParam: (page) => page.next_cursor ?? undefined,
    staleTime: 10_000,
  });
}
