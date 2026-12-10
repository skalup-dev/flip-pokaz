#!/bin/bash
# Jednorazowe przygotowanie bazy Flipa na serwerze (obraz supabase/postgres: psql, pg_dump, curl).
# Pracuje tylko raz (znacznik ${DANE}/migracja_zrobiona).
#
# A) Gdy w SEKRETY jest ZRODLO_DB_URL (baza Supabase w chmurze): kopiuje wszystko z chmury –
#    konta (z hasłami), tabele aplikacji z danymi, zasady dostępu do plików, wyzwalacze na kontach
#    i same pliki (do plików potrzebne ZRODLO_URL i ZRODLO_KLUCZ). W chmurze tylko czyta.
# B) Gdy go nie ma: zakłada pustą bazę z plików SQL w repo (prawdziwa/kod).
#
# Gdy w bazie na serwerze są już tabele aplikacji, a znacznika nie ma: błąd, nic nie nadpisuje.
set -euo pipefail

ZNACZNIK=/dane/migracja_zrobiona
PLIKI_ZROBIONE=/dane/pliki_skopiowane
KOD=/kod
set -a; . /dane/klucze/wspolne.env; set +a
LOKALNA="postgres://supabase_admin:${POSTGRES_PASSWORD}@baza:5432/postgres"
ZRODLO="${ZRODLO_DB_URL:-}"
ZRODLO_URL="${ZRODLO_URL:-}"; ZRODLO_URL="${ZRODLO_URL%/}"
PLIKI=http://pliki:5000

log() { echo "[migracja] $*"; }
blad() { log "BŁĄD: $*"; exit 1; }
trap 'log "BŁĄD w linii $LINENO – migracja przerwana"' ERR

q()  { psql "$1" -X -q -v ON_ERROR_STOP=1 -At -c "$2"; }
qq() { psql "$1" -X -q -v ON_ERROR_STOP=1 "${@:2}"; }

kolumny() { # tabela -> kolumny (bez generowanych) po przecinku
  q "$1" "select string_agg(quote_ident(column_name), ',' order by ordinal_position)
          from information_schema.columns where table_schema='${2%%.*}' and table_name='${2#*.}'
          and is_generated='NEVER'"
}

kopiuj_tabele() { # tylko kolumny, które są po obu stronach (różne wersje usług)
  local t=$1 zr lo wsp
  zr=$(kolumny "$ZRODLO" "$t"); lo=$(kolumny "$LOKALNA" "$t")
  wsp=$(comm -12 <(tr ',' '\n' <<<"$zr" | sort) <(tr ',' '\n' <<<"$lo" | sort) | paste -sd, -)
  psql "$ZRODLO" -X -q -v ON_ERROR_STOP=1 -c "\\copy (select $wsp from $t) to stdout" |
    psql "$LOKALNA" -X -q -v ON_ERROR_STOP=1 -c "set session_replication_role = replica" -c "\\copy $t($wsp) from stdin"
  log "$t: $(q "$LOKALNA" "select count(*) from $t") wierszy"
}

z_chmury() {
  log "Kopiuję z chmury (w chmurze tylko odczyt)."
  # 1. konta i schowki – przed tabelami aplikacji (one wskazują na konta)
  for t in auth.users auth.identities storage.buckets; do kopiuj_tabele "$t"; done

  # 2. tabele aplikacji: budowa + dane + uprawnienia + zasady dostępu
  local zrzut=/tmp/zrzut_public.sql
  pg_dump "$ZRODLO" --schema=public --no-owner --no-publications --no-subscriptions -f "$zrzut"
  sed -i 's/^CREATE SCHEMA public;/-- CREATE SCHEMA public; (już jest)/' "$zrzut"
  # ustawienie kolumn dodawane tylko w chmurze Supabase (pg_attver) — zwykły PostgreSQL go nie zna, pomijamy
  log "Pomijam ustawienia tylko z chmury (pg_attver): $(grep -c 'SET (pg_attver=' "$zrzut" || true)"
  sed -i '/ALTER COLUMN .* SET (pg_attver=[0-9]*);$/d' "$zrzut"
  if grep -q 'pg_attver' "$zrzut"; then blad "w zrzucie zostało pg_attver w nieznanym miejscu"; fi
  { echo "SET session_replication_role = replica;"; cat "$zrzut"; echo "SET session_replication_role = origin;"; } |
    qq "$LOKALNA" -f -
  rm -f "$zrzut"
  log "Tabele aplikacji skopiowane."

  # 3. wyzwalacze na kontach i plikach, które wołają funkcje aplikacji (nie ma ich w zrzucie public)
  local ile=0
  while IFS= read -r d; do
    [ -n "$d" ] || continue
    q "$LOKALNA" "${d/CREATE TRIGGER/CREATE OR REPLACE TRIGGER}" >/dev/null; ile=$((ile+1))
  done < <(q "$ZRODLO" "set search_path = ''; select pg_get_triggerdef(t.oid) from pg_trigger t
             join pg_class c on c.oid=t.tgrelid join pg_namespace n on n.oid=c.relnamespace
             join pg_proc f on f.oid=t.tgfoid join pg_namespace fn on fn.oid=f.pronamespace
             where not t.tgisinternal and n.nspname in ('auth','storage') and fn.nspname = 'public'")
  log "Wyzwalacze na kontach/plikach: $ile"

  # 4. zasady dostępu do plików (storage.objects)
  q "$ZRODLO" "select string_agg(format('drop policy if exists %I on storage.objects; create policy %I on storage.objects as %s for %s to %s%s%s;',
       policyname, policyname, permissive, cmd,
       coalesce((select string_agg(quote_ident(r), ', ') from unnest(roles) r), 'public'),
       coalesce(' using (' || qual || ')', ''), coalesce(' with check (' || with_check || ')', '')), E'\n')
     from pg_policies where schemaname='storage' and tablename='objects'" | qq "$LOKALNA" -f -
  log "Zasady dostępu do plików: $(q "$LOKALNA" "select count(*) from pg_policies where schemaname='storage' and tablename='objects'")"

  kopiuj_pliki
}

