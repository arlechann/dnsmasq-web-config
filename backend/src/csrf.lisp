(in-package #:dnsmasq-web-config)

(defstruct (csrf-protection (:constructor %make-csrf-protection))
  key
  random-bytes
  public-origins)

(defun parse-public-origins (value)
  (when value
    (let ((origins (mapcar (lambda (entry) (string-trim '(#\Space #\Tab) entry))
                           (uiop:split-string value :separator '(#\,)))))
      (loop for origin in (remove-duplicates origins :test #'string-equal)
            unless (cl-ppcre:scan "\\Ahttps?://(?:[A-Za-z0-9.-]+|\\[[A-Fa-f0-9:]+\\])(?::[0-9]+)?\\z"
                                   origin)
              do (error "BACKEND_PUBLIC_ORIGIN must be a comma-separated list of HTTP(S) origins without paths.")
            collect (cons (subseq origin (+ 3 (search "://" origin))) origin)))))

(defun make-csrf-protection (public-origin random-bytes)
  (%make-csrf-protection :key (funcall random-bytes 32)
                         :random-bytes random-bytes
                         :public-origins (parse-public-origins public-origin)))

(defun csrf-request-header (request name)
  (let ((headers (lack.request:request-headers request)))
    (when headers (gethash name headers))))

(defun csrf-origins-for-host (protection host)
  (when host
    (let ((public-origins (csrf-protection-public-origins protection)))
      (cond (public-origins
             (loop for (authority . origin) in public-origins
                   when (string-equal host authority) collect origin))
            ((cl-ppcre:scan "\\A(?:localhost|127\\.0\\.0\\.1|\\[::1\\])(?::[0-9]+)?\\z"
                            (string-downcase host))
             (list (concatenate 'string "http://" host)))))))

(defun csrf-request-origin (protection request &key require-origin)
  (let ((allowed (csrf-origins-for-host protection (csrf-request-header request "host")))
        ;; GET に Origin が付かない場合、同じ Host の HTTP と HTTPS を識別する。
        (origin (or (csrf-request-header request "origin")
                    (unless require-origin (csrf-request-header request "x-csrf-origin")))))
    (cond (origin (find origin allowed :test #'string-equal))
          (require-origin nil)
          ((null (rest allowed)) (first allowed)))))

(defun secure-csrf-origin-p (origin)
  (eql 0 (search "https://" origin)))

(defun csrf-cookie-name (origin)
  (if (secure-csrf-origin-p origin) "__Host-dnsmasq-csrf" "dnsmasq-csrf"))

(defun csrf-request-cookie (origin request)
  (cdr (assoc (csrf-cookie-name origin) (lack.request:request-cookies request) :test #'string=)))

(defun sign-csrf-token (protection nonce)
  (let ((hmac (ironclad:make-hmac (csrf-protection-key protection) :sha256)))
    (ironclad:update-hmac hmac (ironclad:ascii-string-to-byte-array nonce))
    (concatenate 'string nonce "." (ironclad:byte-array-to-hex-string (ironclad:hmac-digest hmac)))))

(defun csrf-token= (left right)
  (and (stringp left) (stringp right) (= (length left) (length right))
       (ironclad:constant-time-equal (babel:string-to-octets left) (babel:string-to-octets right))))

(defun valid-csrf-cookie-p (protection token)
  (and (stringp token)
       (cl-ppcre:scan "\\A[0-9a-f]{64}\\.[0-9a-f]{64}\\z" token)
       ;; Cookie に任意の値を入れても、発行済みの署名がなければ受け付けない。
       (csrf-token= token (sign-csrf-token protection (subseq token 0 64)))))

(defun request-csrf-valid-p (protection request)
  (let ((origin (csrf-request-origin protection request :require-origin t)))
    (when origin
      (let ((cookie (csrf-request-cookie origin request)))
        (and (valid-csrf-cookie-p protection cookie)
             (csrf-token= cookie (csrf-request-header request "x-csrf-token")))))))

(defun issue-csrf-token (protection origin request)
  (let ((cookie (csrf-request-cookie origin request)))
    (if (valid-csrf-cookie-p protection cookie)
        (values cookie nil)
        (let ((token (sign-csrf-token protection
                                      (ironclad:byte-array-to-hex-string
                                       (funcall (csrf-protection-random-bytes protection) 32)))))
          (values token (format nil "~A=~A; Path=/; HttpOnly; SameSite=Strict~A"
                                (csrf-cookie-name origin) token
                                (if (secure-csrf-origin-p origin) "; Secure" "")))))))
