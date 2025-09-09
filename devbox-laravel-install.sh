#!/bin/bash

# ==============================================================================
# Laravel Dev Box - Ambiente de Desenvolvimento Completo para Ubuntu
# Versão: 9.3 (Corrige a criação do utilizador de controlo do phpMyAdmin)
#
# Este script instala um ambiente completo com múltiplas versões do PHP,
# Redis opcional e fornece ferramentas para gerenciar o fluxo de trabalho.
# ==============================================================================

# --- Configurações Iniciais ---
set -euo pipefail

# --- Variáveis Globais e Cores ---
LOG_DIR="$HOME/logs"
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
NC='\033[0m'
NON_INTERACTIVE=false
INSTALL_REDIS=false
INSTALL_NODEJS=false
PHP_VERSIONS_TO_INSTALL=()
PROJECTS_DIR_INPUT=""

# --- Funções de Log ---
info() { echo -e "${YELLOW}➜ $1${NC}"; }
success() { echo -e "${GREEN}✔ $1${NC}"; }
error() { echo -e "${RED}✖ $1${NC}"; exit 1; }
warning() { echo -e "${RED}⚠️  $1${NC}"; }

# --- Funções do Script ---

# Exibe a ajuda sobre os parâmetros não interativos
show_help() {
    echo "Uso: sudo ./install_devbox.sh [OPÇÕES]"
    echo ""
    echo "Opções para execução não interativa:"
    echo "  -y, --yes               Executa o script sem pedir confirmação."
    echo "  --php=<versões>         Define a(s) versão(ões) do PHP (ex: '8.3' ou '8.3,8.2'). A primeira será a padrão."
    echo "  --db=<nome>             Define o banco de dados (mariadb, mysql, postgres)."
    echo "  --password=<senha>      Define a senha para o usuário root/postgres."
    echo "  --projects-dir=<caminho> Define o diretório de projetos (ex: /home/user/Projetos)."
    echo "  --redis                 Instala o Redis Server e a extensão PHP."
    echo "  --node                  Instala o NodeJS (versão LTS) via NodeSource."
    echo "  --help                  Mostra esta mensagem de ajuda."
    exit 0
}

# Processa argumentos da linha de comando para modo não interativo
parse_arguments() {
    for arg in "$@"; do
        case "$arg" in
            --help) show_help ;;
            --php=*)
                PHP_INPUT="${arg#*=}"
                IFS=',' read -r -a PHP_VERSIONS_TO_INSTALL <<< "$PHP_INPUT"
                PHP_VERSION=${PHP_VERSIONS_TO_INSTALL[0]}
                ;;
            --db=*)
                DB_CHOICE_NAME="${arg#*=}"
                if [[ "$DB_CHOICE_NAME" == "mariadb" ]]; then DB_CHOICE=1;
                elif [[ "$DB_CHOICE_NAME" == "mysql" ]]; then DB_CHOICE=2;
                elif [[ "$DB_CHOICE_NAME" == "postgres" ]]; then DB_CHOICE=3;
                else error "Valor inválido para --db. Use 'mariadb', 'mysql' ou 'postgres'."; fi
                ;;
            --password=*) DB_ROOT_PASS="${arg#*=}" ;;
            --projects-dir=*) PROJECTS_DIR_INPUT="${arg#*=}" ;;
            --redis) INSTALL_REDIS=true ;;
            --node) INSTALL_NODEJS=true ;;
            -y|--yes) NON_INTERACTIVE=true ;;
        esac
    done
}

# Mostra a introdução e pede confirmação para iniciar
show_intro_and_confirm() {
    clear
    echo "🚀 Iniciando instalação do Ambiente Laravel Dev Box v9.3"
    echo "--------------------------------------------------"
    echo "Este script instalará um ambiente de desenvolvimento completo com:"
    echo "  - Múltiplas versões do PHP, Nginx, Composer"
    echo "  - NodeJS (LTS) para compilação de assets (Opcional)"
    echo "  - MariaDB, MySQL ou PostgreSQL"
    echo "  - Redis (Opcional)"
    echo "  - Ferramentas: laravel-new, laravel-remove, laravel-list, laravel-php-switch"
    echo "--------------------------------------------------"
    
    if [ "$NON_INTERACTIVE" = true ]; then
        info "Executando em modo não interativo."
        return
    fi

    read -p "Deseja continuar com a instalação? (s/N): " -n 1 -r
    echo
    if [[ ! $REPLY =~ ^[Ss]$ ]]; then
        echo "❌ Instalação cancelada pelo usuário."
        exit 1
    fi
}

