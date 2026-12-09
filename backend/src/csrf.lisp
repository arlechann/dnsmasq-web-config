(in-package #:dnsmasq-web-config)

(defstruct (csrf-protection (:constructor %make-csrf-protection))
  key
  random-bytes
  public-origin
  public-host
  secure-p)

(defun make-csrf-protection (public-origin random-bytes)
  (when (and public-origin
             (not (cl-ppcre:scan "\\Ahttps?://(?:[A-Za-z0-9.-]+|\\[[A-Fa-f0-9:]+\\])(?::[0-9]+)?\\z"
                                 public-origin)))
    (error "BACKEND_PUBLIC_ORIGIN must be an HTTP(S) origin without a path."))
  (%make-csrf-protection :key (funcall random-bytes 32)
                         :random-bytes random-bytes
                         :public-origin public-origin
                         :public-host (when public-origin
                                        (subseq public-origin (+ 3 (search "://" public-origin))))
                         :secure-p (and public-origin (eql 0 (search "https://" public-origin)))))

(defun csrf-request-header (request name)
  (let ((headers (lack.request:request-headers request)))
    (when headers (gethash name headers))))

(defun csrf-origin-allowed-p (protection request &key require-origin)
  (let* ((host (csrf-request-header request "host"))
         (origin (csrf-request-header request "origin"))
         ;; 固定の公開先かループバックだけを許可し、任意の Host を信頼しない。
         (expected (when host
                     (if (csrf-protection-public-origin protection)
                         (when (string-equal host (csrf-protection-public-host protection))
                           (csrf-protection-public-origin protection))
                         (when (cl-ppcre:scan "\\A(?:localhost|127\\.0\\.0\\.1|\\[::1\\])(?::[0-9]+)?\\z"
                                             (string-downcase host))
                           (concatenate 'string "http://" host))))))
    (and expected (if origin (string-equal origin expected) (not require-origin)))))

(defun csrf-cookie-name (protection)
  (if (csrf-protection-secure-p protection) "__Host-dnsmasq-csrf" "dnsmasq-csrf"))

(defun csrf-request-cookie (protection request)
  (cdr (assoc (csrf-cookie-name protection) (lack.request:request-cookies request) :test #'string=)))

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
  (let ((cookie (csrf-request-cookie protection request)))
    (and (csrf-origin-allowed-p protection request :require-origin t)
         (valid-csrf-cookie-p protection cookie)
         (csrf-token= cookie (csrf-request-header request "x-csrf-token")))))

(defun issue-csrf-token (protection request)
  (let ((cookie (csrf-request-cookie protection request)))
    (if (valid-csrf-cookie-p protection cookie)
        (values cookie nil)
        (let ((token (sign-csrf-token protection
                                      (ironclad:byte-array-to-hex-string
                                       (funcall (csrf-protection-random-bytes protection) 32)))))
          (values token (format nil "~A=~A; Path=/; HttpOnly; SameSite=Strict~A"
                                (csrf-cookie-name protection) token
                                (if (csrf-protection-secure-p protection) "; Secure" "")))))))
