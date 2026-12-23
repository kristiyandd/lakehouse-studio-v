import { useState } from "react";
import type { SubmitEvent } from "react";

import { errorMessage } from "../../shared/api/http";
import { useSingleFlight } from "../../shared/api/singleFlight";
import type { DateOrder, DecimalMark, Import, ResolvableEncoding } from "../../shared/api/types";
import { useResolve } from "./api";
import {
  buildResolution,
  defaultEncoding,
  ENCODINGS,
  needsDateOrder,
  needsDecimalMark,
  needsEncoding,
} from "./status";

const DATE_CHOICES: { value: DateOrder; label: string }[] = [
  { value: "dmy", label: "Day first (03/04 = 3 April)" },
  { value: "mdy", label: "Month first (03/04 = March 4)" },
];

const DECIMAL_CHOICES: { value: DecimalMark; label: string }[] = [
  { value: ",", label: "Comma (1.234 = one thousand two hundred thirty-four)" },
  { value: ".", label: "Dot (1.234 = one point two three four)" },
];

function isEncoding(value: string): value is ResolvableEncoding {
  return ENCODINGS.some((encoding) => encoding === value);
}

export function AmbiguityPanel({ record }: { record: Import }) {
  const askDateOrder = needsDateOrder(record.dialect);
  const askEncoding = needsEncoding(record.dialect);
  const askDecimalMark = needsDecimalMark(record.dialect);
  const [decimalMark, setDecimalMark] = useState<DecimalMark | null>(null);
  const [dateOrder, setDateOrder] = useState<DateOrder | null>(null);
  const [encoding, setEncoding] = useState<ResolvableEncoding>(defaultEncoding(record.dialect?.encoding));
  const [problem, setProblem] = useState<string | null>(null);
  const resolve = useResolve(record.id);
  const resolveOnce = useSingleFlight(resolve.mutate);

  function handleSubmit(event: SubmitEvent<HTMLFormElement>) {
    event.preventDefault();
    const result = buildResolution({
      askDateOrder,
      dateOrder,
      askEncoding,
      encoding,
      askDecimalMark,
      decimalMark,
    });
    if (!result.ok) {
      setProblem(result.message);
      return;
    }
    setProblem(null);
    resolveOnce(result.request);
  }

  const shownError = problem ?? (resolve.isError ? errorMessage(resolve.error) : null);

  return (
    <section className="section ambiguity" aria-labelledby="ambiguity-title">
      <h2 id="ambiguity-title">Settle for this source</h2>
      <p className="muted">
        Your answer becomes a rule of the source: this file is inspected again, and the next upload uses it on
        its own.
      </p>
      <form onSubmit={handleSubmit} noValidate>
        {askDateOrder ? (
          <fieldset className="choice-group">
            <legend>How are dates written in this source?</legend>
            {DATE_CHOICES.map((choice) => (
              <label key={choice.value} className="choice">
                <input
                  type="radio"
                  name="date_order"
                  value={choice.value}
                  checked={dateOrder === choice.value}
                  onChange={() => {
                    setDateOrder(choice.value);
                  }}
                />
                <span>{choice.label}</span>
              </label>
            ))}
          </fieldset>
        ) : null}
        {askDecimalMark ? (
          <fieldset className="choice-group">
            <legend>Which mark separates decimals in this source?</legend>
            {DECIMAL_CHOICES.map((choice) => (
              <label key={choice.value} className="choice">
                <input
                  type="radio"
                  name="decimal_mark"
                  value={choice.value}
                  checked={decimalMark === choice.value}
                  onChange={() => {
                    setDecimalMark(choice.value);
                  }}
                />
                <span>{choice.label}</span>
              </label>
            ))}
          </fieldset>
        ) : null}
        {askEncoding ? (
          <div className="choice-group">
            <label className="field">
              <span>
                Text encoding (detected {record.dialect?.encoding ?? "unknown"}, but not certain). Confirm it
                or pick another.
              </span>
              <select
                name="encoding"
                value={encoding}
                onChange={(event) => {
                  if (isEncoding(event.target.value)) setEncoding(event.target.value);
                }}
              >
                {ENCODINGS.map((option) => (
                  <option key={option} value={option}>
                    {option}
                  </option>
                ))}
              </select>
            </label>
          </div>
        ) : null}
        {shownError === null ? null : (
          <p role="alert" className="field-error">
            {shownError}
          </p>
        )}
        <button type="submit" className="button button-primary" disabled={resolve.isPending}>
          {resolve.isPending ? "Saving…" : "Save rule and inspect again"}
        </button>
      </form>
    </section>
  );
}
