import { describe, expectTypeOf, it } from "vitest";

import type * as Api from "../../generated/types.gen";
import type * as Hand from "./types";

describe("API contract", () => {
  it("keeps every hand-written response type equal to the one generated from the server's OpenAPI spec", () => {
    expectTypeOf<Hand.SessionResponse>().toEqualTypeOf<Api.Session>();
    expectTypeOf<Hand.Source>().toEqualTypeOf<Api.Source>();
    expectTypeOf<Hand.SourcesResponse>().toEqualTypeOf<Api.SourcesResponse>();
    expectTypeOf<Hand.Dialect>().toEqualTypeOf<Api.Dialect>();
    expectTypeOf<Hand.Issue>().toEqualTypeOf<Api.Issue>();
    expectTypeOf<Hand.Import>().toEqualTypeOf<Api.Import>();
    expectTypeOf<Hand.ImportsPage>().toEqualTypeOf<Api.ImportsPage>();
    expectTypeOf<Hand.IssueGroupsResponse>().toEqualTypeOf<Api.IssueGroupsResponse>();
    expectTypeOf<Hand.RowsPage>().toEqualTypeOf<Api.RowsPage>();
    expectTypeOf<Hand.OrdersPage>().toEqualTypeOf<Api.OrdersPage>();
    expectTypeOf<Hand.ApiErrorBody>().toEqualTypeOf<Api.ApiError>();
  });

  it("sends only requests the server's spec accepts", () => {
    expectTypeOf<Hand.ResolutionRequest>().toEqualTypeOf<Api.ResolutionRequest>();
    expectTypeOf<Hand.SourceRules>().toEqualTypeOf<Api.SourceRules>();
  });
});
