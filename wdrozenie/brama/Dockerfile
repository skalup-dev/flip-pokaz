# Brama Flipa: strona aplikacji + jedno wejście do logowania, tabel i plików
FROM nginx:1.27-alpine
COPY wdrozenie/brama/nginx.conf /etc/nginx/conf.d/default.conf
COPY prawdziwa/ /srv/strona/prawdziwa/
COPY prawdziwa/kod/maile/ /srv/maile/
RUN rm -rf /srv/strona/prawdziwa/kod
