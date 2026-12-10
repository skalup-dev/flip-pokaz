# Flip na serwerze SkalUp

Ten folder wgrywa automat wdrożeń (repo `skalup-dev/serwer`, wpis `flip` w `aplikacje.json`).

- gałąź `test` → https://test-flip.skalup.pl
- gałąź `main` → https://flip.skalup.pl (tylko po „okej” Pati)
- sprawdzenie: `/zdrowie`

## Co działa w środku

| usługa | co robi | dane |
|---|---|---|
| `klucze` | przy pierwszym starcie robi hasło bazy i klucze (raz, potem tylko je czyta) – `narzedzia/klucze.js` | `${DANE}/klucze` |
| `baza` | PostgreSQL | `${DANE}/baza` |
| `logowanie` | konta, hasła, maile (GoTrue) | w bazie |
| `rest` | tabele i funkcje dla aplikacji (PostgREST) | w bazie |
| `pliki` | zdjęcia i PDF (storage-api) | `${DANE}/pliki` |
| `migracja` | (`narzedzia/migracja.sh`) raz: kopiuje wszystko z Supabase w chmurze (albo zakłada pustą bazę z `prawdziwa/kod`) | znacznik `${DANE}/migracja_zrobiona` |
| `brama` | strona `prawdziwa/` + `/auth/v1`, `/rest/v1`, `/storage/v1` | – |

Strona dostaje swój `config.js` z serwera (adres i klucz publiczny tego serwera).
Plik `prawdziwa/config.js` w repo zostaje bez zmian (dla wersji w chmurze).

## SEKRETY (plik na serwerze, nigdy w repo)

`/etc/skalup/sekrety/flip-test.env` i `/etc/skalup/sekrety/flip-main.env`:

```
SMTP_PASS=<klucz API Resend dla Flipa>
ZRODLO_DB_URL=<adres bazy Supabase w chmurze, „Session pooler”>
ZRODLO_URL=https://asgelfrgvaeiwckgfdev.supabase.co
ZRODLO_KLUCZ=<klucz sekretny Supabase w chmurze (sb_secret_…)>
```

- Bez `SMTP_PASS` maile są wyłączone, a nowe konta potwierdzają się same (tylko do pierwszych testów).
- Bez `ZRODLO_DB_URL` baza startuje pusta (z plików SQL w repo).
- `ZRODLO_*` potrzebne tylko przy pierwszym starcie; potem można je usunąć z pliku.

## Ważne

- Hasła kont przechodzą z chmury bez zmian, więc wszyscy logują się jak dotąd (trzeba się tylko zalogować jeszcze raz).
- Migracja nic nie kasuje w chmurze, tylko czyta.
- Gdy w bazie na serwerze są już tabele, a nie ma znacznika, migracja zatrzymuje się i niczego nie nadpisuje.

## Sprawdzone u Claude (10.12.2026, na kopii)

Zdrowie, strona, zakładanie konta, logowanie, mieszkanie + terminy (wyzwalacz), funkcje bazy,
wgranie/pobranie zdjęcia, podpisany link, blokada cudzych plików i mieszkań, kopia z innej bazy
(konta ze starym hasłem, dane, pliki, wyzwalacz nowego konta), ponowny start bez zmian.
Do sprawdzenia na serwerze testowym: maile (Resend) i kopia z prawdziwej chmury.
