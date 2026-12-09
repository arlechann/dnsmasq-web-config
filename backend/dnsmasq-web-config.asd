(defsystem "dnsmasq-web-config"
  :version "0.1.0"
  :author "arlechann"
  :license "CC0-1.0"
  :depends-on (:clack :clack-handler-woo :lack :ningle :jonathan :dexador :babel :ironclad
               :cl-dbi :dbd-sqlite3 :dbquery :cl-ppcre :sb-bsd-sockets :trivial-mimes)
  :build-operation "program-op"
  :build-pathname "dnsmasq-web-config"
  :entry-point "dnsmasq-web-config:executable-main"
  :serial t
  :components ((:module "src"
                :components ((:file "package")
                             (:file "hosts")
                             (:file "storage")
                             (:file "csrf")
                             (:file "app")
                             (:file "main"))))
  :in-order-to ((test-op (test-op "dnsmasq-web-config/tests"))))

(defsystem "dnsmasq-web-config/tests"
  :depends-on ("dnsmasq-web-config"
               :flexi-streams
               :jonathan
               :rove)
  :serial t
  :components ((:module "tests" :components ((:file "hosts-api"))))
  :perform (test-op (op c)
             (declare (ignore op c))
             (unless (symbol-call :rove :run-suite (find-package '#:dnsmasq-web-config/tests))
               (error "dnsmasq-web-config tests failed"))))
