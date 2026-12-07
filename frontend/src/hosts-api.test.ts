import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { applyHosts, loadHosts, saveHosts } from "./hosts-api";

describe("hosts API の戻り値", () => {
  const fetchMock = vi.fn<typeof fetch>();

  beforeEach(() => {
    fetchMock.mockReset();
    vi.stubGlobal("fetch", fetchMock);
  });

  afterEach(() => vi.unstubAllGlobals());

  it("取得したレコードを成功結果として返す", async () => {
    const data = [{ ip: "192.0.2.10", host: "app.example.test", address_family: "IPv4" }];
    fetchMock.mockResolvedValue(Response.json({ data }));

    await expect(loadHosts(new AbortController().signal)).resolves.toEqual({ ok: true, value: data });
  });

  it("通信失敗をエラーオブジェクトとして返す", async () => {
    fetchMock.mockRejectedValue(new TypeError("Failed to fetch"));

    await expect(applyHosts()).resolves.toEqual({
      ok: false,
      error: { issues: [{ message: "バックエンドに接続できませんでした。" }] },
    });
  });

  it("保存時の入力エラーと項目パスを戻り値に含める", async () => {
    const issues = [{ code: "invalid_ip", message: "無効な IP アドレスです。", path: "/data/0/ip" }];
    fetchMock.mockResolvedValue(Response.json({ errors: issues }, { status: 400 }));

    await expect(saveHosts([{ ip: "999.0.0.1", host: "app.example.test" }])).resolves.toEqual({
      ok: false,
      error: { issues },
    });
  });

  it("読み取れない一覧をエラーオブジェクトとして返す", async () => {
    fetchMock.mockResolvedValue(new Response("<html></html>"));

    await expect(loadHosts(new AbortController().signal)).resolves.toEqual({
      ok: false,
      error: { issues: [{ message: "保存済み一覧を読み取れませんでした。" }] },
    });
  });
});
