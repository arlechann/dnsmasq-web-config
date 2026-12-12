# Dnsmasq-Web-Config

## GitHub Actions と Compose

GitHub Actions は `master` への push を受けて、フロントエンド・バックエンド・エージェントのテストを実行します。全て成功すると、`linux/amd64` 向けのイメージをビルドして `ghcr.io/<owner>/<repository>` に公開します。イメージには `latest` とコミット SHA のタグが付きます。Actions 画面で `master` を選んで手動実行することもできます。

[ホスト側エージェント](agent/README.md) を起動し、ソケットのグループ ID を指定します。Compose は既定で `ghcr.io/arlechann/dnsmasq-web-config:latest` を使います。取得するイメージは `BACKEND_IMAGE` で変更できます。

```sh
export AGENT_SOCKET_DIR=/run/dnsmasq-web-config-agent
export AGENT_SOCKET_GID="$(stat -c '%g' "$AGENT_SOCKET_DIR/agent.sock")"
docker compose pull
docker compose up -d
```

非公開のイメージを使う場合は、先に取得権限のあるアカウントで `docker login ghcr.io` を実行します。画面は `http://127.0.0.1:5000/` から開けます。ホスト側のポートは `BACKEND_HOST_PORT` で変更できます。SQLite のデータは Compose の名前付きボリューム `backend-data` に保存されます。

Compose はすべての IPv4 インターフェースでポートを公開します。LAN 内の別端末から保存・反映を行う場合は、ブラウザーで使うオリジンを `BACKEND_PUBLIC_ORIGIN` に指定します。複数指定する場合は、`http://192.168.1.10:5000,http://127.0.0.1:5000` のようにカンマで区切ります。systemd で起動する場合は `backend.conf` に指定します。

エージェントと rootless Podman を同じホストユーザーで実行する場合は、同じソケットディレクトリを使い、次のように起動できます。

```sh
export AGENT_SOCKET_GID=10001
podman-compose pull
podman-compose --podman-run-args='--userns=keep-id:uid=10001,gid=10001' up -d
```

### GitHub Releases の実行ファイル

`v1.0.0` のような `v` で始まるタグを push すると、テスト成功後に Linux amd64 向けのアーカイブが GitHub Release に添付されます。 [Releases](https://github.com/arlechann/dnsmasq-web-config/releases)

- `dnsmasq-web-config-agent-linux-amd64.tar.gz` に agent の実行ファイルが入ります。
- `dnsmasq-web-config-linux-amd64.tar.gz` にバックエンドの実行ファイル、配信用の `public/`、SQLite の初期スキーマが入ります。

実行ファイルは Debian trixie でビルドされます。Debian trixie で実行する場合、`libev4t64`、`libssl3t64`、`libzstd1` を用意し、バックエンドには `libsqlite3-0` も用意します。新しく DB を作る場合は、展開した `dnsmasq-web-config/` で次を実行します。

```sh
sqlite3 hosts.sqlite3 < db/migrate/00000000-ddl.sql
```

## systemd サービス

エージェントは root のシステムサービス、バックエンドは rootless Podman のユーザーサービスとして動かします。リポジトリで `make -C agent build` を実行し、ビルド済みの実行ファイルを含むリポジトリ全体を `/opt/dnsmasq-web-config` に置きます。配置先は root で管理します。

root 管理の `/opt/dnsmasq-web-config/agent.conf` に hosts のパスと接続を許可するグループを指定します。`AGENT_SOCKET_GROUP` には、Podman を起動するユーザーで `id -gn` を実行して得られるグループ名を設定します。`RELOAD_COMMAND` は任意です。

```ini
HOSTS_PATH=/path/to/addn-hosts/managed.hosts
AGENT_SOCKET_GROUP=podman-user-group
# RELOAD_COMMAND="/path/to/reload-dnsmasq"
```

イメージやホスト側ポートを変更する場合は、`/opt/dnsmasq-web-config/backend.conf` に `BACKEND_IMAGE` や `BACKEND_HOST_PORT` を設定します。

Podman を起動するユーザーで次のコマンドを実行します。`install` で配置するのはサービスユニットの2ファイルです。エージェントを先に起動します。バックエンドは起動時にエージェントのソケットが利用可能になるまで待ちます。

```sh
sudo install -Dm644 /opt/dnsmasq-web-config/systemd/dnsmasq-web-config-agent.service \
  /etc/systemd/system/dnsmasq-web-config-agent.service
install -Dm644 /opt/dnsmasq-web-config/systemd/dnsmasq-web-config-backend.service \
  "${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user/dnsmasq-web-config-backend.service"

sudo systemctl daemon-reload
sudo systemctl enable --now dnsmasq-web-config-agent.service
systemctl --user daemon-reload
systemctl --user enable --now dnsmasq-web-config-backend.service
```

ログイン前から起動する運用では、対象ユーザーに `loginctl enable-linger` を設定します。

## Docker

リポジトリのルートで、フロントエンドとバックエンドを含むイメージをビルドします。

```sh
docker build -t dnsmasq-web-config .
```

ホスト側で [エージェント](agent/README.md) を起動してから、ソケットのあるディレクトリをコンテナに共有します。

```sh
agent_dir=/run/dnsmasq-web-config-agent
docker run --rm \
  --publish 127.0.0.1:5000:5000 \
  --mount type=volume,source=dnsmasq-web-config-data,target=/var/lib/dnsmasq-web-config \
  --mount "type=bind,source=$agent_dir,target=/run/dnsmasq-web-config-agent,readonly" \
  --group-add "$(stat -c '%g' "$agent_dir/agent.sock")" \
  dnsmasq-web-config
```

画面は `http://127.0.0.1:5000/` から開けます。新しい名前付きボリュームには初期スキーマを適用済みの SQLite DB がコピーされ、同じボリュームを再利用すると保存済みのレコードを引き継ぎます。コンテナの実行ユーザーに、ソケットへの接続と親ディレクトリの通過を許可してください。

エージェントと Podman を同じホストユーザーで実行する場合、上記のコマンドを `podman` に置き換え、`--group-add` の行を `--userns=keep-id:uid=10001,gid=10001` に変更できます。

## Usage

リポジトリのルートで SQLite データベースを作成します。

```sh
make -C backend migrate DB_PATH=db/hosts.sqlite3 SQL_PATH=db/migrate/00000000-ddl.sql
```

フロントエンドとバックエンドをビルドします。バックエンドは `backend/public` を経由して `frontend/dist` を配信します。

```sh
npm --prefix frontend ci
npm --prefix frontend run build
make -C backend build
```

エージェントを起動した状態で、バックエンドに DB ファイルとエージェントのソケットパスを指定します。

```sh
DATABASE_PATH=./backend/db/hosts.sqlite3 \
AGENT_SOCKET_PATH=/run/dnsmasq-web-config-agent/agent.sock \
./backend/dnsmasq-web-config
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