# kodowanie ścieżki do adresu (każdy znak poza bezpiecznymi -> %XX), bez zewnętrznych programów
jq_esc() {
  local s; s=$(cat); local i c out=""
  LC_ALL=C
  for ((i=0; i<${#s}; i++)); do
    c=${s:i:1}
    case "$c" in [a-zA-Z0-9.~_/-]) out+="$c" ;; *) out+=$(printf '%%%02X' "'$c") ;; esac
  done
  printf '%s' "$out"
}

kopiuj_pliki() {
  # same pliki (pobierz z chmury, wgraj tutaj, przywróć właściciela); bez klucza — tylko lista, spróbujemy później
  if [ -z "$ZRODLO_URL" ] || [ -z "${ZRODLO_KLUCZ:-}" ]; then
    log "Pliki: brak ZRODLO_KLUCZ – skopiuję je, gdy klucz będzie w sejfie."; return 0
  fi
  local n=0 b nazwa o oi typ sciezka lista
  lista=$(psql "$ZRODLO" -X -q -v ON_ERROR_STOP=1 -At -F $'\t' -c "select bucket_id, name, coalesce(owner::text,''), coalesce(owner_id,''), coalesce(metadata->>'mimetype','') from storage.objects") \
    || blad "nie mogę odczytać listy plików z chmury"
  while IFS=$'\t' read -r b nazwa o oi typ; do
    [ -n "$b" ] || continue
    sciezka=$(printf '%s/%s' "$b" "$nazwa" | jq_esc)
    curl -fsS --max-time 120 -H "apikey: $ZRODLO_KLUCZ" -H "Authorization: Bearer $ZRODLO_KLUCZ" \
      "$ZRODLO_URL/storage/v1/object/$sciezka" -o /tmp/plik
    curl -fsS --max-time 120 -X POST -H "Authorization: Bearer $SERVICE_ROLE_KEY" -H "apikey: $SERVICE_ROLE_KEY" \
      -H "x-upsert: true" -H "Content-Type: ${typ:-application/octet-stream}" --data-binary @/tmp/plik \
      "$PLIKI/object/$sciezka" >/dev/null
    qq "$LOKALNA" -v b="$b" -v n="$nazwa" -v o="$o" -v oi="$oi" <<'SQL'
update storage.objects set owner = nullif(:'o','')::uuid, owner_id = nullif(:'oi','')
 where bucket_id = :'b' and name = :'n';
SQL
    n=$((n+1))
  done <<< "$lista"
  rm -f /tmp/plik
  log "Pliki skopiowane: $n"
  touch "$PLIKI_ZROBIONE"
}

z_repo() {
  log "Brak ZRODLO_DB_URL: zakładam pustą bazę z plików SQL w repo."
  local p
  for p in "$KOD"/0*.sql "$KOD"/sql/*.sql; do
    qq "$LOKALNA" -f "$p"; log "  ${p#$KOD/}"
  done
}

if [ -f "$ZNACZNIK" ]; then
  if [ -n "$ZRODLO" ] && [ ! -f "$PLIKI_ZROBIONE" ] && grep -q chmura "$ZNACZNIK"; then
    log "Baza już przeniesiona – dokładam tylko pliki."; kopiuj_pliki
  else
    log "Już zrobione wcześniej, nic nie robię."
  fi
  exit 0
fi
[ "$(q "$LOKALNA" "select count(*) from pg_tables where schemaname='public'")" = "0" ] ||
  blad "w bazie są już tabele aplikacji, a nie ma znacznika – nic nie nadpisuję."

if [ -n "$ZRODLO" ]; then z_chmury; echo chmura > "$ZNACZNIK.tmp"; else z_repo; echo repo > "$ZNACZNIK.tmp"; fi
q "$LOKALNA" "notify pgrst, 'reload schema'" >/dev/null
mv "$ZNACZNIK.tmp" "$ZNACZNIK"
log "Gotowe."
