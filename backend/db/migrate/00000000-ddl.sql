CREATE TABLE records (
    ip VARCHAR NOT NULL,
    host VARCHAR NOT NULL COLLATE NOCASE,
    address_family VARCHAR NOT NULL,
    display_order INTEGER NOT NULL,
    UNIQUE (host, address_family)
);
