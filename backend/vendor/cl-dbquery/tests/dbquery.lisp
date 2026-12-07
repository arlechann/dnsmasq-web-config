(defpackage #:dbquery/tests/main
  (:use #:cl
        #:dbquery
        #:rove))
(in-package #:dbquery/tests/main)

;; NOTE: To run this test file, execute `(asdf:test-system :dbquery)' in your Lisp.

(defun make-temp-sqlite-path ()
  (format nil "/tmp/dbquery-test-~A.db" (gensym "DBQ-")))

(defmacro with-temp-sqlite-connection ((conn &key (cached nil)) &body body)
  `(let* ((db-path (make-temp-sqlite-path))
          (,conn (dbquery:get-connection :sqlite3
                                         :database-name db-path
                                         :cached ,cached)))
     (unwind-protect
          (progn ,@body)
       (ignore-errors (dbi:disconnect ,conn))
       (when (probe-file db-path)
         (delete-file db-path)))))

(defun row-value (row key)
  (or (getf row key)
      (getf row (intern (string-upcase (symbol-name key)) :keyword))
      (getf row (intern (string-downcase (symbol-name key)) :keyword))))

(deftest get-connection-enables-foreign-keys
  (with-temp-sqlite-connection (conn)
    (let* ((row (dbquery:query-one conn "PRAGMA foreign_keys;"))
           (fk (row-value row :foreign_keys)))
      (ok (or (equal fk 1)
              (equal fk "1"))))))

(deftest with-connection-provides-connection
  (let ((db-path (make-temp-sqlite-path)))
    (unwind-protect
         (let ((value
                 (dbquery:with-connection (conn :sqlite3 :database-name db-path :cached nil)
                   (let* ((row (dbquery:query-one conn "SELECT 1 AS n"))
                          (n (row-value row :n)))
                     n))))
           (ok (or (equal value 1)
                   (equal value "1"))))
      (when (probe-file db-path)
        (delete-file db-path)))))

(deftest query-one-and-query-all-work
  (with-temp-sqlite-connection (conn)
    (dbi:do-sql conn "CREATE TABLE users (id INTEGER PRIMARY KEY, name TEXT NOT NULL);")
    (dbi:do-sql conn "INSERT INTO users (name) VALUES ('Alice'), ('Bob');")
    (let ((one (dbquery:query-one conn
                                  "SELECT id, name FROM users WHERE name = ?"
                                  '("Alice")))
          (none (dbquery:query-one conn
                                   "SELECT id, name FROM users WHERE name = ?"
                                   '("Carol")))
          (all (dbquery:query-all conn "SELECT id, name FROM users ORDER BY id")))
      (ok (equal "Alice" (row-value one :name)))
      (ok (null none))
      (ok (= 2 (length all))))))

(deftest query-each-works
  (with-temp-sqlite-connection (conn)
    (let ((rows '()))
      (dbi:do-sql conn "CREATE TABLE users (id INTEGER PRIMARY KEY, name TEXT NOT NULL);")
      (dbi:do-sql conn "INSERT INTO users (name) VALUES ('Alice'), ('Bob');")
      (let ((count (dbquery:query-each (lambda (row) (push row rows))
                                       conn
                                       "SELECT id, name FROM users ORDER BY id")))
        (ok (= 2 count))
        (ok (= 2 (length rows)))
        (ok (equal "Alice" (row-value (second rows) :name)))
        (ok (equal "Bob" (row-value (first rows) :name)))))))

(deftest with-transaction-commits-and-rolls-back
  (with-temp-sqlite-connection (conn)
    (dbi:do-sql conn "CREATE TABLE logs (id INTEGER PRIMARY KEY, msg TEXT NOT NULL);")
    (let (tx-conn-seen)
      (dbquery:with-transaction conn
        (setf tx-conn-seen conn)
        (dbquery:query-one conn "INSERT INTO logs (msg) VALUES (?)" '("committed")))
      (ok (eq conn tx-conn-seen)))

    (let ((committed (dbquery:query-one conn "SELECT COUNT(*) AS c FROM logs")))
      (ok (or (equal 1 (row-value committed :c))
              (equal "1" (row-value committed :c)))))

    (handler-case
        (dbquery:with-transaction conn
          (dbquery:query-one conn "INSERT INTO logs (msg) VALUES (?)" '("rolled-back"))
          (error "force rollback"))
      (error () nil))

    (let ((rolled-back (dbquery:query-one conn "SELECT COUNT(*) AS c FROM logs")))
      (ok (or (equal 1 (row-value rolled-back :c))
              (equal "1" (row-value rolled-back :c)))))))
