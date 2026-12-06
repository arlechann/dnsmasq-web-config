(uiop:define-package dnsmasq-web-config-agent
  (:use #:cl)
  (:export #:make-app #:main))
(in-package #:dnsmasq-web-config-agent)

(defun single-field (object key)
  (when (and (consp object) (null (rest object)))
    (let ((field (first object)))
      (when (and (consp field) (equal (car field) key))
        (cdr field)))))

(defun request-content (request)
  (let ((content-type (lack.request:request-content-type request)))
    (when (and content-type
               (string-equal "application/json"
                             (string-right-trim '(#\Space #\Tab)
                                                (subseq content-type 0
                                                        (position #\; content-type)))))
      (single-field (single-field (lack.request:request-body-parameters request) "data")
                    "content"))))

(defun put-hosts (request write-hosts)
  (let ((content (request-content request)))
    (unless (stringp content)
      (return-from put-hosts '(400 nil ("Invalid hosts request"))))
    (handler-case
        (progn
          (funcall write-hosts content)
          '(204 nil nil))
      (error (condition)
        (format *error-output* "~&Could not replace hosts file: ~A~%" condition)
        '(500 nil ("Could not replace hosts file"))))))

(defun make-app (write-hosts)
  (let ((app (make-instance 'ningle:app)))
    (setf (ningle:route app "/hosts" :method :put)
          (lambda (parameters)
            (declare (ignore parameters))
            (put-hosts ningle:*request* write-hosts)))
    (lack.component:to-app app)))

(defun hosts-file-mode (path)
  (handler-case
      (let ((mode (sb-posix:stat-mode (sb-posix:lstat path))))
        (unless (sb-posix:s-isreg mode)
          (error 'file-error :pathname path))
        (logand mode #o777))
    (sb-posix:syscall-error (condition)
      (if (= (sb-posix:syscall-errno condition) sb-posix:enoent)
          #o644
          (error condition)))))

(defun replace-hosts-file (path content)
  (let ((mode (hosts-file-mode path)))
    (uiop:with-temporary-file
        (:stream stream :pathname temporary
         :directory (uiop:pathname-directory-pathname path)
         :prefix ".hosts-" :element-type '(unsigned-byte 8))
      (sb-posix:chmod (uiop:native-namestring temporary) #o600)
      (write-sequence (babel:string-to-octets content :encoding :utf-8) stream)
      :close-stream
      (sb-posix:chmod (uiop:native-namestring temporary) mode)
      ;; 拡張子のない保存先にも指定どおりの名前で書き込むため、POSIX の rename を使う。
      (sb-posix:rename (uiop:native-namestring temporary) (uiop:native-namestring path)))))

(defun required-path (variable)
  (let ((value (uiop:getenv variable)))
    (unless (and value (plusp (length value)))
      (error "Set the ~A environment variable to a file path." variable))
    (uiop:ensure-absolute-pathname (uiop:parse-native-namestring value) (uiop:getcwd))))

(defun main ()
  (let* ((hosts-path (required-path "HOSTS_PATH"))
         (socket-path (uiop:native-namestring (required-path "SOCKET_PATH")))
         (socket (make-instance 'sb-bsd-sockets:local-socket
                                :type :stream :protocol 0)))
    (unwind-protect
         (progn
           (sb-bsd-sockets:socket-bind socket socket-path)
           (unwind-protect
                (progn
                  (sb-posix:chmod socket-path #o660)
                  ;; Woo にソケットのパスを渡すと、既存の項目が削除され、
                  ;; 誰でも書き込める権限で作成されるため、バインド済みの記述子を渡す。
                  (clack:clackup (make-app (lambda (content)
                                             (replace-hosts-file hosts-path content)))
                                 :server :woo :fd (sb-posix:dup
                                                   (sb-bsd-sockets:socket-file-descriptor socket))
                                 :debug nil :use-thread nil :silent t))
             (sb-posix:unlink socket-path)))
      (sb-bsd-sockets:socket-close socket))))
