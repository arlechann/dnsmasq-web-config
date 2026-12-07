(defpackage dnsmasq-web-config-agent/tests/main
  (:use :cl :rove))
(in-package :dnsmasq-web-config-agent/tests/main)

(defun put-hosts (body writer &key (method :put) (path "/hosts")
                                   (content-type "application/json") reload-hosts)
  (let ((request (flexi-streams:string-to-octets body :external-format :utf-8))
        (headers (make-hash-table :test 'equal)))
    (when content-type
      (setf (gethash "content-type" headers) content-type))
    (funcall (dnsmasq-web-config-agent:make-app writer :reload-hosts reload-hosts)
             (list :request-method method :script-name "" :path-info path
                   :query-string "" :content-type content-type
                   :content-length (length request) :headers headers
                   :raw-body (flexi-streams:make-in-memory-input-stream request)))))

(deftest put-replaces-the-configured-content
  (let ((cases (list (cons "{\"data\":{\"content\":\"\"}}" "")
                     (cons "{\"data\":{\"content\":\"  # 日本語\\r\\n192.0.2.10 app.example.test  \"}}"
                           (format nil "  # 日本語~C~C192.0.2.10 app.example.test  "
                                   #\Return #\Newline)))))
    (dolist (test-case cases)
      (let ((writes nil))
        (ok (equal '(204 nil nil)
                   (put-hosts (car test-case) (lambda (text) (push text writes)))))
        (ok (equal (list (cdr test-case)) writes))))))

(deftest invalid-requests-never-write
  (dolist (body '("" "{" "{}" "[]" "{\"data\":[]}" "{\"data\":{}}"
                  "{\"data\":{\"content\":null}}" "{\"data\":{\"content\":false}}"
                  "{\"data\":{\"content\":7}}" "{\"data\":{\"content\":[]}}"
                  "{\"data\":{\"content\":{}}}" "{\"data\":{\"content\":"
                  "[{\"data\":{\"content\":\"ok\"}}]" "{\"data\":[{\"content\":\"ok\"}]}"
                  "{\"data\":{\"content\"=\"ok\"}}" "{\"data\":{\"content\":\"\\q\"}}"
                  "{\"data\":{\"content\":\"ok\"},\"meta\":{}}"
                  "{\"data\":{\"content\":\"ok\",\"revision\":1}}"))
    (ok (= 400 (first (put-hosts body (lambda (text)
                                       (error "Unexpected write of ~S" text))))))))

(deftest put-requires-json-content-type
  (flet ((unexpected-write (text) (error "Unexpected write of ~S" text)))
    (dolist (content-type '(nil "text/plain" "application/json-other"))
      (ok (= 400 (first (put-hosts "{\"data\":{\"content\":\"ok\"}}"
                                 #'unexpected-write :content-type content-type))))))
  (let ((writes nil))
    (ok (= 204 (first (put-hosts "{\"data\":{\"content\":\"日本語\"}}"
                               (lambda (text) (push text writes))
                               :content-type "Application/JSON; charset=utf-8"))))
    (ok (equal '("日本語") writes))))

(deftest only-the-first-json-object-is-used
  (dolist (suffix '(" {\"data\":{\"content\":\"second\"}}" " trailing data"))
    (let ((writes nil))
      (ok (= 204 (first (put-hosts (concatenate 'string
                                               "{\"data\":{\"content\":\"first\"}}" suffix)
                                  (lambda (text) (push text writes))))))
      (ok (equal '("first") writes)))))

(deftest a-large-hosts-file-is-written-intact
  (let* ((content (with-output-to-string (stream)
                    (dotimes (index 50000)
                      (format stream "192.0.2.10 host~D.example.test~%" index))))
         (json (with-output-to-string (stream)
                 (write-string "{\"data\":{\"content\":\"" stream)
                 (loop for character across content
                       do (if (char= character #\Newline)
                              (write-string "\\n" stream)
                              (write-char character stream)))
                 (write-string "\"}}" stream)))
         (received nil))
    (ok (= 204 (first (put-hosts json (lambda (text) (setf received text))))))
    (ok (equal content received))))

(deftest other-routes-never-write
  (flet ((unexpected-write (text) (error "Unexpected write of ~S" text)))
    (ok (= 404 (first (put-hosts "{}" #'unexpected-write :path "/other"))))
    (ok (= 404 (first (put-hosts "{}" #'unexpected-write :method :get))))))

(deftest unsuccessful-file-replacement-returns-server-error
  (ok (= 500 (first (put-hosts "{\"data\":{\"content\":\"hosts\"}}"
                               (lambda (text)
                                 (declare (ignore text))
                                 (error 'file-error :pathname #P"/test/hosts")))))))

(deftest successful-save-runs-reload-with-the-new-content
  (let ((saved-content nil)
        (reloaded-content nil))
    (ok (= 204 (first (put-hosts "{\"data\":{\"content\":\"new hosts\"}}"
                                 (lambda (content) (setf saved-content content))
                                 :reload-hosts (lambda () (push saved-content reloaded-content))))))
    (ok (equal '("new hosts") reloaded-content))))

(deftest rejected-and-unsaved-requests-never-run-reload
  (let ((reloads 0)
        (*error-output* (make-broadcast-stream)))
    (flet ((reload-hosts () (incf reloads))
           (failed-write (content)
             (declare (ignore content))
             (error 'file-error :pathname #P"/test/hosts")))
      (ok (= 400 (first (put-hosts "{}" #'failed-write :reload-hosts #'reload-hosts))))
      (ok (= 500 (first (put-hosts "{\"data\":{\"content\":\"new hosts\"}}"
                                  #'failed-write :reload-hosts #'reload-hosts)))))
    (ok (zerop reloads))))

(deftest failed-reload-reports-an-error-and-retains-the-new-content
  (let ((saved-content nil)
        (*error-output* (make-broadcast-stream)))
    (ok (= 500 (first (put-hosts "{\"data\":{\"content\":\"new hosts\"}}"
                                 (lambda (content) (setf saved-content content))
                                 :reload-hosts (lambda () (error "Reload failed"))))))
    (ok (equal "new hosts" saved-content))))
