# Dnsmasq-Web-Config-Agent

## Usage

`HOSTS_PATH` に出力先ファイルを、`SOCKET_PATH` に受信用 Unix ドメインソケットを指定します。どちらも親ディレクトリを先に用意します。ソケットは所有者とグループが接続できる `0660` で作成されるので、コンテナ側の実行ユーザーに対応するホスト上の UID または GID に接続権限を付与します。

```sh
HOSTS_PATH=/path/to/addn-hosts/managed.hosts \
SOCKET_PATH=/run/dnsmasq-web-config-agent/agent.sock \
RELOAD_COMMAND='/path/to/reload-dnsmasq' \
./dnsmasq-web-config-agent
```

`PUT /hosts` は `{"data":{"content":"..."}}` 形式の JSON を受け付けます。初版のフィールドは `data` と `data.content` です。`data.content` を UTF-8 でそのまま書き込み、ファイル全体を置き換えます。空文字列を送ると空ファイルになります。不正なリクエストは `400`、書き込みに失敗した場合は `500` を返します。

`RELOAD_COMMAND` は任意です。指定すると、ファイルを置き換えた後にエージェントの実行ユーザーで `/bin/sh -c` を起動し、コマンドの終了を待ちます。保存と指定されたコマンドが成功した場合は `204` を返します。コマンドが失敗した場合は、保存したファイルを保持して `500` を返します。

`Content-Type: application/json` を指定してください。Lack が解析した先頭のオブジェクトを検証し、そのオブジェクトより後ろの文字列は無視します。

```sh
curl --unix-socket /run/dnsmasq-web-config-agent/agent.sock \
  --request PUT --header 'Content-Type: application/json' \
  --data-binary '{"data":{"content":"192.0.2.10 app.example.test\n"}}' \
  http://localhost/hosts
```

## Installation

Linux 上の SBCL、ASDF、Quicklisp、Make と、Woo が利用する libev が必要です。リポジトリのルートで次のコマンドを実行すると、`agent/` に実行ファイルが生成されます。

```sh
make -C agent build
```

単体テストは次のコマンドで実行できます。

```sh
make -C agent test
```
