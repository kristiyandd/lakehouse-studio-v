import { useRef } from "react";
import type { MutateOptions } from "@tanstack/react-query";

type Mutate<TData, TError, TVariables, TContext> = (
  variables: TVariables,
  options?: MutateOptions<TData, TError, TVariables, TContext>,
) => void;

type Settled<TData, TError, TVariables, TContext> = Parameters<
  NonNullable<MutateOptions<TData, TError, TVariables, TContext>["onSettled"]>
>;

export function useSingleFlight<TData, TError, TVariables, TContext>(
  mutate: Mutate<TData, TError, TVariables, TContext>,
): Mutate<TData, TError, TVariables, TContext> {
  const busy = useRef(false);
  return (variables, options) => {
    if (busy.current) return;
    busy.current = true;
    mutate(variables, {
      ...options,
      onSettled: (...args: Settled<TData, TError, TVariables, TContext>) => {
        busy.current = false;
        return options?.onSettled?.(...args);
      },
    });
  };
}
