import {
  useInfiniteQuery,
  useMutation,
  useMutationState,
  useQuery,
  useQueryClient,
} from "@tanstack/react-query";

import { checked } from "../../shared/api/checked";
import { isImport, isImportsPage, isIssueGroupsResponse, isRowsPage } from "../../shared/api/guards";
import { errorMessage, hasStatus, request, uploadTimeout, withQuery } from "../../shared/api/http";
import { queryKeys } from "../../shared/api/keys";
import type { Import, ImportStatus, ResolutionRequest, RowStatus } from "../../shared/api/types";
import type { Inspection } from "./status";
import { hasInspection, isActive, pollInterval } from "./status";

const FIRST_PAGE: string | undefined = undefined;

function nextCursor(page: { next_cursor: string | null }): string | undefined {
  return page.next_cursor ?? undefined;
}

export function useImports(sourceId: number) {
  return useInfiniteQuery({
    queryKey: queryKeys.imports(sourceId),
    queryFn: async ({ pageParam, signal }) =>
      checked(
        await request(withQuery("/imports", { source_id: sourceId, cursor: pageParam }), { signal }),
        isImportsPage,
        "the imports",
      ),
    initialPageParam: FIRST_PAGE,
    getNextPageParam: nextCursor,
    staleTime: 5_000,
    refetchInterval: (query) =>
      query.state.data?.pages[0]?.imports.some((record) => isActive(record.status)) === true ? 3_000 : false,
  });
}

export function useImport(id: number) {
  return useQuery({
    queryKey: queryKeys.importDetail(id),
    queryFn: async ({ signal }) =>
      checked(await request(`/imports/${String(id)}`, { signal }), isImport, "the import"),
    staleTime: 1_000,
    refetchInterval: (query) => pollInterval(query.state.data?.status),
  });
}

export function useIssueGroups(id: number, status: ImportStatus, inspection: Inspection) {
  return useQuery({
    queryKey: [...queryKeys.issues(id), inspection],
    queryFn: async ({ signal }) =>
      checked(await request(`/imports/${String(id)}/issues`, { signal }), isIssueGroupsResponse, "the issues")
        .groups,
    enabled: hasInspection(status),
    staleTime: 60_000,
  });
}

export function useRows(
  id: number,
  rowStatus: RowStatus,
  importStatus: ImportStatus,
  inspection: Inspection,
) {
  return useInfiniteQuery({
    queryKey: [...queryKeys.rows(id, rowStatus), inspection],
    queryFn: async ({ pageParam, signal }) =>
      checked(
        await request(withQuery(`/imports/${String(id)}/rows`, { status: rowStatus, cursor: pageParam }), {
          signal,
        }),
        isRowsPage,
        "the rows",
      ),
    initialPageParam: FIRST_PAGE,
    getNextPageParam: nextCursor,
    enabled: hasInspection(importStatus),
    staleTime: 60_000,
  });
}

async function uploadFile(sourceId: number, file: File): Promise<Import> {
  const form = new FormData();
  form.append("file", file);
  const body = await request(`/sources/${String(sourceId)}/imports`, {
    method: "POST",
    form,
    timeoutMs: uploadTimeout(file.size),
  });
  return checked(body, isImport, "the new import");
}

export function useUpload(sourceId: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (file: File) => uploadFile(sourceId, file),
    onSuccess: async (record) => {
      client.setQueryData(queryKeys.importDetail(record.id), record);
      await Promise.all([
        client.invalidateQueries({ queryKey: queryKeys.imports(sourceId) }),
        client.invalidateQueries({ queryKey: queryKeys.sources }),
      ]);
    },
  });
}

function useImportAction(id: number, path: "resolutions" | "apply") {
  const client = useQueryClient();
  return useMutation({
    mutationKey: queryKeys.importAction(id, path),
    mutationFn: async (payload: ResolutionRequest) =>
      checked(
        await request(`/imports/${String(id)}/${path}`, { method: "POST", json: payload }),
        isImport,
        "the import",
      ),
    onError: async (error) => {
      if (hasStatus(error, 409) || hasStatus(error, 404)) {
        await client.invalidateQueries({ queryKey: queryKeys.importDetail(id) });
      }
    },
    onSuccess: async (record) => {
      client.setQueryData(queryKeys.importDetail(id), record);
      await Promise.all([
        client.invalidateQueries({ queryKey: queryKeys.imports(record.source_id) }),
        client.invalidateQueries({ queryKey: queryKeys.sources }),
        client.invalidateQueries({ queryKey: queryKeys.ordersAll }),
      ]);
    },
  });
}

export function useActionConflict(id: number): string | null {
  const states = useMutationState({
    filters: { mutationKey: queryKeys.importActions(id) },
    select: (mutation) => mutation.state,
  });
  const last = states.at(-1);
  return last?.status === "error" && hasStatus(last.error, 409) ? errorMessage(last.error) : null;
}

export function useResolve(id: number) {
  return useImportAction(id, "resolutions");
}

export function useApply(id: number) {
  return useImportAction(id, "apply");
}
