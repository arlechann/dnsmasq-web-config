(defpackage #:dnsmasq-web-config/tests
  (:use #:cl #:rove))
(in-package #:dnsmasq-web-config/tests)

(defun read-json (text)
  (let ((jonathan:*empty-array-value* #()))
    (jonathan:parse text :as :hash-table)))

(defun request (app method path &optional body extra-headers)
  (let* ((headers (make-hash-table :test 'equal))
         (octets (and body (flexi-streams:string-to-octets body :external-format :utf-8)))
         (content-type (and body "application/json")))
    (setf (gethash "host" headers) "127.0.0.1:5000")
    (dolist (entry extra-headers)
      (setf (gethash (car entry) headers) (cdr entry)))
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
                (read-json (first (third response))))
              (second response)))))

(defun csrf-headers (app)
  (multiple-value-bind (status body headers) (request app :get "/api/csrf-token")
    (when (= 200 status)
      (let ((cookie (getf headers :set-cookie)))
        (list (cons "origin" "http://127.0.0.1:5000")
              (cons "cookie" (subseq cookie 0 (position #\; cookie)))
              (cons "x-csrf-token" (gethash "token" body)))))))

(defmacro with-fake-app ((app records writes published &key publish-error public-origin) &body body)
  `(let ((,records nil)
         (,writes 0)
         (,published nil)
         (entropy-byte 0)
         (*error-output* (make-broadcast-stream)))
     (declare (ignorable ,records ,writes ,published))
     (let ((,app (dnsmasq-web-config:make-app
                  :public-origin ,public-origin
                  :csrf-random-bytes (lambda (size)
                                       (make-array size :element-type '(unsigned-byte 8)
                                                        :initial-element (incf entropy-byte)))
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
    (let ((headers (csrf-headers app)))
      (multiple-value-bind (status body) (request app :get "/api/hosts")
        (ok (= 200 status))
        (ok (equalp (gethash "data" body) #())))
      (multiple-value-bind (status body)
          (request app :put "/api/hosts"
                   "{\"data\":[{\"ip\":\"2001:db8::10\",\"host\":\"app.example.test\"},{\"ip\":\"192.0.2.10\",\"host\":\"app.example.test\"}]}" headers)
        (ok (= 200 status))
        (ok (equal '("IPv6" "IPv4")
                   (map 'list (lambda (record) (gethash "address_family" record))
                        (gethash "data" body)))))
      (ok (= 1 writes))
      (ok (null published))
      (ok (= 204 (request app :post "/api/hosts/apply" nil headers)))
      (ok (equal (list (format nil "2001:db8::10 app.example.test~%192.0.2.10 app.example.test~%"))
                 published))
      (ok (= 200 (request app :put "/api/hosts" "{\"data\":[]}" headers)))
      (ok (= 204 (request app :post "/api/hosts/apply" nil headers)))
      (ok (equal "" (first published))))))

(deftest invalid-input-never-changes-saved-data
  (with-fake-app (app records writes published)
    (let ((headers (csrf-headers app)))
      (dolist (body '("{" "{}" "{\"data\":null}" "{\"data\":{}}" "{\"data\":[[]]}"
                      "{\"data\":[{\"ip\":\"192.0.2.999\",\"host\":\"app.example.test\"}]}"
                      "{\"data\":[{\"ip\":\"192.0.2.10\",\"host\":\"app\\nexample.test\"}]}"
                      "{\"data\":[{\"ip\":\"192.0.2.10\",\"host\":\"app.example.test\"},{\"ip\":\"192.0.2.11\",\"host\":\"APP.example.test\"}]}"))
        (multiple-value-bind (status error-body) (request app :put "/api/hosts" body headers)
          (ok (= 400 status))
          (ok (plusp (length (gethash "errors" error-body)))))))
    (ok (zerop writes))
    (ok (null published))))

(deftest failed-application-returns-an-error-to-display
  (with-fake-app (app records writes published :publish-error t)
    (multiple-value-bind (status body) (request app :post "/api/hosts/apply" nil (csrf-headers app))
      (ok (= 500 status))
      (ok (equal "publish_failed" (gethash "code" (first (gethash "errors" body))))))
    (ok (zerop writes))))

(deftest csrf-token-is-issued-with-a-browser-cookie-and-is-not-cached
  (with-fake-app (app records writes published)
    (multiple-value-bind (status body headers) (request app :get "/api/csrf-token")
      (ok (= 200 status))
      (ok (equal "no-store" (getf headers :cache-control)))
      (ok (search "HttpOnly" (or (getf headers :set-cookie) "")))
      (ok (search "SameSite=Strict" (or (getf headers :set-cookie) "")))
      (let ((token (gethash "token" body)))
        (ok (and (stringp token) (plusp (length token))))
        (ok (not (equal token (cdr (assoc "x-csrf-token" (csrf-headers app) :test #'equal)))))))
    (ok (= 403 (request app :get "/api/csrf-token" nil '(("host" . "untrusted.example")))))))

(deftest https-origin-issues-a-secure-cookie-reused-on-subsequent-requests
  (with-fake-app (app records writes published :public-origin "https://dns.example.test")
    (let ((site '(("host" . "dns.example.test"))))
      (multiple-value-bind (status body headers) (request app :get "/api/csrf-token" nil site)
        (ok (= 200 status))
        (let* ((cookie (getf headers :set-cookie))
               (token (gethash "token" body))
               (browser (acons "cookie" (subseq cookie 0 (position #\; cookie)) site)))
          (ok (search "; Secure" cookie))
          (multiple-value-bind (next-status next-body next-headers)
              (request app :get "/api/csrf-token" nil browser)
            (ok (= 200 next-status))
            (ok (equal token (gethash "token" next-body)))
            (ok (null (getf next-headers :set-cookie))))
          (ok (= 204 (request app :post "/api/hosts/apply" nil
                             (acons "x-csrf-token" token
                                    (acons "origin" "https://dns.example.test" browser))))))))))

(deftest accepts-each-configured-origin-with-its-own-cookie-policy
  (with-fake-app (app records writes published
                     :public-origin "http://127.0.0.1:5000, http://dns.example.test , https://dns.example.test")
    (dolist (site '(("127.0.0.1:5000" "http://127.0.0.1:5000" nil nil)
                    ("dns.example.test" "http://dns.example.test" "http://dns.example.test" nil)
                    ("dns.example.test" "https://dns.example.test" "https://dns.example.test" t)))
      (destructuring-bind (host origin hint secure-p) site
        (let ((host-header (list (cons "host" host))))
          (multiple-value-bind (status body headers)
              (request app :get "/api/csrf-token" nil
                       (if hint (acons "x-csrf-origin" hint host-header) host-header))
            (ok (= 200 status))
            (let* ((cookie (getf headers :set-cookie))
                   (browser (acons "x-csrf-token" (gethash "token" body)
                                   (acons "cookie" (subseq cookie 0 (position #\; cookie)) host-header))))
              (ok (eql secure-p (not (null (search "; Secure" cookie)))))
              (ok (= 204 (request app :post "/api/hosts/apply" nil (acons "origin" origin browser))))
              (ok (= 403 (request app :post "/api/hosts/apply" nil
                                 (acons "origin" "http://untrusted.example" browser))))
              (ok (= 403 (request app :post "/api/hosts/apply" nil
                                 (acons "origin" (if hint "http://127.0.0.1:5000" "http://dns.example.test")
                                        browser)))))))))
    (ok (= 403 (request app :get "/api/csrf-token" nil '(("host" . "untrusted.example")
                                                        ("x-csrf-origin" . "http://127.0.0.1:5000")))))
    (ok (= 403 (request app :get "/api/csrf-token" nil '(("host" . "dns.example.test")))))))

(deftest rejects-invalid-or-empty-configured-origins
  (dolist (origins '("http://127.0.0.1:5000," "http://127.0.0.1:5000, https://dns.example.test/hosts"))
    (ok (signals (with-fake-app (app records writes published :public-origin origins) app)))))

(deftest csrf-rejection-has-no-save-or-publish-side-effects
  (with-fake-app (app records writes published)
    (let* ((headers (csrf-headers app))
           (other-token (assoc "x-csrf-token" (csrf-headers app) :test #'equal))
           (invalid-requests
             (list nil
                   (remove "cookie" headers :key #'car :test #'equal)
                   (remove "x-csrf-token" headers :key #'car :test #'equal)
                   (remove "origin" headers :key #'car :test #'equal)
                   (append headers '(("origin" . "http://untrusted.example")))
                   (remove nil (cons other-token (remove "x-csrf-token" headers :key #'car :test #'equal)))
                   '(("origin" . "http://127.0.0.1:5000")
                     ("cookie" . "dnsmasq-csrf=forged") ("x-csrf-token" . "forged")))))
      (dolist (invalid invalid-requests)
        (loop for (method path body) in '((:put "/api/hosts" "{\"data\":[]}") (:post "/api/hosts/apply"))
              do (multiple-value-bind (status response) (request app method path body invalid)
                   (ok (= 403 status))
                   (let ((entry (and response (first (gethash "errors" response)))))
                     (ok (and entry (equal "invalid_csrf_token" (gethash "code" entry)))))))))
    (ok (zerop writes))
    (ok (null published))))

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
