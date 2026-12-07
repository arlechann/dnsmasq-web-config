(in-package #:dnsmasq-web-config)

(defstruct host-record ip host address-family)

(defparameter *hostname-syntax*
  (let ((label "[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?"))
    (cl-ppcre:create-scanner (format nil "\\A~A(?:\\.~A)*\\z" label label))))

(defun host-name-p (value)
  (and (stringp value)
       (<= (length value) 253)
       (cl-ppcre:scan *hostname-syntax* value)))

(defun ip-address-family (address)
  (when (and (stringp address) (<= 1 (length address) 45))
    (handler-case
        (cond ((find #\: address)
               (when (every (lambda (character) (find character "0123456789abcdefABCDEF.:"))
                            address)
                 (sb-bsd-sockets:make-inet6-address (coerce address 'simple-string))
                 "IPv6"))
              ((cl-ppcre:scan "\\A(?:0|[1-9][0-9]{0,2})(?:\\.(?:0|[1-9][0-9]{0,2})){3}\\z"
                              address)
               (sb-bsd-sockets:make-inet-address address)
               "IPv4"))
      (error () nil))))

(defun render-hosts (records)
  (with-output-to-string (output)
    (dolist (record records)
      (format output "~A ~A~%" (host-record-ip record) (host-record-host record)))))
