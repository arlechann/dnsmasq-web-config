import { useEffect, useState } from "preact/hooks";
import { applyHosts, loadHosts } from "./hosts-api";
import type { ApiIssue, HostRecord } from "./hosts-api";
import { HostsEditor } from "./hosts-editor";
import { IssueList } from "./issue-list";

type Navigate = (path: string, replace?: boolean) => void;

function navigateInBrowser(path: string, replace = false) {
  if (replace) window.location.replace(path);
  else window.location.assign(path);
}

type PageData =
  | { status: "loading" }
  | { status: "ready"; records: HostRecord[] }
  | { status: "failed"; issues: ApiIssue[] };

function HostsPage({ editing, navigate }: { editing: boolean; navigate: Navigate }) {
  const [page, setPage] = useState<PageData>({ status: "loading" });

  useEffect(() => {
    const controller = new AbortController();
    loadHosts(controller.signal).then((result) => {
      if (controller.signal.aborted) return;
      setPage(result.ok
        ? { status: "ready", records: result.value }
        : { status: "failed", issues: result.error.issues });
    });
    return () => controller.abort();
  }, []);

  if (page.status !== "ready") {
    return (
      <>
        <h1>{editing ? "hosts を編集" : "hosts 一覧"}</h1>
        {page.status === "loading" ? (
          <p class="text-body-secondary" role="status">読み込み中…</p>
        ) : (
          <IssueList issues={page.issues} />
        )}
      </>
    );
  }

  return editing
    ? <HostsEditor records={page.records} onSaved={() => navigate("/hosts")} />
    : <HostsList records={page.records} />;
}

function HostsList({ records }: { records: HostRecord[] }) {
  const [applying, setApplying] = useState(false);
  const [applied, setApplied] = useState(false);
  const [issues, setIssues] = useState<ApiIssue[]>([]);

  async function apply() {
    setApplying(true);
    setApplied(false);
    setIssues([]);
    const result = await applyHosts();
    if (result.ok) setApplied(true);
    else setIssues(result.error.issues);
    setApplying(false);
  }

  return (
    <>
      <header class="page-header">
        <h1>hosts 一覧</h1>
        <div class="page-actions">
          <a class="btn btn-outline-secondary" href="/hosts/edit">編集</a>
          <button type="button" class="btn btn-primary" disabled={applying} onClick={apply}>
            {applying ? "反映中…" : "反映"}
          </button>
        </div>
      </header>
      <IssueList issues={issues} />
      {applied && <p class="alert alert-success" role="status">hosts ファイルに反映しました。</p>}
      <div class="card table-responsive">
        <table class="table align-middle hosts-table">
          <thead>
            <tr>
              <th scope="col" class="number-column">#</th>
              <th scope="col">IP アドレス</th>
              <th scope="col">ホスト名</th>
              <th scope="col">種別</th>
            </tr>
          </thead>
          <tbody>
            {records.map(({ ip, host, address_family }, index) => (
              <tr key={`${host}/${address_family}`}>
                <td class="number-column">{index + 1}</td>
                <td class="font-monospace">{ip}</td>
                <td class="text-break">{host}</td>
                <td><span class="badge family-badge">{address_family}</span></td>
              </tr>
            ))}
            {!records.length && (
              <tr><td colSpan={4} class="empty-row">保存済みのレコードはありません。</td></tr>
            )}
          </tbody>
        </table>
      </div>
    </>
  );
}

export function App({
  pathname = window.location.pathname,
  navigate = navigateInBrowser,
}: {
  pathname?: string;
  navigate?: Navigate;
}) {
  useEffect(() => {
    if (pathname === "/") navigate("/hosts", true);
  }, [pathname, navigate]);

  if (pathname === "/") return null;
  const knownPage = pathname === "/hosts" || pathname === "/hosts/edit";

  return (
    <>
      <nav class="site-header" aria-label="メインナビゲーション">
        <div class="container site-header-inner">
          <a href="/hosts" class="site-name">dnsmasq Web Config</a>
        </div>
      </nav>
      <main class="container page-container">
        {knownPage ? (
          <HostsPage key={pathname} editing={pathname === "/hosts/edit"} navigate={navigate} />
        ) : (
          <>
            <h1>ページが見つかりません</h1>
            <a href="/hosts">hosts 一覧へ</a>
          </>
        )}
      </main>
    </>
  );
}
