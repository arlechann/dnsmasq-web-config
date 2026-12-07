(defsystem "dbquery"
  :version "1.0.0"
  :author "arlechann"
  :mailto "dragnov3728@gmail.com"
  :license "CC0-1.0"
  :depends-on (:cl-dbi)
  :components ((:module "src"
                :components
                ((:file "dbquery"))))
  :description "A thin wrapper around cl-dbi."
  :in-order-to ((test-op (test-op "dbquery/tests"))))

(defsystem "dbquery/tests"
  :author "arlechann"
  :license "CC0-1.0"
  :depends-on (:dbquery
               :dbd-sqlite3
               :rove)
  :components ((:module "tests"
                :components
                ((:file "dbquery"))))
  :description "Test system for dbquery"
  :perform (test-op (op c)
                    (declare (ignore op c))
                    (symbol-call :rove/core/suite
                                 :run-suite-tests
                                 :dbquery/tests/main)))
