(defpackage #:dbquery
  (:nicknames #:dbq)
  (:use #:cl)
  (:import-from #:dbi
                #:with-transaction)
  (:export #:get-connection
           #:with-connection
           #:with-transaction
           #:query-one
           #:query-all
           #:query-each))
(in-package #:dbquery)

(defun sqlite3p (driver) (eq driver :sqlite3))

(defun plist-remove-key (plist key)
  (loop for (k v) on plist by #'cddr
        unless (eq k key)
          append (list k v)))

(defun sqlite3-enable-foreign-keys (conn)
  (dbi:do-sql conn "PRAGMA foreign_keys = true;"))

(defun get-connection (driver &rest args &key (cached t) &allow-other-keys)
  (let* ((connector (if cached #'dbi:connect-cached #'dbi:connect))
         (connect-args (plist-remove-key args :cached))
         (conn (apply connector driver connect-args)))
    (when (sqlite3p driver)
      (sqlite3-enable-foreign-keys conn))
    conn))

(defmacro with-connection ((conn driver &rest args) &body body)
  `(let ((,conn (get-connection ,driver ,@args)))
     (unwind-protect
          (progn ,@body)
       (dbi:disconnect ,conn))))

(defun exec-sql (conn sql &optional params)
  (dbi:execute (dbi:prepare conn sql) params))

(defun query-one (conn sql &optional params)
  (dbi:fetch (exec-sql conn sql params)))

(defun query-all (conn sql &optional params)
  (dbi:fetch-all (exec-sql conn sql params)))

(defun query-each (fn conn sql &optional params)
  (let ((dataset (exec-sql conn sql params)))
    (loop for row = (dbi:fetch dataset)
          while row
          do (funcall fn row)
          count 1)))
