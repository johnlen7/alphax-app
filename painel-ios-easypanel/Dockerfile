FROM php:8.2-apache

RUN a2enmod rewrite headers

WORKDIR /var/www/html

COPY --chown=www-data:www-data . /var/www/html/

# Guarda cópia dos arquivos de código da api/ para uso pelo entrypoint.
# O volume painel_api será montado sobre api/ em runtime, então o entrypoint
# copia os arquivos PHP do template para o volume, preservando os .db existentes.
RUN cp -r /var/www/html/api /var/www/html/api-template \
    && chmod +x /var/www/html/docker-entrypoint.sh \
    && mkdir -p /var/www/html/splashscreen /var/www/html/img/logo /var/www/html/uploads/alphax-m3u

EXPOSE 80

ENTRYPOINT ["/var/www/html/docker-entrypoint.sh"]
