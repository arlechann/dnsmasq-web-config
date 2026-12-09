export interface HostInput {
  ip: string;
  host: string;
}

export interface HostRecord extends HostInput {
  address_family: "IPv4" | "IPv6";
}

export interface ApiIssue {
  message: string;
  path?: string;
}

interface ApiError {
  issues: ApiIssue[];
}

type ApiFailure = { ok: false; error: ApiError };
type ApiResult<T> = { ok: true; value: T } | ApiFailure;

function failure(issues: ApiIssue[]): ApiFailure {
  return { ok: false, error: { issues } };
}

function isObject(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null;
}

function isIssue(value: unknown): value is ApiIssue {
  return isObject(value) && typeof value.message === "string"
    && (value.path === undefined || typeof value.path === "string");
}

function isHostRecord(value: unknown): value is HostRecord {
  return isObject(value) && typeof value.ip === "string" && typeof value.host === "string"
    && (value.address_family === "IPv4" || value.address_family === "IPv6");
}

async function readJson(response: Response): Promise<unknown> {
  try {
    return await response.json();
  } catch {
    return null;
  }
}

async function request(path: string, init: RequestInit): Promise<ApiResult<Response>> {
  let response: Response;
  try {
    response = await fetch(path, init);
  } catch {
    return failure([{ message: "バックエンドに接続できませんでした。" }]);
  }
  if (response.ok) return { ok: true, value: response };

  const payload = await readJson(response);
  const issues = isObject(payload) && Array.isArray(payload.errors) ? payload.errors.filter(isIssue) : [];
  return failure(
    issues.length ? issues : [{ message: `リクエストに失敗しました（HTTP ${response.status}）。` }],
  );
}

const hostsPath = "/api/hosts";

export async function loadHosts(signal: AbortSignal): Promise<ApiResult<HostRecord[]>> {
  const result = await request(hostsPath, { method: "GET", signal });
  if (!result.ok) return result;

  const payload = await readJson(result.value);
  if (isObject(payload) && Array.isArray(payload.data) && payload.data.every(isHostRecord)) {
    return { ok: true, value: payload.data };
  }
  return failure([{ message: "保存済み一覧を読み取れませんでした。" }]);
}

async function csrfToken(): Promise<ApiResult<string>> {
  const result = await request("/api/csrf-token", {
    method: "GET",
    cache: "no-store",
    headers: { "X-CSRF-Origin": window.location.origin },
  });
  if (!result.ok) return result;

  const payload = await readJson(result.value);
  if (isObject(payload) && typeof payload.token === "string" && payload.token.length > 0) {
    return { ok: true, value: payload.token };
  }
  return failure([{ message: "操作に必要なトークンを取得できませんでした。" }]);
}

async function updateHosts(path: string, init: RequestInit): Promise<ApiResult<void>> {
  const token = await csrfToken();
  if (!token.ok) return token;

  const headers = new Headers(init.headers);
  headers.set("X-CSRF-Token", token.value);
  const result = await request(path, { ...init, headers });
  return result.ok ? { ok: true, value: undefined } : result;
}

export function saveHosts(records: HostInput[]): Promise<ApiResult<void>> {
  const data = records.map(({ ip, host }) => ({ ip, host }));
  return updateHosts(hostsPath, {
    method: "PUT",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ data }),
  });
}

export function applyHosts(): Promise<ApiResult<void>> {
  return updateHosts(`${hostsPath}/apply`, { method: "POST" });
}
