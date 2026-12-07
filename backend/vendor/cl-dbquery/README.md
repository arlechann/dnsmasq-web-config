# dbquery

`dbquery` は `cl-dbi` を薄くラップしたライブラリです。

## 使い方

```lisp
(ql:quickload :dbquery)

(dbquery:with-connection (conn :sqlite3 :database-name "sqlite3.db" :cached nil)
  (dbquery:with-transaction conn
    (dbquery:query-one conn "INSERT INTO users (name) VALUES (?)" '("Alice")))
  (dbquery:query-one conn "SELECT 1 AS n")
  (dbquery:query-all conn "SELECT id, name FROM users WHERE age > ?" '(20))
  (dbquery:query-each (lambda (row) (format t "~A~%" row))
                      conn
                      "SELECT id, name FROM users"))
```

`get-connection` は、ドライバが `:sqlite3` のときに `PRAGMA foreign_keys = true` を有効化します。
`get-connection` は `:cached` キーワードで `dbi:connect-cached`（`t`）と `dbi:connect`（`nil`）を切り替えられます。
`with-connection` は `get-connection` で接続を取得し、ブロック終了時に自動で切断します。
`with-transaction` は `dbi:with-transaction` の再公開です。
`query-each` は処理した行数を返します。
`exec-sql` は内部関数で、公開 API ではありません。

## テスト

SQLite のテスト実行には `dbd-sqlite3` が必要です。

```lisp
(asdf:test-system :dbquery)
```

## 作者

* arlechann (dragnov3728@gmail.com)

## ライセンス

CC0-1.0 ライセンスで提供しています。
