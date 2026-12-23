import { useId, useState } from "react";
import type { ChangeEvent, DragEvent } from "react";

import { errorMessage } from "../../shared/api/http";
import { useSingleFlight } from "../../shared/api/singleFlight";
import { navigate } from "../../shared/router/navigation";
import { paths } from "../../shared/router/routes";
import { useUpload } from "./api";
import { checkFile, firstFile } from "./upload";
import type { UploadState } from "./upload";

function stateMessage(state: UploadState): string {
  switch (state.kind) {
    case "idle":
      return "";
    case "dragging":
      return "Drop the file to upload it.";
    case "uploading":
      return `Uploading ${state.filename}…`;
    case "invalid":
    case "failed":
      return state.message;
  }
}

export function UploadPanel({ sourceId }: { sourceId: number }) {
  const [state, setState] = useState<UploadState>({ kind: "idle" });
  const upload = useUpload(sourceId);
  const uploadOnce = useSingleFlight(upload.mutate);
  const inputId = useId();
  const busy = state.kind === "uploading";

  function startUpload(file: File | null) {
    if (file === null) return;
    const problem = checkFile(file);
    if (problem !== null) {
      setState({ kind: "invalid", message: problem });
      return;
    }
    setState({ kind: "uploading", filename: file.name });
    uploadOnce(file, {
      onSuccess: (record) => {
        setState({ kind: "idle" });
        navigate(paths.importDetail(record.id));
      },
      onError: (error) => {
        setState({ kind: "failed", message: `Upload failed. ${errorMessage(error)}` });
      },
    });
  }

  function handleChange(event: ChangeEvent<HTMLInputElement>) {
    startUpload(firstFile(event.target.files));
    event.target.value = "";
  }

  function handleDragOver(event: DragEvent<HTMLDivElement>) {
    event.preventDefault();
    if (!busy && state.kind !== "dragging") setState({ kind: "dragging" });
  }

  function handleDragLeave() {
    if (state.kind === "dragging") setState({ kind: "idle" });
  }

  function handleDrop(event: DragEvent<HTMLDivElement>) {
    event.preventDefault();
    if (busy) return;
    setState({ kind: "idle" });
    startUpload(firstFile(event.dataTransfer.files));
  }

  const problem = state.kind === "invalid" || state.kind === "failed";

  return (
    <section className="section" aria-labelledby="upload-title">
      <h2 id="upload-title">Upload a file</h2>
      <div
        className="dropzone"
        data-state={state.kind}
        onDragOver={handleDragOver}
        onDragLeave={handleDragLeave}
        onDrop={handleDrop}
      >
        <p>Drag an order export here, or</p>
        <input
          id={inputId}
          className="visually-hidden-input"
          type="file"
          accept=".csv,.txt,.tsv,text/csv,text/plain"
          disabled={busy}
          onChange={handleChange}
        />
        <label htmlFor={inputId} className="button button-primary file-button" data-disabled={busy}>
          Choose a CSV file
        </label>
        <p className="muted small">
          CSV or plain text, up to 50 MB. UTF-8 or a Windows code page; comma, semicolon, tab or pipe; ISO or
          d/m/y dates.
        </p>
      </div>
      <p role="status" className="muted">
        {problem ? "" : stateMessage(state)}
      </p>
      {problem ? (
        <p role="alert" className="field-error">
          {stateMessage(state)}
        </p>
      ) : null}
    </section>
  );
}
