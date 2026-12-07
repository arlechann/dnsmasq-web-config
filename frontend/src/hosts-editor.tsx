import type { JSX } from "preact";
import { useRef, useState } from "preact/hooks";
import { saveHosts } from "./hosts-api";
import type { ApiIssue, HostInput, HostRecord } from "./hosts-api";
import { IssueList } from "./issue-list";

interface HostDraft extends HostInput {
  id: number;
}

interface RowDrag {
  rowId: number;
  pointerId: number;
  targetId?: number;
}

function rowAtPointer(event: PointerEvent): number | undefined {
  const row = document.elementFromPoint(event.clientX, event.clientY)?.closest<HTMLElement>("[data-host-row]");
  return row ? Number(row.dataset.hostRow) : undefined;
}

export function HostsEditor({ records, onSaved }: { records: HostRecord[]; onSaved: () => void }) {
  const [draft, setDraft] = useState<HostDraft[]>(
    () => records.map(({ ip, host }, id) => ({ id, ip, host })),
  );
  const nextId = useRef(records.length);
  const activeDrag = useRef<RowDrag | null>(null);
  const [dragPreview, setDragPreview] = useState<RowDrag | null>(null);
  const [saving, setSaving] = useState(false);
  const [issues, setIssues] = useState<ApiIssue[]>([]);

  function updateDraft(edit: (rows: HostDraft[]) => HostDraft[]) {
    setDraft(edit);
    setIssues([]);
  }

  function changeRow(id: number, field: keyof HostInput, value: string) {
    updateDraft((rows) => rows.map((row) => row.id === id ? { ...row, [field]: value } : row));
  }

  function addRow() {
    const id = nextId.current++;
    updateDraft((rows) => [...rows, { id, ip: "", host: "" }]);
  }

  function moveRow(rowId: number, targetId: number) {
    if (rowId === targetId) return;
    updateDraft((rows) => {
      const from = rows.findIndex((row) => row.id === rowId);
      const to = rows.findIndex((row) => row.id === targetId);
      if (from < 0 || to < 0) return rows;
      const reordered = [...rows];
      const [row] = reordered.splice(from, 1);
      reordered.splice(to, 0, row);
      return reordered;
    });
  }

  function startDrag(event: JSX.TargetedPointerEvent<HTMLButtonElement>, rowId: number) {
    if (event.button !== 0 || activeDrag.current) return;
    event.currentTarget.setPointerCapture?.(event.pointerId);
    activeDrag.current = { rowId, pointerId: event.pointerId };
    setDragPreview(activeDrag.current);
  }

  function updateDrag(event: PointerEvent) {
    const drag = activeDrag.current;
    if (!drag || drag.pointerId !== event.pointerId) return;
    const targetId = rowAtPointer(event);
    if (drag.targetId === targetId) return;
    activeDrag.current = { ...drag, targetId };
    setDragPreview(activeDrag.current);
  }

  function endDrag(event: PointerEvent, drop: boolean) {
    const drag = activeDrag.current;
    if (!drag || drag.pointerId !== event.pointerId) return;
    activeDrag.current = null;
    setDragPreview(null);
    const targetId = drop ? rowAtPointer(event) : undefined;
    if (targetId !== undefined) moveRow(drag.rowId, targetId);
  }

  function moveWithKeys(event: KeyboardEvent, index: number) {
    if (event.key !== "ArrowUp" && event.key !== "ArrowDown") return;
    event.preventDefault();
    const target = draft[index + (event.key === "ArrowUp" ? -1 : 1)];
    if (target) moveRow(draft[index].id, target.id);
  }

  async function save(event: JSX.TargetedSubmitEvent<HTMLFormElement>) {
    event.preventDefault();
    setSaving(true);
    setIssues([]);
    const result = await saveHosts(draft);
    setSaving(false);
    if (result.ok) onSaved();
    else setIssues(result.error.issues);
  }

  const draggedIndex = draft.findIndex((row) => row.id === dragPreview?.rowId);

  return (
    <>
      <header class="page-header">
        <h1>hosts を編集</h1>
      </header>
      <IssueList issues={issues} />
      <form onSubmit={save}>
        <fieldset disabled={saving}>
          <p class="visually-hidden" id="reorder-help">ドラッグ、または上下の矢印キーで並べ替えます。</p>
          <div class="card editor-card">
            <div class="editor-grid editor-head" aria-hidden="true">
              <span class="number-column">#</span>
              <span>IP アドレス</span>
              <span>ホスト名</span>
              <span></span>
            </div>
            {draft.map((row, index) => (
              <div
                class="editor-grid editor-row"
                key={row.id}
                data-host-row={row.id}
                data-dragging={index === draggedIndex || undefined}
                data-drop-edge={row.id === dragPreview?.targetId && index !== draggedIndex
                  ? (index < draggedIndex ? "top" : "bottom")
                  : undefined}
              >
                <div class="number-column editor-row-number">
                  <button
                    type="button"
                    class="drag-handle"
                    aria-label={`${index + 1} 行目を並べ替え`}
                    aria-describedby="reorder-help"
                    onPointerDown={(event) => startDrag(event, row.id)}
                    onPointerMove={updateDrag}
                    onPointerUp={(event) => endDrag(event, true)}
                    onPointerCancel={(event) => endDrag(event, false)}
                    onLostPointerCapture={(event) => endDrag(event, false)}
                    onKeyDown={(event) => moveWithKeys(event, index)}
                  />
                  <span>{index + 1}</span>
                </div>
                <label class="editor-field">
                  <span class="mobile-label">IP アドレス</span>
                  <input
                    class="form-control font-monospace"
                    aria-label={`${index + 1} 行目の IP アドレス`}
                    value={row.ip}
                    onInput={(event) => changeRow(row.id, "ip", event.currentTarget.value)}
                    autoCapitalize="off"
                    spellcheck={false}
                  />
                </label>
                <label class="editor-field">
                  <span class="mobile-label">ホスト名</span>
                  <input
                    class="form-control"
                    aria-label={`${index + 1} 行目のホスト名`}
                    value={row.host}
                    onInput={(event) => changeRow(row.id, "host", event.currentTarget.value)}
                    autoCapitalize="off"
                    spellcheck={false}
                  />
                </label>
                <button
                  type="button" class="btn btn-outline-danger"
                  aria-label={`${index + 1} 行目を削除`}
                  onClick={() => updateDraft((rows) => rows.filter(({ id }) => id !== row.id))}
                >削除</button>
              </div>
            ))}
            <div class="editor-add">
              <button type="button" class="btn btn-outline-secondary" onClick={addRow}>レコードを追加</button>
            </div>
          </div>
          <div class="page-actions editor-actions">
            <a class="btn btn-outline-secondary" href="/hosts">キャンセル</a>
            <button type="submit" class="btn btn-primary">{saving ? "保存中…" : "保存"}</button>
          </div>
        </fieldset>
      </form>
    </>
  );
}
