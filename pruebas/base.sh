#!/bin/sh
# Prueba permisos y reglas en un Postgres vacío. Uso: PGHOST=... PGPORT=... PGUSER=postgres pruebas/base.sh
set -e;cd "$(dirname "$0")/..";export PGDATABASE=vulcapp_prueba
dropdb --if-exists $PGDATABASE;createdb $PGDATABASE
psql -qX -v ON_ERROR_STOP=1 -f pruebas/preparar.sql
for m in supabase/migrations/*.sql;do psql -qX -v ON_ERROR_STOP=1 -1 -f "$m";done
psql -qXAt -f pruebas/base.sql >/dev/null
echo "Base: todo bien"
