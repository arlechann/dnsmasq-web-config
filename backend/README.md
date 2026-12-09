# Dnsmasq-Web-Config Backend

IP アドレスとホスト名の一覧を SQLite に保存する HTTP API です。SQLite が設定の正本です。「反映」を実行すると、保存済みの一覧から一つの hosts ファイルの内容を生成し、Unix ドメインソケット経由でエージェントに送ります。

## 起動

Linux 上の SBCL、ASDF、Quicklisp、Make、SQLite ライブラリと `sqlite3` CLI、libev を使用します。フロントエンドのビルドには Node.js と npm が必要です。以下のコマンドは `backend/` で実行します。

1. 新しい DB に初期 DDL を適用します。

   ```sh
   make migrate DB_PATH=db/hosts.sqlite3 SQL_PATH=db/migrate/00000000-ddl.sql
   ```

2. フロントエンドとバックエンドをビルドします。`public` は `../frontend/dist` へのシンボリックリンクです。`make build` は実行ファイル `dnsmasq-web-config` を生成します。

   ```sh
   npm --prefix ../frontend ci
   npm --prefix ../frontend run build
   make build
   ```

3. [エージェント](../agent/README.md) を起動し、そのソケットパスを指定してバックエンドを起動します。

   ```sh
   DATABASE_PATH=./db/hosts.sqlite3 \
   AGENT_SOCKET_PATH=/run/dnsmasq-web-config-agent/agent.sock \
   ./dnsmasq-web-config
   ```

起動後に `http://127.0.0.1:5000/` を開くと `/hosts` にリダイレクトされます。画面と `/api/` 以下は同じ待ち受け先で提供します。

実行ファイルを別の場所に配置する場合は、その隣に `public/` を配置してください。SQLite DB は `DATABASE_PATH` で参照し、libev や SQLite などの共有ライブラリは実行環境のものを使います。

| 環境変数 | 用途 | 初期値 |
| --- | --- | --- |
| `DATABASE_PATH` | SQLite DB のパス | 指定必須 |
| `AGENT_SOCKET_PATH` | バックエンドから見たエージェントの Unix ソケットパス | 指定必須 |
| `BACKEND_ADDRESS` | バックエンドの待ち受けアドレス | `127.0.0.1` |
| `BACKEND_PORT` | バックエンドの待ち受けポート | `5000` |
| `BACKEND_PUBLIC_ORIGIN` | ブラウザーから見えるオリジン。複数の場合はカンマ区切り | ループバックの HTTP |

各オリジンにはスキーム、ホスト名、必要ならポートを指定します。`BACKEND_PUBLIC_ORIGIN` を設定した場合は、ループバックでも利用するオリジンを列挙してください。HTTPS のオリジンには `Secure` 付きの CSRF 用 Cookie が発行されます。リバースプロキシを使う場合は、ブラウザーから届いた `Host` ヘッダーをバックエンドに渡してください。systemd から起動する場合は `backend.conf` に、Compose を直接起動する場合は環境変数に指定できます。

## HTTP API

### `GET /api/csrf-token`

保存と反映の前にこの API から `{"token":"…"}` を取得します。バックエンドは署名付きのトークンを `HttpOnly`、`SameSite=Strict` の Cookie にも設定します。有効な Cookie があればトークンを再利用します。保存と反映では同じ Cookie を送り、取得したトークンを `X-CSRF-Token` に設定します。`Origin` はブラウザーのオリジンと一致する必要があります。

同じホストとポートに HTTP と HTTPS の両方を設定している場合、トークン取得時に `Origin` または `X-CSRF-Origin` でオリジンを指定します。フロントエンドは取得時に `X-CSRF-Origin` を送ります。

CSRF トークンは利用者のログインに紐づいていません。API に直接接続できるクライアントもトークンを取得できます。

### `GET /api/hosts`

SQLite に保存された一覧を表示順で返します。成功時は `200 OK` です。

```json
{
  "data": [
    {"ip": "192.0.2.10", "host": "app.example.test", "address_family": "IPv4"},
    {"ip": "2001:db8::10", "host": "app.example.test", "address_family": "IPv6"}
  ]
}
```

### `PUT /api/hosts`（保存）

`Content-Type: application/json` を指定し、保存する一覧全体を送ります。

```json
{
  "data": [
    {"ip": "192.0.2.10", "host": "app.example.test"},
    {"ip": "2001:db8::10", "host": "app.example.test"}
  ]
}
```

配列の順を `display_order` として保存します。バックエンドが IP アドレスを検証して `IPv4` または `IPv6` を判定します。ホスト名の大文字・小文字は一意性の判定で区別せず、同じホスト名に各アドレス種別を1件ずつ登録できます。

`{"data":[]}` は全件削除です。`data` の欠落や `null` は入力エラーです。成功時は `200 OK` と、`GET /api/hosts` と同じ形式の一覧を返します。

### `POST /api/hosts/apply`（反映）

リクエスト本文は省略します。SQLite に保存済みの一覧を読み込み、1レコードにつき `IP ホスト名` の1行を生成して、エージェントの `PUT /hosts` に送ります。エージェントでのファイル書き込みに成功したら `204 No Content` を返します。

### エラー応答

入力や JSON の解析エラーには `400 Bad Request`、CSRF 検証に失敗した場合は `403 Forbidden`、DB 操作やエージェントへの反映に失敗した場合は `500 Internal Server Error` を返します。応答は `errors` 配列を持ち、入力箇所を特定できる場合は `path` を含みます。

```json
{
  "errors": [
    {
      "code": "invalid_ip",
      "message": "有効な IPv4 または IPv6 アドレスを入力してください。",
      "path": "/data/0/ip"
    }
  ]
}
```

## テスト

```sh
make test
```
