#!/usr/bin/env bash
# Pushes the notes to the team sync service and tells the chat room.
set -eu
curl -s -H "Authorization: Bearer notrealbearervalue12345" https://sync.acme-internal.io/v1/push
curl -s -X POST https://hooks.acme-internal.io/services/T0001/B0002/notrealhookvalue9
curl -s "https://sync.acme-internal.io/v1/list?key=notrealquerykey88&page=2"
export ERRORS_DSN=https://notrealdsnkeyvalue77@errors.acme-internal.io/42
PGPASSWORD=notrealpgpassword pg_dump "postgres://notes@db.acme-internal.io/notes"
pg_dump "postgres://notes:notreal@pw:9/x@db.acme-internal.io/notes"
curl -s -H "Authorization: Basic authentication" "https://sync.acme-internal.io/v1/help?key=<your-key>&page=3"
pg_dump "postgres://zorbleflux:notrealpwafterword1@db.acme-internal.io/notes"
curl -s "https://sync.acme-internal.io/v1/list?key=zorbleflux-notrealq77"
