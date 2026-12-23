import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";

import { checked } from "../../shared/api/checked";
import { isSource, isSourcesResponse } from "../../shared/api/guards";
import { request } from "../../shared/api/http";
import { queryKeys } from "../../shared/api/keys";
import type { CreateSourceRequest, Source, SourceRules } from "../../shared/api/types";

async function fetchSources(signal: AbortSignal): Promise<Source[]> {
  const body = await request("/sources", { signal });
  return checked(body, isSourcesResponse, "the sources").sources;
}

async function createSource(name: string): Promise<Source> {
  const payload: CreateSourceRequest = { name };
  const body = await request("/sources", { method: "POST", json: payload });
  return checked(body, isSource, "the new source");
}

export function useSources() {
  return useQuery({
    queryKey: queryKeys.sources,
    queryFn: ({ signal }) => fetchSources(signal),
    staleTime: 15_000,
  });
}

export function useCreateSource() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: createSource,
    onSuccess: () => client.invalidateQueries({ queryKey: queryKeys.sources }),
  });
}

const DATE_ORDER_LABELS = { dmy: "Dates are day first", mdy: "Dates are month first" } as const;

export function describeRules(rules: SourceRules): string[] {
  const lines: string[] = [];
  if (rules.date_order !== undefined) lines.push(DATE_ORDER_LABELS[rules.date_order]);
  if (rules.decimal_mark !== undefined) {
    lines.push(rules.decimal_mark === "," ? "Decimal comma (12,50)" : "Decimal point (12.50)");
  }
  if (rules.encoding !== undefined) lines.push(`Encoding ${rules.encoding}`);
  return lines;
}
