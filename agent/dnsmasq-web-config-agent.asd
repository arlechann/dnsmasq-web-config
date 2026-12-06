(defsystem "dnsmasq-web-config-agent"
  :version "0.0.1"
  :author ""
  :license ""
  :depends-on ("babel" "clack" "clack-handler-woo"
               "lack" "ningle" "sb-bsd-sockets" "sb-posix")
  :build-operation "program-op"
  :build-pathname "dnsmasq-web-config-agent"
  :entry-point "dnsmasq-web-config-agent:main"
  :components ((:module "src"
                :components
                ((:file "main"))))
  :description ""
  :in-order-to ((test-op (test-op "dnsmasq-web-config-agent/tests"))))

(defsystem "dnsmasq-web-config-agent/tests"
  :author ""
  :license ""
  :depends-on ("dnsmasq-web-config-agent"
               "flexi-streams"
               "rove")
  :components ((:module "tests"
                :components
                ((:file "main"))))
  :description "Test system for dnsmasq-web-config-agent"
  :perform (test-op (op c)
             (declare (ignore op))
             (unless (symbol-call :rove :run c)
               (error "dnsmasq-web-config-agent tests failed"))))
