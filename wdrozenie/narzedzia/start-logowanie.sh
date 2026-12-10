#!/bin/sh
# Start logowania (GoTrue): klucze z /klucze, poczta z SEKRETY (SMTP_PASS).
set -e
set -a; . /klucze/wspolne.env; set +a
export GOTRUE_DB_DATABASE_URL="postgres://supabase_auth_admin:${POSTGRES_PASSWORD}@baza:5432/postgres"
export GOTRUE_JWT_SECRET="$JWT_SECRET"
export API_EXTERNAL_URL="https://${ADRES}/auth/v1"
export GOTRUE_JWT_ISSUER="https://${ADRES}/auth/v1"
export GOTRUE_SITE_URL="https://${ADRES}/prawdziwa/"
export GOTRUE_URI_ALLOW_LIST="https://${ADRES}/**"
if [ -n "${SMTP_PASS:-}" ]; then
  export GOTRUE_SMTP_PASS="$SMTP_PASS"
  export GOTRUE_MAILER_AUTOCONFIRM=false
else
  # bez klucza do poczty (np. pierwszy test) konta potwierdzają się same
  echo "UWAGA: brak SMTP_PASS w SEKRETY – maile wyłączone, konta potwierdzane od razu"
  export GOTRUE_MAILER_AUTOCONFIRM=true
fi
exec auth
