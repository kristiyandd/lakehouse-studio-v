export const MAX_UPLOAD_BYTES = 50 * 1024 * 1024;

const EXTENSIONS = [".csv", ".txt", ".tsv"];

export type UploadState =
  | { kind: "idle" }
  | { kind: "dragging" }
  | { kind: "invalid"; message: string }
  | { kind: "uploading"; filename: string }
  | { kind: "failed"; message: string };

export function checkFile(file: File): string | null {
  const name = file.name.toLowerCase();
  if (!EXTENSIONS.some((extension) => name.endsWith(extension))) {
    return `${file.name} is not a CSV file. Choose a .csv, .tsv or .txt export.`;
  }
  if (file.size === 0) return `${file.name} is empty.`;
  if (file.size > MAX_UPLOAD_BYTES) return `${file.name} is over the 50 MB limit.`;
  return null;
}

export function firstFile(files: FileList | null): File | null {
  return files?.[0] ?? null;
}
