(in-package #:dnsmasq-web-config)

(defclass hosts-app (ningle:app) ())

(defmethod ningle/context:make-request ((app hosts-app) env)
  ;; JSON を Jonathan で解析するため、Lack による本文の自動解析を抑止する。
  (let* ((request-env (copy-list env))
         (content-type (getf request-env :content-type)))
    (setf (getf request-env :content-type) nil)
    (let ((request (call-next-method app request-env)))
      (setf (lack.request:request-content-type request) content-type)
      request)))

(defun json-object (&rest fields)
  (let ((object (make-hash-table :test 'equal)))
    (loop for (key value) on fields by #'cddr
          do (setf (gethash key object) value))
    object))

(defun json-text (object)
  (jonathan:to-json object))

(defun json-response (status object)
  (list status '(:content-type "application/json; charset=utf-8") (list (json-text object))))

(defun error-response (status code message &optional path)
  (let ((entry (json-object "code" code "message" message)))
    (when path
      (setf (gethash "path" entry) path))
    (json-response status (json-object "errors" (vector entry)))))

(defun records-response (records)
  (json-response 200
                 (json-object "data"
                              (map 'vector (lambda (record)
                                             (json-object "ip" (host-record-ip record)
                                                          "host" (host-record-host record)
                                                          "address_family"
                                                          (host-record-address-family record)))
                                   records))))

(defun json-request-p (request)
  (let ((type (lack.request:request-content-type request)))
    (and type
         (string-equal "application/json"
                       (string-right-trim '(#\Space #\Tab)
                                          (subseq type 0 (position #\; type)))))))

(defun decode-json-request (request)
  (when (json-request-p request)
    (handler-case
        ;; 空配列だけが全件削除を意味するため、null と区別できる値で受け取る。
        (let ((jonathan:*empty-array-value* :empty-json-array))
          (jonathan:parse
           (babel:octets-to-string (lack.request:request-content request) :encoding :utf-8)
           :as :hash-table))
      (error ()
        (values nil (error-response 400 "invalid_json"
                                    "リクエスト本文を JSON として読み取れません。"))))))

(defun parse-host-records (object)
  (let* ((data (and (hash-table-p object) (gethash "data" object)))
         (seen (make-hash-table :test 'equal)))
    (unless (or (eq data :empty-json-array) (consp data))
      (return-from parse-host-records
        (values nil (error-response 400 "invalid_data" "data にレコードの配列を指定してください。"
                                    "/data"))))
    (loop for entry in (unless (eq data :empty-json-array) data)
          for index from 0
          for path = (format nil "/data/~D" index)
          collect
          (progn
            (unless (hash-table-p entry)
              (return-from parse-host-records
                (values nil (error-response 400 "invalid_record"
                                            "レコードをオブジェクトとして指定してください。" path))))
            (let* ((ip (gethash "ip" entry))
                   (host (gethash "host" entry))
                   (family (ip-address-family ip)))
              (unless family
                (return-from parse-host-records
                  (values nil (error-response 400 "invalid_ip"
                                              "有効な IPv4 または IPv6 アドレスを入力してください。"
                                              (concatenate 'string path "/ip")))))
              (unless (host-name-p host)
                (return-from parse-host-records
                  (values nil (error-response 400 "invalid_host"
                                              "有効なホスト名を入力してください。"
                                              (concatenate 'string path "/host")))))
              (let ((key (list (string-downcase host) family)))
                (when (gethash key seen)
                  (return-from parse-host-records
                    (values nil (error-response 400 "duplicate_host"
                                                "同じホスト名とアドレス種別が重複しています。" path))))
                (setf (gethash key seen) t))
              (make-host-record :ip ip :host host :address-family family))))))

(defun route-handler (operation)
  (lambda (parameters)
    (declare (ignore parameters))
    (handler-case (funcall operation)
      (error (condition)
        (format *error-output* "~&Hosts API failed: ~A~%" condition)
        (error-response 500 "internal_error" "hosts データの処理に失敗しました。")))))

(defun apply-hosts (records publish-content)
  (handler-case
      (progn (funcall publish-content (render-hosts records))
             '(204 nil nil))
    (error (condition)
      (format *error-output* "~&Hosts publication failed: ~A~%" condition)
      (error-response 500 "publish_failed" "保存済みの内容を hosts ファイルに反映できませんでした。"))))

(defmethod ningle/app:not-found ((app hosts-app))
  (error-response 404 "not_found" "指定された API が見つかりません。"))

(defun csrf-error-response ()
  (error-response 403 "invalid_csrf_token" "リクエストの安全性を確認できませんでした。"))

(defun csrf-token-response (protection request)
  (let ((origin (csrf-request-origin protection request)))
    (unless origin
      (return-from csrf-token-response (csrf-error-response)))
    (multiple-value-bind (token cookie) (issue-csrf-token protection origin request)
      (destructuring-bind (status headers body) (json-response 200 (json-object "token" token))
        (list status (append headers '(:cache-control "no-store")
                             (when cookie (list :set-cookie cookie)))
              body)))))

(defun csrf-route-handler (protection operation)
  (route-handler (lambda ()
                   (if (request-csrf-valid-p protection ningle:*request*)
                       (funcall operation)
                       (csrf-error-response)))))

(defun make-app (&key load-records save-records publish-content public-origin
                      (csrf-random-bytes #'ironclad:random-data))
  (let ((app (make-instance 'hosts-app))
        (csrf (make-csrf-protection public-origin csrf-random-bytes)))
    (setf (ningle:route app "/api/hosts" :method :get)
          (route-handler (lambda () (records-response (funcall load-records))))
          (ningle:route app "/api/csrf-token" :method :get)
          (route-handler (lambda () (csrf-token-response csrf ningle:*request*)))
          (ningle:route app "/api/hosts" :method :put)
          (csrf-route-handler csrf
           (lambda ()
             (multiple-value-bind (object parse-error) (decode-json-request ningle:*request*)
               (or parse-error
                   (multiple-value-bind (records validation-error) (parse-host-records object)
                     (or validation-error
                         (progn (funcall save-records records)
                                (records-response records))))))))
          (ningle:route app "/api/hosts/apply" :method :post)
          (csrf-route-handler csrf (lambda () (apply-hosts (funcall load-records) publish-content))))
    (let ((application (lack.component:to-app app)))
      (lambda (env)
        (let ((response (funcall application env)))
          ;; Ningle の本文解析エラーもフロントエンドで表示できる形式にそろえる。
          (if (and (= 400 (first response)) (null (second response)))
              (error-response 400 "invalid_json" "リクエスト本文を JSON として読み取れません。")
              response))))))

(defparameter *frontend-asset-path*
  (let ((segment "[A-Za-z0-9_-][A-Za-z0-9_.-]*"))
    (cl-ppcre:create-scanner (format nil "\\A/assets/(?:~A/)*~A\\z" segment segment))))

(defun frontend-file-path (path)
  (cond ((member path '("/hosts" "/hosts/edit" "/index.html") :test #'equal) "/index.html")
        ((and path (cl-ppcre:scan *frontend-asset-path* path)) path)))

(defun make-site-app (api files)
  (lambda (env)
    (let ((method (getf env :request-method))
          (path (getf env :path-info)))
      (if (member method '(:get :head))
          (let ((file (frontend-file-path path)))
            (cond ((equal path "/") '(302 (:location "/hosts") nil))
                  (file
                   (let ((file-env (copy-list env)))
                     (setf (getf file-env :path-info) file)
                     (destructuring-bind (status headers body) (funcall files file-env)
                       ;; Woo で GET と同じ Content-Length を保ち、HEAD の本文を省く。
                       (list status headers (if (eq method :head) '("") body)))))
                  (t (funcall api env))))
          (funcall api env)))))

(defun make-frontend-file-app (public)
  (lambda (env)
    (let* ((root (ignore-errors (truename public)))
           (file (and root (ignore-errors
                            (truename (merge-pathnames (subseq (getf env :path-info) 1) root))))))
      ;; public はシンボリックリンクなので、解決後のディレクトリを配信範囲とする。
      (or (when (and file (uiop:subpathp file root) (not (uiop:directory-pathname-p file)))
            (with-open-file (stream file :element-type '(unsigned-byte 8) :if-does-not-exist nil)
              (when stream
                (list 200 (list :content-type (mimes:mime file)
                                :content-length (file-length stream))
                      file))))
          '(404 (:content-type "text/plain" :content-length 9) ("Not Found"))))))
