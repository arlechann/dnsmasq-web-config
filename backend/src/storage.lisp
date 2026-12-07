(in-package #:dnsmasq-web-config)

(defun load-host-records (database-path)
  (dbquery:with-connection (connection :sqlite3 :database-name database-path :cached nil)
    (mapcar (lambda (row)
              (make-host-record :ip (getf row :|ip|)
                                :host (getf row :|host|)
                                :address-family (getf row :|address_family|)))
            (dbquery:query-all connection
                               "SELECT ip, host, address_family FROM records
                                ORDER BY display_order, host, address_family"))))

(defun save-host-records (database-path records)
  (dbquery:with-connection (connection :sqlite3 :database-name database-path :cached nil)
    (dbquery:with-transaction connection
      (dbi:do-sql connection "DELETE FROM records")
      (loop for record in records
            for display-order from 0
            do (dbi:do-sql connection
                           "INSERT INTO records (ip, host, address_family, display_order)
                            VALUES (?, ?, ?, ?)"
                           (list (host-record-ip record) (host-record-host record)
                                 (host-record-address-family record) display-order))))))