# Coleta as preferências do usuário
get_user_preferences() {
    USER_HOME=$(getent passwd "${SUDO_USER:-$(whoami)}" | cut -d: -f6)

    if [ "$NON_INTERACTIVE" = true ]; then
        if [ ${#PHP_VERSIONS_TO_INSTALL[@]} -eq 0 ]; then
            PHP_VERSIONS_TO_INSTALL=("8.3")
        fi
        PHP_VERSION=${PHP_VERSIONS_TO_INSTALL[0]}
        DB_CHOICE=${DB_CHOICE:-1}
        DB_ROOT_PASS=${DB_ROOT_PASS:-root}
        PROJECTS_DIR_INPUT=${PROJECTS_DIR_INPUT:-"$USER_HOME/Projetos"}
        info "Usando configurações do modo não interativo."
        return
    fi

    read -p "Qual(is) versão(ões) do PHP você deseja instalar? (ex: '8.3' ou '8.3,8.2') [Padrão: 8.3]: " PHP_INPUT
    PHP_INPUT=${PHP_INPUT:-8.3}
    IFS=',' read -r -a PHP_VERSIONS_TO_INSTALL <<< "$PHP_INPUT"
    PHP_VERSION=${PHP_VERSIONS_TO_INSTALL[0]}

    read -p "Qual banco de dados prefere? (1: MariaDB, 2: MySQL, 3: PostgreSQL) [Padrão: 1]: " DB_CHOICE
    DB_CHOICE=${DB_CHOICE:-1}

    read -sp "Digite uma senha para o usuário 'root'/'postgres' do banco de dados [Padrão: root]: " DB_ROOT_PASS
    echo
    DB_ROOT_PASS=${DB_ROOT_PASS:-root}
    
    read -p "Deseja instalar o Redis para cache/filas? (s/N): " -n 1 -r
    echo
    if [[ $REPLY =~ ^[Ss]$ ]]; then
        INSTALL_REDIS=true
    fi

    read -p "Deseja instalar o NodeJS (LTS) para compilação de assets? (s/N): " -n 1 -r
    echo
    if [[ $REPLY =~ ^[Ss]$ ]]; then
        INSTALL_NODEJS=true
    fi

    read -p "Qual é o caminho completo para a sua pasta de projetos? [Padrão: $USER_HOME/Projetos]: " PROJECTS_DIR_INPUT
    PROJECTS_DIR_INPUT=${PROJECTS_DIR_INPUT:-"$USER_HOME/Projetos"}
}

# Define variáveis de configuração
setup_variables() {
    USER_NAME=${SUDO_USER:-$(whoami)}
    USER_HOME=$(getent passwd "$USER_NAME" | cut -d: -f6)
    CONFIG_DIR="$USER_HOME/.config/devbox"
    PROJECTS_DIR="$PROJECTS_DIR_INPUT"
    SCRIPTS_DIR="$USER_HOME/.local/bin"
    BACKUP_DIR="$PROJECTS_DIR/Backups/DB"
    SERVER_IP=$(hostname -I | awk '{print $1}')

    if [ "$DB_CHOICE" = "1" ]; then
        DB_SERVER="mariadb-server" DB_CLIENT="mariadb-client" DB_NAME="MariaDB" DB_SERVICE_NAME="mariadb" DB_TYPE="mysql"
    elif [ "$DB_CHOICE" = "2" ]; then
        DB_SERVER="mysql-server" DB_CLIENT="mysql-client" DB_NAME="MySQL" DB_SERVICE_NAME="mysql" DB_TYPE="mysql"
    elif [ "$DB_CHOICE" = "3" ]; then
        DB_SERVER="postgresql postgresql-contrib" DB_CLIENT="postgresql-client" DB_NAME="PostgreSQL" DB_SERVICE_NAME="postgresql" DB_TYPE="pgsql"
    else
        error "Opção de banco de dados inválida."
    fi
}

# Salva a configuração para ser usada pelos scripts de ajuda
save_devbox_config() {
    info "Salvando configurações..."
    sudo -u "$USER_NAME" mkdir -p "$CONFIG_DIR"
    
    sudo -u "$USER_NAME" tee "$CONFIG_DIR/db.conf" > /dev/null << EOF
DB_CONNECTION=${DB_TYPE}
DB_USERNAME=${USER_NAME}
DB_PASSWORD=${DB_ROOT_PASS}
EOF

    sudo -u "$USER_NAME" tee "$CONFIG_DIR/paths.conf" > /dev/null << EOF
PROJECTS_DIR="${PROJECTS_DIR}"
EOF
    success "Configurações salvas em $CONFIG_DIR."
}

# Prepara o sistema
initial_system_setup() {
    info "Atualizando lista de pacotes..."
    apt-get -qq update

    info "Atualizando pacotes do sistema..."
    apt-get -qq upgrade -y
    success "Sistema atualizado."

    info "Verificando dependências para repositórios PPA..."
    if ! dpkg-query -W -f='${Status}' software-properties-common 2>/dev/null | grep -q "ok installed"; then
        info "Instalando software-properties-common..."
        apt-get -qq install -y software-properties-common
        success "software-properties-common instalado."
    else
        success "software-properties-common já está instalado."
    fi

    # Adiciona o PPA do PHP se não existir
    if ! grep -q -R "^deb .*ondrej/php" /etc/apt/sources.list.d/ 2>/dev/null; then
        info "Adicionando o repositório PPA para o PHP (ppa:ondrej/php)..."
        add-apt-repository -y ppa:ondrej/php > /dev/null
        success "Repositório PPA do PHP adicionado."
    else
        success "Repositório PPA do PHP (ppa:ondrej/php) já existe."
    fi
    
    if [ "$INSTALL_NODEJS" = true ]; then
        if [ ! -f /etc/apt/sources.list.d/nodesource.list ]; then
            info "Adicionando o repositório do NodeSource para NodeJS 20.x (LTS)..."
            if ! dpkg-query -W -f='${Status}' curl 2>/dev/null | grep -q "ok installed"; then
                apt-get -qq install -y curl
            fi
            curl -fsSL https://deb.nodesource.com/setup_20.x | sudo -E bash - > /dev/null
            success "Repositório do NodeSource adicionado."
        else
            success "Repositório do NodeSource para NodeJS já existe."
        fi
    fi
    
    apt-get -qq update

    info "Criando diretórios de trabalho..."
    sudo -u "$USER_NAME" mkdir -p "$PROJECTS_DIR" "$SCRIPTS_DIR" "$BACKUP_DIR" "$LOG_DIR" "$CONFIG_DIR"
    success "Diretórios criados."
}

# Instala todos os pacotes
install_packages() {
    info "Verificando dependências necessárias..."
    PACKAGES=(nginx composer git wget curl unzip libnss3-tools vim)
    PACKAGES+=($DB_SERVER $DB_CLIENT)

    if [ "$INSTALL_REDIS" = true ]; then
        PACKAGES+=("redis-server")
    fi

    if [ "$INSTALL_NODEJS" = true ]; then
        PACKAGES+=("nodejs" "build-essential")
    fi

    for version in "${PHP_VERSIONS_TO_INSTALL[@]}"; do
        PACKAGES+=(
            "php$version-fpm" "php$version-cli" "php$version-curl" "php$version-mbstring"
            "php$version-xml" "php$version-bcmath" "php$version-gd" "php$version-zip"
            "php$version-intl" "php$version-ctype" "php$version-fileinfo" "php$version-tokenizer"
        )
        if [ "$DB_CHOICE" = "3" ]; then PACKAGES+=("php$version-pgsql"); else PACKAGES+=("php$version-mysql"); fi
        if [ "$INSTALL_REDIS" = true ]; then PACKAGES+=("php$version-redis"); fi
    done

    if [ "$DB_CHOICE" = "3" ]; then PACKAGES+=("apache2"); fi

    packages_to_install=()
    for pkg in "${PACKAGES[@]}"; do
        if ! dpkg-query -W -f='${Status}' "$pkg" 2>/dev/null | grep -q "ok installed"; then
            packages_to_install+=("$pkg")
        fi
    done

    if [ ${#packages_to_install[@]} -gt 0 ]; then
        info "Instalando dependências faltantes com apt-get..."
        apt-get -qq install -y "${packages_to_install[@]}"
        success "Dependências necessárias instaladas."
    else
        success "Todas as dependências principais já estão instaladas."
    fi
}

# Configura o PHP-FPM para ser executado como o utilizador atual
configure_php_fpm() {
    info "Configurando o PHP-FPM para ser executado como '$USER_NAME'..."
    for version in "${PHP_VERSIONS_TO_INSTALL[@]}"; do
        sed -i "s#^user = .*#user = $USER_NAME#g" /etc/php/"$version"/fpm/pool.d/www.conf
        sed -i "s#^group = .*#group = $USER_NAME#g" /etc/php/"$version"/fpm/pool.d/www.conf
        sed -i "s#^;*listen.owner = .*#listen.owner = $USER_NAME#g" /etc/php/"$version"/fpm/pool.d/www.conf
        sed -i "s#^;*listen.group = .*#listen.group = www-data#g" /etc/php/"$version"/fpm/pool.d/www.conf
        sed -i "s#^;*listen.mode = .*#listen.mode = 0660#g" /etc/php/"$version"/fpm/pool.d/www.conf
    done
    success "PHP-FPM configurado."
}

# Configura o banco de dados
configure_database() {
    info "Configurando o $DB_NAME..."
    if [ "$DB_CHOICE" = "3" ]; then
        sudo -u postgres psql -c "ALTER USER postgres WITH PASSWORD '$DB_ROOT_PASS';"
        if ! sudo -u postgres psql -tAc "SELECT 1 FROM pg_roles WHERE rolname='$USER_NAME'" | grep -q 1; then
            sudo -u postgres psql -c "CREATE USER \"$USER_NAME\" WITH PASSWORD '$DB_ROOT_PASS' CREATEDB;"
        fi
    else
        sudo mysql --user=root <<_EOF_
ALTER USER 'root'@'localhost' IDENTIFIED BY '${DB_ROOT_PASS}';
DELETE FROM mysql.user WHERE User='';
DROP DATABASE IF EXISTS test;
CREATE USER IF NOT EXISTS '${USER_NAME}'@'localhost' IDENTIFIED BY '${DB_ROOT_PASS}';
GRANT ALL PRIVILEGES ON *.* TO '${USER_NAME}'@'localhost' WITH GRANT OPTION;
FLUSH PRIVILEGES;
_EOF_
    fi
    success "$DB_NAME configurado e protegido."
}

# Instala os scripts de ajuda
install_helper_scripts() {
    info "Instalando scripts de ajuda em $SCRIPTS_DIR..."
    # Script laravel-new
    sudo -u "$USER_NAME" tee "$SCRIPTS_DIR/laravel-new" > /dev/null << 'EOF'
#!/bin/bash
PROJECT_NAME=$1
if [ -z "$PROJECT_NAME" ]; then echo "❌ Uso: laravel-new <nome-do-projeto>"; exit 1; fi

USER_NAME=$(whoami)
USER_HOME=$(getent passwd "$USER_NAME" | cut -d: -f6)
DB_CONFIG_FILE="$USER_HOME/.config/devbox/db.conf"
PATHS_CONFIG_FILE="$USER_HOME/.config/devbox/paths.conf"

if [ ! -f "$DB_CONFIG_FILE" ] || [ ! -f "$PATHS_CONFIG_FILE" ]; then
    echo "❌ Ficheiros de configuração não encontrados. Execute o script de instalação." >&2
    exit 1
fi

source "$DB_CONFIG_FILE"
source "$PATHS_CONFIG_FILE"

PROJECT_DIR="$PROJECTS_DIR/$PROJECT_NAME"
DOMAIN="$PROJECT_NAME.test"

if [ -d "$PROJECT_DIR" ]; then echo "❌ O projeto '$PROJECT_NAME' já existe."; exit 1; fi

echo "🚀 Criando projeto Laravel '$PROJECT_NAME'..."
mkdir -p "$PROJECTS_DIR"
cd "$PROJECTS_DIR"
composer create-project laravel/laravel "$PROJECT_NAME" --quiet

echo "⚙️  Configurando a base de dados..."
DB_NAME=$(echo "$PROJECT_NAME" | sed 's/[^a-zA-Z0-9_]//g')
if [ "$DB_CONNECTION" == "pgsql" ]; then
    export PGPASSWORD=$DB_PASSWORD
    createdb -U "$DB_USERNAME" "$DB_NAME"
    unset PGPASSWORD
else
    mysql --user="$DB_USERNAME" --password="$DB_PASSWORD" -e "CREATE DATABASE IF NOT EXISTS \`$DB_NAME\` CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;"
fi

echo "📝 Atualizando ficheiro .env..."
cd "$PROJECT_DIR"
cp .env.example .env

if [ "$DB_CONNECTION" == "pgsql" ]; then DB_PORT=5432; else DB_PORT=3306; fi

awk -v conn="$DB_CONNECTION" \
    -v host="127.0.0.1" \
    -v port="$DB_PORT" \
    -v db="$DB_NAME" \
    -v user="$DB_USERNAME" \
    -v pass="$DB_PASSWORD" \
'
BEGIN {OFS="="}
/^(#\s*)?DB_CONNECTION=/    {print "DB_CONNECTION", conn; next}
/^(#\s*)?DB_HOST=/          {print "DB_HOST", host; next}
/^(#\s*)?DB_PORT=/          {print "DB_PORT", port; next}
/^(#\s*)?DB_DATABASE=/      {print "DB_DATABASE", db; next}
/^(#\s*)?DB_USERNAME=/      {print "DB_USERNAME", user; next}
/^(#\s*)?DB_PASSWORD=/      {print "DB_PASSWORD", "\"" pass "\""; next}
{print}
' .env.example > .env

rm -f database/database.sqlite

echo "⚙️  Configurando Nginx..."
NGINX_CONF="/etc/nginx/sites-available/$PROJECT_NAME"
PHP_FPM_SOCK_PATH="/run/php/php$(php -r 'echo PHP_MAJOR_VERSION.".".PHP_MINOR_VERSION;')-fpm.sock"
sudo tee "$NGINX_CONF" > /dev/null << EOFF
server { listen 80; server_name $DOMAIN; root $PROJECT_DIR/public; index index.php; charset utf-8;
location / { try_files \$uri \$uri/ /index.php?\$query_string; }
location ~ \.php\$ { include snippets/fastcgi-php.conf; fastcgi_pass unix:$PHP_FPM_SOCK_PATH; }}
EOFF

sudo ln -sf "$NGINX_CONF" /etc/nginx/sites-enabled/
grep -q "$DOMAIN" /etc/hosts || echo "127.0.0.1    $DOMAIN" | sudo tee -a /etc/hosts > /dev/null

echo "🔒 Gerando certificado HTTPS..."
mkcert "$DOMAIN"
sudo sed -i "s|listen 80;|listen 80;\\n    listen 443 ssl;\\n    ssl_certificate $PWD/$DOMAIN.pem;\\n    ssl_certificate_key $PWD/$DOMAIN-key.pem;|" "$NGINX_CONF"

sudo nginx -t && sudo systemctl reload nginx
php artisan key:generate --quiet

echo ""
echo "✅ Projeto '$PROJECT_NAME' criado com sucesso!"
echo "   Acesse: https://$DOMAIN"
echo ""
echo "   PRÓXIMOS PASSOS:"
echo "   1. Acesse o diretório do projeto:"
echo "      cd \"$PROJECT_DIR\""
echo "   2. Execute as migrações da base de dados:"
echo "      php artisan migrate"
echo "   3. Abra no seu editor de código:"
echo "      code . (ou phpstorm .)"

EOF
    # Script laravel-remove
    sudo -u "$USER_NAME" tee "$SCRIPTS_DIR/laravel-remove" > /dev/null << 'EOF'
#!/bin/bash
PROJECT_NAME=$1
if [ -z "$PROJECT_NAME" ]; then echo "❌ Uso: laravel-remove <nome>"; exit 1; fi

USER_NAME=$(whoami)
USER_HOME=$(getent passwd "$USER_NAME" | cut -d: -f6)
PATHS_CONFIG_FILE="$USER_HOME/.config/devbox/paths.conf"
if [ -f "$PATHS_CONFIG_FILE" ]; then source "$PATHS_CONFIG_FILE"; else PROJECTS_DIR="$USER_HOME/Projetos"; fi

PROJECT_DIR="$PROJECTS_DIR/$PROJECT_NAME"
DOMAIN="$PROJECT_NAME.test"
echo "🔥 Removendo o projeto: $PROJECT_NAME..."; sudo rm -f "/etc/nginx/sites-enabled/$PROJECT_NAME"
sudo rm -f "/etc/nginx/sites-available/$PROJECT_NAME"; sudo sed -i "/$DOMAIN/d" /etc/hosts
sudo nginx -t && sudo systemctl reload nginx; echo "✅ Configurações de Nginx e hosts removidas."
read -p "Deseja APAGAR os arquivos em '$PROJECT_DIR'? (s/N): " -n 1 -r; echo
if [[ $REPLY =~ ^[Ss]$ ]]; then sudo rm -rf "$PROJECT_DIR"; echo "🗑️  Arquivos apagados."; fi
EOF
    # Script laravel-list
    sudo -u "$USER_NAME" tee "$SCRIPTS_DIR/laravel-list" > /dev/null << 'EOF'
#!/bin/bash
USER_NAME=$(whoami)
USER_HOME=$(getent passwd "$USER_NAME" | cut -d: -f6)
PATHS_CONFIG_FILE="$USER_HOME/.config/devbox/paths.conf"
if [ -f "$PATHS_CONFIG_FILE" ]; then source "$PATHS_CONFIG_FILE"; else PROJECTS_DIR="$USER_HOME/Projetos"; fi

echo "📁 Projetos Laravel em '$PROJECTS_DIR':"
for dir in "$PROJECTS_DIR"/*/; do
    if [ -d "$dir" ] && [ -f "${dir}artisan" ]; then echo "✅ $(basename "$dir") → https://$(basename "$dir").test"; fi
done
EOF
    # Script laravel-php-switch
    sudo -u "$USER_NAME" tee "$SCRIPTS_DIR/laravel-php-switch" > /dev/null << 'EOF'
#!/bin/bash
NEW_VERSION=$1;
if [ -z "$NEW_VERSION" ]; then
    echo "❌ Uso: laravel-php-switch <versão>"; echo "Versões disponíveis:";
    ls /usr/bin/php* | grep -oP 'php[0-9]\.[0-9]+' | sed 's/php//' | sort -u; exit 1;
fi
echo "🔄 Alternando para PHP $NEW_VERSION...";
sudo update-alternatives --set php /usr/bin/php${NEW_VERSION}
echo "🔧 Atualizando configurações do Nginx...";
sudo find /etc/nginx/sites-available/ -type f -exec sed -i "s/php[0-9]\\.[0-9]-fpm\\.sock/php\${NEW_VERSION}-fpm.sock/g" {} +
echo "🔄 Reiniciando serviços...";
sudo ls /lib/systemd/system/php*-fpm.service | xargs -n 1 basename | sed 's/ph\p//' | sed 's/-fpm\.service//' | xargs -I {} sudo systemctl stop php{}-fpm.service
sudo systemctl start php${NEW_VERSION}-fpm.service; sudo systemctl reload nginx
php -v; echo "✅ Ambiente alterado para usar PHP $NEW_VERSION."
EOF
    sudo chmod +x "$SCRIPTS_DIR"/laravel-*
    success "Scripts de ajuda instalados."
}

# Configura o shell do usuário
configure_shell() {
    RC_FILE="$USER_HOME/.bashrc"
    if [[ "$(getent passwd "$USER_NAME" | cut -d: -f7)" == *"zsh"* ]]; then RC_FILE="$USER_HOME/.zshrc"; fi
    info "Configurando PATH para o shell (em $RC_FILE)..."
    grep -q 'Laravel Dev Box PATH' "$RC_FILE" || printf '\n# Laravel Dev Box PATH\nexport PATH="%s/.local/bin:%s"\n' "$USER_HOME" "$PATH" | sudo -u "$USER_NAME" tee -a "$RC_FILE" > /dev/null
    success "Configurações de shell adicionadas."
}

# Configura o pgAdmin4 de forma não interativa
configure_pgadmin() {
    PGADMIN_EMAIL="admin@example.com"
    info "Configurando o pgAdmin4..."
    printf '%s\n%s\n%s\ny\n' "$PGADMIN_EMAIL" "$DB_ROOT_PASS" "$DB_ROOT_PASS" | sudo /usr/pgadmin4/bin/setup-web.sh --yes > /dev/null 2>&1
    sudo systemctl restart apache2
    success "pgAdmin4 configurado."
}

# Instala ferramentas adicionais
install_additional_tools() {
    if [ "$DB_CHOICE" = "3" ]; then
        info "Instalando pgAdmin4 para PostgreSQL..."
        curl -fsS https://www.pgadmin.org/static/packages_pgadmin_org.pub | gpg --dearmor -o /usr/share/keyrings/packages-pgadmin-org.gpg
        sh -c 'echo "deb [signed-by=/usr/share/keyrings/packages-pgadmin-org.gpg] https://ftp.postgresql.org/pub/pgadmin/pgadmin4/apt/$(lsb_release -cs) pgadmin4 main" > /etc/apt/sources.list.d/pgadmin4.list'
        apt-get -qq update; apt-get -qq install -y pgadmin4-web; configure_pgadmin
    else
        info "Instalando e configurando o phpMyAdmin..."
        rm -f phpmyadmin.zip
        rm -rf /usr/share/phpmyadmin /usr/share/phpMyAdmin-*-all-languages
        wget -qO phpmyadmin.zip https://files.phpmyadmin.net/phpMyAdmin/5.2.2/phpMyAdmin-5.2.2-all-languages.zip
        unzip -q phpmyadmin.zip -d /usr/share; mv /usr/share/phpMyAdmin-5.2.2-all-languages /usr/share/phpmyadmin; rm phpmyadmin.zip
        BLOWFISH_SECRET=$(openssl rand -hex 16)
        cp /usr/share/phpmyadmin/config.sample.inc.php /usr/share/phpmyadmin/config.inc.php
        sed -i "s#\['blowfish_secret'\] = ''#\['blowfish_secret'\] = '$BLOWFISH_SECRET'#" /usr/share/phpmyadmin/config.inc.php
        mkdir -p /usr/share/phpmyadmin/tmp
        chown -R "$USER_NAME":"$USER_NAME" /usr/share/phpmyadmin/tmp
        PMA_PASS=$(openssl rand -hex 16)
        mysql -u root -p"${DB_ROOT_PASS}" <<_EOF_
CREATE USER IF NOT EXISTS 'pma'@'localhost';
ALTER USER 'pma'@'localhost' IDENTIFIED BY '${PMA_PASS}';
CREATE DATABASE IF NOT EXISTS phpmyadmin;
GRANT ALL PRIVILEGES ON phpmyadmin.* TO 'pma'@'localhost';
FLUSH PRIVILEGES;
_EOF_
        mysql -u root -p"${DB_ROOT_PASS}" phpmyadmin < /usr/share/phpmyadmin/sql/create_tables.sql
        tee -a "/usr/share/phpmyadmin/config.inc.php" > /dev/null << EOFF
\$cfg['TempDir'] = '/usr/share/phpmyadmin/tmp';
\$cfg['Servers'][\$i]['controluser'] = 'pma';
\$cfg['Servers'][\$i]['controlpass'] = '${PMA_PASS}';
\$cfg['Servers'][\$i]['pmadb'] = 'phpmyadmin';
\$cfg['Servers'][\$i]['bookmarktable'] = 'pma__bookmark';
\$cfg['Servers'][\$i]['relation'] = 'pma__relation';
\$cfg['Servers'][\$i]['table_info'] = 'pma__table_info';
\$cfg['Servers'][\$i]['table_coords'] = 'pma__table_coords';
\$cfg['Servers'][\$i]['pdf_pages'] = 'pma__pdf_pages';
\$cfg['Servers'][\$i]['column_info'] = 'pma__column_info';
\$cfg['Servers'][\$i]['history'] = 'pma__history';
\$cfg['Servers'][\$i]['table_uiprefs'] = 'pma__table_uiprefs';
\$cfg['Servers'][\$i]['tracking'] = 'pma__tracking';
\$cfg['Servers'][\$i]['userconfig'] = 'pma__userconfig';
\$cfg['Servers'][\$i]['recent'] = 'pma__recent';
\$cfg['Servers'][\$i]['favorite'] = 'pma__favorite';
\$cfg['Servers'][\$i]['users'] = 'pma__users';
\$cfg['Servers'][\$i]['usergroups'] = 'pma__usergroups';
\$cfg['Servers'][\$i]['navigationhiding'] = 'pma__navigationhiding';
\$cfg['Servers'][\$i]['savedsearches'] = 'pma__savedsearches';
\$cfg['Servers'][\$i]['central_columns'] = 'pma__central_columns';
\$cfg['Servers'][\$i]['designer_settings'] = 'pma__designer_settings';
\$cfg['Servers'][\$i]['export_templates'] = 'pma__export_templates';
EOFF
        tee "/etc/nginx/sites-available/phpmyadmin" > /dev/null << EOF
server { listen 80; server_name pma.test; root /usr/share/phpmyadmin; index index.php;
location ~ \.php$ { include snippets/fastcgi-php.conf; fastcgi_pass unix:/run/php/php${PHP_VERSION}-fpm.sock; }}
EOF
        ln -sf /etc/nginx/sites-available/phpmyadmin /etc/nginx/sites-enabled/
        grep -q "pma.test" /etc/hosts || echo "127.0.0.1    pma.test" | tee -a /etc/hosts > /dev/null
        success "phpMyAdmin instalado em http://pma.test"
    fi

    info "Instalando Dashboard, mkcert e Mailpit..."
    sudo -u "$USER_NAME" mkdir -p "$PROJECTS_DIR/_dashboard/public"
    DASHBOARD_PHP_CONTENT="<?php \$userHome = posix_getpwuid(posix_getuid())['dir']; \$pathsConfigFile = \$userHome . '/.config/devbox/paths.conf'; \$projectsDir = \$userHome . '/Projetos'; if (file_exists(\$pathsConfigFile)) { \$config = parse_ini_file(\$pathsConfigFile); if (isset(\$config['PROJECTS_DIR'])) { \$projectsDir = \$config['PROJECTS_DIR']; } } \$projects = []; if (is_dir(\$projectsDir)) { foreach (scandir(\$projectsDir) as \$item) { \$path = \$projectsDir . '/' . \$item; if (\$item[0] !== '.' && is_dir(\$path) && file_exists(\$path . '/artisan')) { \$projects[] = ['name' => \$item, 'url' => \"https://{\$item}.test\"]; } } } ?>"
    sudo -u "$USER_NAME" tee "$PROJECTS_DIR/_dashboard/public/index.php" > /dev/null <<< "${DASHBOARD_PHP_CONTENT}"'<!DOCTYPE html><html lang="pt-br"><head><meta charset="UTF-8"><meta name="viewport" content="width=device-width, initial-scale=1.0"><title>Dashboard</title><style>body{font-family:-apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,Helvetica,Arial,sans-serif;background:#f8f9fa;color:#343a40;max-width:800px;margin:2rem auto;padding:2rem;border-radius:.5rem;box-shadow:0 0 10px rgba(0,0,0,.05)}h1{color:#0d6efd}ul{list-style:none;padding:0}li{background:white;border:1px solid #dee2e6;padding:1rem;margin-bottom:1rem;border-radius:.3rem;display:flex;justify-content:space-between;align-items:center}a{text-decoration:none;font-weight:bold;color:#0d6efd}a:hover{text-decoration:underline}</style></head><body><h1>🚀 Projetos Laravel</h1><ul><?php if(empty($projects)):?><li>Nenhum projeto encontrado. Use <code>laravel-new</code> para criar um.</li><?php else: foreach($projects as $p):?><li><a href="<?=$p["url"]?>" target="_blank"><?=$p["name"]?></a><span><?=$p["url"]?></span></li><?php endforeach; endif;?></ul></body></html>'
    
    tee "/etc/nginx/sites-available/_dashboard" > /dev/null << EOF
server { listen 80; server_name projetos.test; root $PROJECTS_DIR/_dashboard/public; index index.php;
location ~ \.php$ { include snippets/fastcgi-php.conf; fastcgi_pass unix:/run/php/php${PHP_VERSION}-fpm.sock; }}
EOF
    ln -sf /etc/nginx/sites-available/_dashboard /etc/nginx/sites-enabled/; grep -q "projetos.test" /etc/hosts || echo "127.0.0.1    projetos.test" | tee -a /etc/hosts > /dev/null
    wget -qO mkcert https://github.com/FiloSottile/mkcert/releases/download/v1.4.4/mkcert-v1.4.4-linux-amd64
    chmod +x mkcert && mv mkcert /usr/local/bin/; sudo -u "$USER_NAME" mkcert -install
    
    info "Instalando Mailpit..."
    if systemctl is-active --quiet mailpit; then
        systemctl stop mailpit
    fi
    bash <(curl -sL https://raw.githubusercontent.com/axllent/mailpit/develop/install.sh) > /dev/null
    tee "/etc/systemd/system/mailpit.service" > /dev/null << 'EOF'
[Unit]
Description=Mailpit
After=network.target

[Service]
ExecStart=/usr/local/bin/mailpit
Restart=on-failure
RestartSec=5s

[Install]
WantedBy=multi-user.target
EOF
    systemctl enable mailpit > /dev/null && systemctl start mailpit
    success "Mailpit instalado."
}

# Configura os backups
setup_backups() {
    info "Configurando script de backup e agendamento (cron)..."
    if [ "$DB_CHOICE" = "3" ]; then
        sudo -u "$USER_NAME" tee "$SCRIPTS_DIR/db-backup" > /dev/null << EOF
#!/bin/bash
export PGPASSWORD='${DB_ROOT_PASS}'; BACKUP_DIR="$BACKUP_DIR"; DATE=\$(date +"%Y-%m-%d_%H-%M")
mkdir -p "\$BACKUP_DIR"
databases=\$(psql -U postgres -l -t | cut -d'|' -f1 | sed -e 's/ //g' -e '/^$/d' | grep -Ev 'template[01]|postgres')
for db in \$databases; do pg_dump -U postgres "\$db" | gzip > "\$BACKUP_DIR/\${db}_\$DATE.sql.gz"; done
unset PGPASSWORD; find "\$BACKUP_DIR" -name "*.sql.gz" -mtime +7 -delete
EOF
    else
        sudo -u "$USER_NAME" tee "$SCRIPTS_DIR/db-backup" > /dev/null << EOF
#!/bin/bash
BACKUP_DIR="$BACKUP_DIR"; DATE=\$(date +"%Y-%m-%d_%H-%M"); mkdir -p "\$BACKUP_DIR"
databases=\$(mysql -u root -p'${DB_ROOT_PASS}' -e "SHOW DATABASES;" | grep -Ev "(Database|information_schema|performance_schema|mysql|sys)")
for db in \$databases; do mysqldump -u root -p'${DB_ROOT_PASS}' "\$db" | gzip > "\$BACKUP_DIR/\${db}_\$DATE.sql.gz"; done
find "\$BACKUP_DIR" -name "*.sql.gz" -mtime +7 -delete
EOF
    fi
    sudo -u "$USER_NAME" chmod +x "$SCRIPTS_DIR/db-backup"
    (crontab -l -u "$USER_NAME" 2>/dev/null; echo "0 2 * * * $SCRIPTS_DIR/db-backup >> $LOG_DIR/db-backup.log 2>&1") | crontab -u "$USER_NAME" -
    success "Script de backup configurado."
}

# Finaliza a instalação
finalize_installation() {
    info "Definindo PHP $PHP_VERSION como padrão..."
    sudo update-alternatives --set php /usr/bin/php${PHP_VERSION}
    info "Habilitando e reiniciando serviços..."
    systemctl enable nginx "$DB_SERVICE_NAME" > /dev/null
    for version in "${PHP_VERSIONS_TO_INSTALL[@]}"; do systemctl enable php${version}-fpm > /dev/null; done
    systemctl restart nginx "$DB_SERVICE_NAME"
    for version in "${PHP_VERSIONS_TO_INSTALL[@]}"; do systemctl restart php${version}-fpm; done
    
    if [ "$INSTALL_REDIS" = true ]; then
        systemctl enable redis-server > /dev/null
        systemctl restart redis-server
    fi
    
    success "Serviços reiniciados."

    RC_FILE="$USER_HOME/.bashrc" && [[ "$(getent passwd "$USER_NAME" | cut -d: -f7)" == *"zsh"* ]] && RC_FILE="$USER_HOME/.zshrc"
    echo
    echo "========================================================================"
    success "🎉 AMBIENTE LARAVEL DEV BOX COMPLETO E PRONTO PARA USO!"
    echo "========================================================================"
    info "Para começar, abra um NOVO terminal ou execute: source $RC_FILE"
    echo ""
    info "📌 URLs Úteis:"
    echo "  - Dashboard de Projetos..: http://projetos.test"
    if [ "$DB_CHOICE" = "3" ]; then
        echo "  - pgAdmin4...............: http://$SERVER_IP/pgadmin4 (Email: admin@example.com, Senha: ${DB_ROOT_PASS})"
    else
        echo "  - phpMyAdmin.............: http://pma.test (usuário: root, senha: ${DB_ROOT_PASS})"
    fi
    echo "  - Mailpit (E-mails)......: http://localhost:8025"
    if [ "$INSTALL_REDIS" = true ]; then
        echo "  - Redis..................: Ativo e pronto para uso (localhost:6379)"
    fi
    if [ "$INSTALL_NODEJS" = true ]; then
        echo "  - NodeJS.................: Instalado (\`node -v\` e \`npm -v\`)"
    fi
    echo ""
    info "📌 Comandos Disponíveis:"
    echo "  - laravel-new, laravel-remove, laravel-list, db-backup"
    echo "  - laravel-php-switch <versao>: Alterna a versão do PHP (ex: 8.2)."
    echo ""
    info "Log da instalação: $LOG_DIR/install_laravel_devbox.log"
    echo "========================================================================"
}

# --- Função Principal (Main) ---
main() {
    if [ "$(id -u)" -ne "0" ]; then error "Este script precisa ser executado como root (sudo)."; fi

    local log_user=${SUDO_USER:-$(whoami)}
    local log_home=$(getent passwd "$log_user" | cut -d: -f6)
    LOG_DIR="$log_home/logs"
    mkdir -p "$LOG_DIR"
    chown "$log_user":"$log_user" "$LOG_DIR"

    exec > >(tee -a "$LOG_DIR/install_laravel_devbox.log") 2>&1

    parse_arguments "$@"
    show_intro_and_confirm
    get_user_preferences
    setup_variables
    save_devbox_config
    initial_system_setup
    install_packages
    configure_php_fpm
    configure_database
    install_helper_scripts
    configure_shell
    install_additional_tools
    setup_backups
    finalize_installation
}

# --- Ponto de Entrada do Script ---
main "$@"

