import type { Dialect, ImportCounts } from "../../shared/api/types";
import { formatCount } from "../../shared/format";
import { describeDateOrder, describeDecimalMark, describeSeparator } from "./status";

interface DialectPart {
  key: string;
  label: string;
  value: string;
  guessed: boolean;
}

function dialectParts(dialect: Dialect): DialectPart[] {
  return [
    { key: "encoding", label: "Encoding", value: dialect.encoding, guessed: dialect.encoding_guessed },
    { key: "delimiter", label: "Delimiter", value: describeSeparator(dialect.col_sep), guessed: false },
    {
      key: "decimal",
      label: "Decimal mark",
      value: describeDecimalMark(dialect.decimal_mark),
      guessed: dialect.decimal_mark_guessed === true,
    },
    {
      key: "dates",
      label: "Date order",
      value: describeDateOrder(dialect.date_order),
      guessed: dialect.date_order === "unknown",
    },
  ];
}

export function DialectStrip({ dialect }: { dialect: Dialect | null }) {
  return (
    <section className="section" aria-labelledby="dialect-title">
      <h2 id="dialect-title">How the file is written</h2>
      {dialect === null ? (
        <p className="muted">Not worked out yet.</p>
      ) : (
        <dl className="dialect">
          {dialectParts(dialect).map((part) => (
            <div key={part.key} className="dialect-part" data-guessed={part.guessed}>
              <dt>{part.label}</dt>
              <dd>
                <span className="dialect-value">{part.value}</span>
                {part.guessed ? <span className="guess-tag">guessed, please confirm</span> : null}
              </dd>
            </div>
          ))}
        </dl>
      )}
    </section>
  );
}

const ROW_FIGURES = [
  { key: "rows", label: "Rows read" },
  { key: "accepted", label: "Accepted" },
  { key: "rejected", label: "Rejected" },
  { key: "ambiguous", label: "Two readings" },
  { key: "warnings", label: "Warnings" },
] as const;

export function Figures({ counts }: { counts: ImportCounts }) {
  return (
    <section className="section" aria-labelledby="figures-title">
      <h2 id="figures-title">Rows</h2>
      <dl className="figures">
        {ROW_FIGURES.map((figure) => (
          <div key={figure.key} className="figure" data-kind={figure.key}>
            <dt>{figure.label}</dt>
            <dd>{formatCount(counts[figure.key])}</dd>
          </div>
        ))}
      </dl>
    </section>
  );
}
