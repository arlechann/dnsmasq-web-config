import { render } from "preact";
import { act } from "preact/test-utils";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { App } from "./app";

const records = [
  { ip: "2001:db8::10", host: "app.example.test", address_family: "IPv6" },
  { ip: "192.0.2.10", host: "app.example.test", address_family: "IPv4" },
];

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}

describe("hosts の画面", () => {
  const fetchMock = vi.fn<typeof fetch>();
  const navigate = vi.fn();
  let container: HTMLElement;

  beforeEach(() => {
    fetchMock.mockReset();
    navigate.mockReset();
    vi.stubGlobal("fetch", fetchMock);
    container = document.createElement("div");
    document.body.append(container);
  });

  afterEach(async () => {
    await act(async () => render(null, container));
    container.remove();
    vi.unstubAllGlobals();
  });

  async function open(pathname: string) {
    await act(async () => render(<App pathname={pathname} navigate={navigate} />, container));
    if (pathname !== "/") {
      await vi.waitFor(() => {
        expect(container.querySelector('[role="status"]')?.textContent).not.toBe("読み込み中…");
      });
    }
  }

  async function click(name: string) {
    const button = Array.from(container.querySelectorAll("button")).find(
      (element) => (element.getAttribute("aria-label") ?? element.textContent?.trim()) === name,
    );
    expect(button, name).toBeDefined();
    await act(async () => button!.click());
  }

  async function input(label: string, value: string) {
    const field = Array.from(container.querySelectorAll("input")).find(
      (element) => element.getAttribute("aria-label") === label,
    );
    expect(field, label).toBeDefined();
    await act(async () => {
      field!.value = value;
      field!.dispatchEvent(new InputEvent("input", { bubbles: true }));
    });
  }

  async function dragRow(from: number, to: number, pointerType: "mouse" | "touch" = "mouse") {
    const handle = container.querySelector(`button[aria-label="${from} 行目を並べ替え"]`);
    const target = container.querySelector(`input[aria-label="${to} 行目の IP アドレス"]`);
    expect(handle).not.toBeNull();
    expect(target).not.toBeNull();

    const originalHitTest = Object.getOwnPropertyDescriptor(document, "elementFromPoint");
    Object.defineProperty(document, "elementFromPoint", {
      configurable: true,
      value: () => target,
    });
    try {
      await act(async () => {
        for (const event of ["pointerdown", "pointermove", "pointerup"]) {
          handle!.dispatchEvent(new PointerEvent(event, { bubbles: true, pointerId: 1, pointerType }));
        }
      });
    } finally {
      if (originalHitTest) Object.defineProperty(document, "elementFromPoint", originalHitTest);
      else Reflect.deleteProperty(document, "elementFromPoint");
    }
  }

  async function expectMessage(role: "alert" | "status", message: string) {
    await vi.waitFor(() => {
      expect(container.querySelector(`[role="${role}"]`)?.textContent ?? "").toContain(message);
    });
  }

  it("ルートを一覧へリダイレクトする", async () => {
    await open("/");
    expect(navigate).toHaveBeenCalledWith("/hosts", true);
    expect(fetchMock).not.toHaveBeenCalled();
  });

  it("保存済みレコードを配列順で表示して反映する", async () => {
    fetchMock.mockResolvedValueOnce(json({ data: records }));
    fetchMock.mockResolvedValueOnce(json({ token: "test-token" }));
    fetchMock.mockResolvedValueOnce(new Response(null, { status: 204 }));
    await open("/hosts");

    expect(container.querySelector("thead th")?.textContent).toBe("#");
    const rows = Array.from(container.querySelectorAll<HTMLTableRowElement>("tbody tr"));
    expect(rows.map((row) => [row.cells[0].textContent, row.cells[1].textContent])).toEqual([
      ["1", "2001:db8::10"],
      ["2", "192.0.2.10"],
    ]);
    expect(container.querySelector('a[href="/hosts/edit"]')?.textContent).toContain("編集");
    await click("反映");

    await expectMessage("status", "反映しました");
    expect(fetchMock).toHaveBeenLastCalledWith("/api/hosts/apply", expect.objectContaining({ method: "POST" }));
  });

  it("追加・変更・削除・並べ替えを行い、一覧全体を保存する", async () => {
    fetchMock.mockResolvedValueOnce(json({ data: records }));
    fetchMock.mockResolvedValueOnce(json({ token: "test-token" }));
    fetchMock.mockResolvedValueOnce(json({ data: records }));
    await open("/hosts/edit");
    expect(container.querySelector(".editor-head > :first-child")?.textContent).toBe("#");
    await click("レコードを追加");
    expect(Array.from(container.querySelectorAll(".editor-row > :first-child"), (cell) => cell.textContent))
      .toEqual(["1", "2", "3"]);
    await input("3 行目の IP アドレス", "192.0.2.20");
    await input("3 行目のホスト名", "new.example.test");
    await dragRow(3, 2);
    await click("1 行目を削除");
    expect(Array.from(container.querySelectorAll(".editor-row > :first-child"), (cell) => cell.textContent))
      .toEqual(["1", "2"]);
    await input("2 行目のホスト名", "changed.example.test");
    await click("保存");
    await vi.waitFor(() => expect(navigate).toHaveBeenCalledWith("/hosts"));

    const [url, init] = fetchMock.mock.calls[2];
    expect(url).toBe("/api/hosts");
    expect(init?.method).toBe("PUT");
    expect(JSON.parse(String(init?.body))).toEqual({
      data: [
        { ip: "192.0.2.20", host: "new.example.test" },
        { ip: "192.0.2.10", host: "changed.example.test" },
      ],
    });
    expect(fetchMock).toHaveBeenCalledTimes(3);
  });

  it("タッチでドラッグし、つまみの上下キーでも並べ替えられる", async () => {
    fetchMock.mockResolvedValueOnce(json({ data: records }));
    await open("/hosts/edit");

    const firstIp = () => container.querySelector('input[aria-label="1 行目の IP アドレス"]');
    await dragRow(1, 2, "touch");
    expect(firstIp()).toHaveProperty("value", "192.0.2.10");

    const handle = container.querySelector('button[aria-label="1 行目を並べ替え"]');
    await act(async () => {
      handle!.dispatchEvent(new KeyboardEvent("keydown", { bubbles: true, key: "ArrowDown" }));
    });
    expect(firstIp()).toHaveProperty("value", "2001:db8::10");
  });

  it("保存に失敗した場合は入力を保持して API のエラーを表示する", async () => {
    fetchMock.mockResolvedValueOnce(json({ data: records }));
    fetchMock.mockResolvedValueOnce(json({ token: "test-token" }));
    fetchMock.mockResolvedValueOnce(json({
      errors: [{ code: "invalid_ip", message: "有効な IP アドレスを入力してください。", path: "/data/0/ip" }],
    }, 400));
    await open("/hosts/edit");
    await input("1 行目の IP アドレス", "999.0.0.1");
    await click("保存");

    expect(container.querySelector('input[aria-label="1 行目の IP アドレス"]')).toHaveProperty("value", "999.0.0.1");
    await expectMessage("alert", "有効な IP アドレスを入力してください。");
    expect(navigate).not.toHaveBeenCalled();

    await input("1 行目の IP アドレス", "192.0.2.10");
    expect(container.querySelector('[role="alert"]')).toBeNull();
  });

  it("反映失敗時にエラーメッセージを表示し、再試行できる", async () => {
    fetchMock.mockResolvedValueOnce(json({ data: [] }));
    fetchMock.mockResolvedValueOnce(json({ token: "test-token" }));
    fetchMock.mockResolvedValueOnce(json({
      errors: [{ code: "publish_failed", message: "hosts ファイルに反映できませんでした。" }],
    }, 500));
    fetchMock.mockResolvedValueOnce(json({ token: "test-token" }));
    fetchMock.mockResolvedValueOnce(new Response(null, { status: 204 }));
    await open("/hosts");
    await click("反映");
    await expectMessage("alert", "hosts ファイルに反映できませんでした。");
    await click("反映");
    await expectMessage("status", "反映しました");
    expect(container.querySelector('[role="alert"]')).toBeNull();
  });
});
