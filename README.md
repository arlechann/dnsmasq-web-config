# Dnsmasq-Web-Config

## Usage

リポジトリのルートで SQLite データベースを作成します。

```sh
make -C backend migrate DB_PATH=db/hosts.sqlite3 SQL_PATH=db/migrate/00000000-ddl.sql
```

フロントエンドをビルドします。バックエンドは `backend/public` を経由して `frontend/dist` を配信します。

```sh
npm --prefix frontend ci
npm --prefix frontend run build
```

エージェントを起動した状態で、バックエンドに DB ファイルとエージェントのソケットパスを指定します。

```sh
DATABASE_PATH=./backend/db/hosts.sqlite3 \
AGENT_SOCKET_PATH=/run/dnsmasq-web-config-agent/agent.sock \
sbcl --non-interactive --eval '(require :asdf)' \
  --eval '(asdf:load-asd (truename "backend/vendor/cl-dbquery/dbquery.asd"))' \
  --eval '(asdf:load-asd (truename "backend/dnsmasq-web-config.asd"))' \
  --eval '(asdf:load-system :dnsmasq-web-config)' \
  --eval '(dnsmasq-web-config:main)'
```

画面は `http://127.0.0.1:5000/` から開けます。待ち受け先は `BACKEND_ADDRESS` と `BACKEND_PORT` で変更できます。エージェントの起動手順は [agent/README.md](agent/README.md) を参照してください。

| API | 処理 |
| --- | --- |
| `GET /api/hosts` | SQLite のレコードを表示順で取得する |
| `PUT /api/hosts` | JSON の `data` 配列で SQLite の一覧を置き換える。各要素には `ip` と `host` を指定する |
| `POST /api/hosts/apply` | 保存済みの一覧を hosts 形式に変換し、エージェントに送信する |

単体テストは `make -C backend test` で実行します。

## Installation

Linux 上の SBCL、ASDF、Quicklisp、Make、SQLite とその CLI（`sqlite3`）、libev が必要です。フロントエンドのビルドには Node.js と npm が必要です。

## Author

* arlechann (dragnov3728@gmail.com)

## Copyright

Copyright (c) 2026 arlechann (dragnov3728@gmail.com)

## License

Licensed under the CC0-1.0 License.
