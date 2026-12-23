import { ImportList } from "../features/imports/ImportList";
import { UploadPanel } from "../features/imports/UploadPanel";
import { useSources } from "../features/sources/api";
import { SourceHeader } from "../features/sources/SourceHeader";

export function SourcePage({ sourceId }: { sourceId: number }) {
  const sources = useSources();
  const known = sources.data?.some((source) => source.id === sourceId) === true;

  return (
    <>
      <SourceHeader sourceId={sourceId} />
      {known ? (
        <>
          <UploadPanel sourceId={sourceId} />
          <ImportList sourceId={sourceId} />
        </>
      ) : null}
    </>
  );
}
