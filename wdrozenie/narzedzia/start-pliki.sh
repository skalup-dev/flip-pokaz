#!/bin/sh
# Start schowka na pliki (storage-api): klucze z /klucze.
set -e
set -a; . /klucze/wspolne.env; set +a
export SERVICE_KEY="$SERVICE_ROLE_KEY"
export AUTH_JWT_SECRET="$JWT_SECRET"
export PGRST_JWT_SECRET="$JWT_SECRET"
export DATABASE_URL="postgres://supabase_storage_admin:${POSTGRES_PASSWORD}@baza:5432/postgres"
export STORAGE_PUBLIC_URL="https://${ADRES}"
exec docker-entrypoint.sh node dist/start/server.js
