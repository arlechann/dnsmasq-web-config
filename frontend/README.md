# Dnsmasq Web Config Frontend

保存済みの hosts レコードを表示・編集する画面です。`/hosts/edit` で一覧を保存し、`/hosts` の「反映」で保存済みの内容をエージェントへ送ります。`/` は `/hosts` へリダイレクトします。

## 開発・ビルド

`frontend/` で実行します。

```sh
npm ci
npm run dev
npm test
npm run build
```

ソースは `src/`、ビルド結果は `dist/` にあります。`npm run preview` でビルド結果を確認できます。

## バックエンドへの接続

開発サーバーとプレビューは `/api/` 以下をパスごとバックエンドへ転送します。既定の転送先は `http://127.0.0.1:5000` です。別の転送先を使う場合は、Vite の起動時に `BACKEND_ORIGIN` を設定します。

ビルド済みの画面は、バックエンドが `backend/public` から配信します。`backend/public` は `frontend/dist` へのシンボリックリンクです。バックエンドを起動すると、同じアドレスで画面と `/api/` 以下を利用できます。[バックエンドの起動手順](../backend/README.md)
