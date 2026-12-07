import type { ApiIssue } from "./hosts-api";

export function IssueList({ issues }: { issues: ApiIssue[] }) {
  if (!issues.length) return null;

  return (
    <ul class="alert alert-danger list-unstyled" role="alert">
      {issues.map(({ message, path }, index) => {
        const row = path?.match(/^\/data\/(\d+)(?:\/|$)/)?.[1];
        return <li key={index}>{row === undefined ? message : `${Number(row) + 1} 行目：${message}`}</li>;
      })}
    </ul>
  );
}
