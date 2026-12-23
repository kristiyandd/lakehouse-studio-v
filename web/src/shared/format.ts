const DOMAIN_TIME_ZONE = "Europe/Sofia";

const dateTime = new Intl.DateTimeFormat("en-GB", {
  timeZone: DOMAIN_TIME_ZONE,
  day: "numeric",
  month: "short",
  year: "numeric",
  hour: "2-digit",
  minute: "2-digit",
  timeZoneName: "short",
});

const calendarDate = new Intl.DateTimeFormat("en-GB", {
  timeZone: "UTC",
  day: "numeric",
  month: "short",
  year: "numeric",
});

const integer = new Intl.NumberFormat("en-GB");

const DECIMAL = /^-?\d+(\.\d+)?$/;

export function formatDateTime(iso: string): string {
  const date = new Date(iso);
  return Number.isNaN(date.getTime()) ? iso : dateTime.format(date);
}

export function formatCalendarDate(isoDate: string): string {
  const date = new Date(`${isoDate}T00:00:00Z`);
  return Number.isNaN(date.getTime()) ? isoDate : calendarDate.format(date);
}

export function formatCount(value: number): string {
  return integer.format(value);
}

function isDecimalLiteral(value: string): value is `${number}` {
  return DECIMAL.test(value);
}

export function formatAmount(amount: string, currency: string): string {
  if (!isDecimalLiteral(amount)) return `${amount} ${currency}`;
  try {
    const shown = new Intl.NumberFormat("en-GB", { style: "currency", currency });
    const minor = shown.resolvedOptions().minimumFractionDigits ?? 2;
    const scale = amount.split(".")[1]?.replace(/0+$/, "").length ?? 0;
    return new Intl.NumberFormat("en-GB", {
      style: "currency",
      currency,
      minimumFractionDigits: minor,
      maximumFractionDigits: Math.max(minor, scale),
    }).format(amount);
  } catch {
    return `${amount} ${currency}`;
  }
}

export function formatBytes(bytes: number): string {
  if (bytes < 1024) return `${String(bytes)} B`;
  if (bytes < 1024 * 1024) return `${(bytes / 1024).toFixed(1)} KB`;
  return `${(bytes / (1024 * 1024)).toFixed(1)} MB`;
}

export function plural(count: number, one: string, many: string): string {
  return `${formatCount(count)} ${count === 1 ? one : many}`;
}
