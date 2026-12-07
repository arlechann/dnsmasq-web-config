(defpackage #:dnsmasq-web-config/tests
  (:use #:cl #:rove))
(in-package #:dnsmasq-web-config/tests)

(defun read-json (text)
  (let ((jonathan:*empty-array-value* #()))
    (jonathan:parse text :as :hash-table)))

(defun request (app method path &optional body)
  (let* ((headers (make-hash-table :test 'equal))
         (octets (and body (flexi-streams:string-to-octets body :external-format :utf-8)))
         (content-type (and body "application/json")))
    (when content-type
      (setf (gethash "content-type" headers) content-type))
    (let ((response
            (funcall app (list :request-method method :path-info path :script-name ""
                               :headers headers :content-type content-type
                               :content-length (and octets (length octets))
                               :raw-body (and octets (flexi-streams:make-in-memory-input-stream
                                                     octets))))))
      (values (first response)
              (when (third response)
                (read-json (first (third response))))))))

(defmacro with-fake-app ((app records writes published &key publish-error) &body body)
  `(let ((,records nil)
         (,writes 0)
         (,published nil)
         (*error-output* (make-broadcast-stream)))
     (declare (ignorable ,records ,writes ,published))
     (let ((,app (dnsmasq-web-config:make-app
                  :load-records (lambda () ,records)
                  :save-records (lambda (new-records)
                                  (incf ,writes)
                                  (setf ,records new-records))
                  :publish-content (lambda (content)
                                     (when ,publish-error (error "Agent unavailable"))
                                     (push content ,published)))))
       ,@body)))

(deftest saving-and-applying-are-independent
  (with-fake-app (app records writes published)
    (multiple-value-bind (status body) (request app :get "/api/hosts")
      (ok (= 200 status))
      (ok (equalp (gethash "data" body) #())))
    (multiple-value-bind (status body)
        (request app :put "/api/hosts"
                 "{\"data\":[{\"ip\":\"2001:db8::10\",\"host\":\"app.example.test\"},{\"ip\":\"192.0.2.10\",\"host\":\"app.example.test\"}]}")
      (ok (= 200 status))
      (ok (equal '("IPv6" "IPv4")
                 (map 'list (lambda (record) (gethash "address_family" record))
                      (gethash "data" body)))))
    (ok (= 1 writes))
    (ok (null published))
    (ok (= 204 (request app :post "/api/hosts/apply")))
    (ok (equal (list (format nil "2001:db8::10 app.example.test~%192.0.2.10 app.example.test~%"))
               published))
    (ok (= 200 (request app :put "/api/hosts" "{\"data\":[]}")))
    (ok (= 204 (request app :post "/api/hosts/apply")))
    (ok (equal "" (first published)))))

(deftest invalid-input-never-changes-saved-data
  (with-fake-app (app records writes published)
    (dolist (body '("{" "{}" "{\"data\":null}" "{\"data\":{}}" "{\"data\":[[]]}"
                    "{\"data\":[{\"ip\":\"192.0.2.999\",\"host\":\"app.example.test\"}]}"
                    "{\"data\":[{\"ip\":\"192.0.2.10\",\"host\":\"app\\nexample.test\"}]}"
                    "{\"data\":[{\"ip\":\"192.0.2.10\",\"host\":\"app.example.test\"},{\"ip\":\"192.0.2.11\",\"host\":\"APP.example.test\"}]}"))
      (multiple-value-bind (status error-body) (request app :put "/api/hosts" body)
        (ok (= 400 status))
        (ok (plusp (length (gethash "errors" error-body))))))
    (ok (zerop writes))
    (ok (null published))))

(deftest failed-application-returns-an-error-to-display
  (with-fake-app (app records writes published :publish-error t)
    (multiple-value-bind (status body) (request app :post "/api/hosts/apply")
      (ok (= 500 status))
      (ok (equal "publish_failed" (gethash "code" (first (gethash "errors" body))))))
    (ok (zerop writes))))

(deftest hosts-api-is-only-available-under-api
  (with-fake-app (app records writes published)
    (ok (= 404 (request app :get "/hosts")))
    (ok (= 404 (request app :put "/hosts" "{\"data\":[]}")))
    (ok (= 404 (request app :post "/hosts/apply")))
    (ok (zerop writes))
    (ok (null published))))

(deftest frontend-pages-and-assets-share-the-backend-http-server
  (let ((site (uiop:symbol-call :dnsmasq-web-config :make-site-app
                                (lambda (env)
                                  (list 404 nil (list (getf env :path-info))))
                                (lambda (env)
                                  (list 200 '(:content-length 10)
                                        (list (getf env :path-info)))))))
    (flet ((response (method path)
             (funcall site (list :request-method method :path-info path))))
      (ok (equal '(302 (:location "/hosts") nil) (response :get "/")))
      (dolist (page '("/hosts" "/hosts/edit" "/index.html"))
        (ok (equal '(200 (:content-length 10) ("/index.html")) (response :get page))))
      (ok (equal '(200 (:content-length 10) ("/assets/index-abc123.js"))
                 (response :get "/assets/index-abc123.js")))
      (ok (equal '(200 (:content-length 10) ("")) (response :head "/hosts")))
      (ok (equal '(404 nil ("/api/hosts")) (response :get "/api/hosts")))
      (ok (equal '(404 nil ("/hosts/edit")) (response :put "/hosts/edit")))
      (ok (equal '(404 nil ("/other")) (response :get "/other"))))))

(defun agent-exchange (status-line content)
  (let* ((response (format nil "HTTP/1.1 ~A~C~%Content-Length: 0~C~%~C~%"
                           status-line #\Return #\Return #\Return))
         (input (flexi-streams:make-in-memory-input-stream
                 (flexi-streams:string-to-octets response :external-format :utf-8)))
         (output (flexi-streams:make-in-memory-output-stream)))
    (with-open-stream (stream (make-two-way-stream input output))
      (uiop:symbol-call :dnsmasq-web-config :send-hosts-request stream content))
    (flexi-streams:octets-to-string (flexi-streams:get-output-stream-sequence output)
                                   :external-format :utf-8)))

(deftest sends-the-agent-json-over-the-connected-stream
  (let* ((content (format nil "# 日本語~%192.0.2.10 app.example.test~%"))
         (sent (agent-exchange "204 No Content" content))
         (separator (format nil "~C~%~C~%" #\Return #\Return))
         (body (read-json (subseq sent (+ (search separator sent) (length separator))))))
    (ok (eql 0 (search "PUT /hosts HTTP/1.1" sent)))
    (ok (search "Host: localhost" sent :test #'char-equal))
    (ok (search "Content-Type: application/json" sent :test #'char-equal))
    (ok (equal content (gethash "content" (gethash "data" body))))))

(deftest requires-the-agent-to-confirm-success
  (ok (signals (agent-exchange "200 OK" "")))
  (ok (signals (agent-exchange "500 Internal Server Error" ""))))
