import type { MutateOptions } from "@tanstack/react-query";
import { act, renderHook } from "@testing-library/react";
import { describe, expect, it, vi } from "vitest";

import { useSingleFlight } from "./api/singleFlight";

type Options = MutateOptions<string, Error, number, undefined>;
type Settle = NonNullable<Options["onSettled"]>;
type Context = Parameters<Settle>[4];

describe("useSingleFlight", () => {
  it("drops a second call while the first is in flight and lets the next one through once it settles", () => {
    const settles: Settle[] = [];
    const mutate = vi.fn((_variables: number, options?: Options) => {
      if (options?.onSettled) settles.push(options.onSettled);
    });
    const callerSettled = vi.fn();
    const context = {} as Context;
    const { result } = renderHook(() => useSingleFlight(mutate));

    act(() => {
      result.current(1, { onSettled: callerSettled });
      result.current(2);
    });
    expect(mutate).toHaveBeenCalledTimes(1);
    expect(mutate.mock.calls[0]?.[0]).toBe(1);

    act(() => {
      settles[0]?.("ok", null, 1, undefined, context);
    });
    expect(callerSettled).toHaveBeenCalledWith("ok", null, 1, undefined, context);

    act(() => {
      result.current(3);
    });
    expect(mutate).toHaveBeenCalledTimes(2);
    expect(mutate.mock.calls[1]?.[0]).toBe(3);
  });

  it("passes a failure on to the caller and lets a retry through", () => {
    const settles: Settle[] = [];
    const mutate = vi.fn((_variables: number, options?: Options) => {
      if (options?.onSettled) settles.push(options.onSettled);
    });
    const callerSettled = vi.fn();
    const failure = new Error("offline");
    const context = {} as Context;
    const { result } = renderHook(() => useSingleFlight(mutate));

    act(() => {
      result.current(1, { onSettled: callerSettled });
    });
    act(() => {
      settles[0]?.(undefined, failure, 1, undefined, context);
    });
    expect(callerSettled).toHaveBeenCalledWith(undefined, failure, 1, undefined, context);

    act(() => {
      result.current(1);
    });
    expect(mutate).toHaveBeenCalledTimes(2);
  });
});
