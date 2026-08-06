#!/bin/sh
set -e

API_SRC=/var/www/html/api-template
API_DST=/var/www/html/api

# Sincroniza arquivos de CÓDIGO da imagem para o volume montado em api/.
# Preserva todos os arquivos .db existentes (bancos de dados dos usuários/admins).
# Isso garante que cada redeploy atualiza o código sem apagar dados.

# Garante que os diretórios do volume existem
find "$API_SRC" -type d | while read src_dir; do
    dst_dir="${API_DST}${src_dir#$API_SRC}"
    mkdir -p "$dst_dir"
done

# Copia apenas arquivos não-.db (PHP, JS, JSON, etc.)
find "$API_SRC" -type f ! -name "*.db" | while read src_file; do
    dst_file="${API_DST}${src_file#$API_SRC}"
    cp -f "$src_file" "$dst_file"
done

# Garante diretórios de dados obrigatórios
mkdir -p "$API_DST/db" /var/www/html/splashscreen /var/www/html/img/logo /var/www/html/img_custom \
         /var/www/html/uploads/alphax-m3u
chmod 775 /var/www/html/uploads /var/www/html/uploads/alphax-m3u || true

# Inicializa / migra esquema dos bancos de dados sem apagar dados existentes
php /var/www/html/scripts/init_db.php || true

chown -R www-data:www-data /var/www/html/api /var/www/html/splashscreen /var/www/html/img /var/www/html/img_custom /var/www/html/uploads || true

exec apache2-foreground
