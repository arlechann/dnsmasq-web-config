(in-package #:dnsmasq-web-config)

(defun send-hosts-request (stream content)
  ;; ソケット切断時の再接続に TCP の宛先を与えないよう、相対 URI と Host ヘッダーを使う。
  (multiple-value-bind (body status)
      (dexador:request "/hosts"
                       :method :put :stream stream
                       :headers '(("Host" . "localhost") ("Content-Type" . "application/json"))
                       :content (json-text (json-object "data" (json-object "content" content)))
                       :keep-alive nil :use-connection-pool nil :max-redirects 0 :proxy nil)
    (declare (ignore body))
    (unless (= status 204)
      (error "Agent returned HTTP ~A." status))))

(defun publish-hosts (socket-path content)
  (let ((socket (make-instance 'sb-bsd-sockets:local-socket :type :stream :protocol 0)))
    (unwind-protect
         (sb-ext:with-timeout 10
           (sb-bsd-sockets:socket-connect socket socket-path)
           (send-hosts-request (sb-bsd-sockets:socket-make-stream
                                socket :input t :output t :element-type '(unsigned-byte 8))
                               content))
      (sb-bsd-sockets:socket-close socket :abort t))))

(defun required-environment-variable (name)
  (let ((value (uiop:getenv name)))
    (if (and value (plusp (length value)))
        value
        (error "Set ~A before starting the backend." name))))

(defun main (&key (public (asdf:system-relative-pathname :dnsmasq-web-config #P"public/")))
  (let* ((database-path (required-environment-variable "DATABASE_PATH"))
         (socket-path (required-environment-variable "AGENT_SOCKET_PATH"))
         (address (or (uiop:getenv "BACKEND_ADDRESS") "127.0.0.1"))
         (port (parse-integer (or (uiop:getenv "BACKEND_PORT") "5000")))
         (api (make-app :public-origin (uiop:getenvp "BACKEND_PUBLIC_ORIGIN")
                        :load-records (lambda () (load-host-records database-path))
                        :save-records (lambda (records) (save-host-records database-path records))
                        :publish-content (lambda (content) (publish-hosts socket-path content)))))
    (clack:clackup
     (make-site-app api (make-frontend-file-app public))
     :server :woo :address address :port port :debug nil :use-thread nil)))

(defun executable-main ()
  ;; ビルド元のパスに依存せず、実行ファイルの隣にある public/ を配信する。
  (main :public (merge-pathnames #P"public/"
                                 (uiop:pathname-directory-pathname sb-ext:*runtime-pathname*))))
