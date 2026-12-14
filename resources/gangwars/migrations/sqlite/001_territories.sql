-- The gang that holds each capturable zone, by the zone's id in the map; a zone with no row keeps the map's owner.
CREATE TABLE territories (
    zone TEXT PRIMARY KEY,
    gang TEXT NOT NULL
) WITHOUT ROWID;
