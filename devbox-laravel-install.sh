#!/bin/bash

# ==============================================================================
# Laravel Dev Box - Ambiente de Desenvolvimento Completo para Ubuntu
# Versão: 11.4 (Registro de artefatos e hardening básico)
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
INSTALL_MAILPIT=false
PHP_VERSIONS_TO_INSTALL=()
PROJECTS_DIR_INPUT=""
MANIFEST_FILE=""
PACKAGES_INSTALLED_BY_SCRIPT=()
RAW_CODENAME=$(grep '^VERSION_CODENAME=' /etc/os-release | cut -d'=' -f2 | tr -d '"')
RAW_ID=$(grep '^VERSION_ID=' /etc/os-release | cut -d'=' -f2 | tr -d '"')
readonly VERSION_CODENAME=${RAW_CODENAME:-"unknown"}
readonly VERSION_ID=${RAW_ID:-"0.0"}
readonly PHPMYADMIN_VERSION="5.2.2"
readonly HOSTS_MANAGED_TAG="# devbox-managed"

# --- Funções de Log ---
info() { echo -e "${YELLOW}➜ $1${NC}"; }
success() { echo -e "${GREEN}✔ $1${NC}"; }
error() { echo -e "${RED}✖ $1${NC}"; exit 1; }
warning() { echo -e "${RED}⚠️  $1${NC}"; }

# --- Registro de artefatos instalados ---
init_manifest() {
    MANIFEST_FILE="$CONFIG_DIR/install.manifest"
    sudo -u "$USER_NAME" tee "$MANIFEST_FILE" > /dev/null << EOF
# Laravel Dev Box install manifest
# format: TYPE|VALUE
EOF
}

manifest_add() {
    local entry_type="$1"
    local entry_value="$2"
    [ -n "$entry_value" ] || return 0
    sudo -u "$USER_NAME" tee -a "$MANIFEST_FILE" > /dev/null <<< "${entry_type}|${entry_value}"
}

ensure_host_entry() {
    local domain="$1"
    local managed_line="127.0.0.1    ${domain} ${HOSTS_MANAGED_TAG}"
    if grep -Eq "^[[:space:]]*127\\.0\\.0\\.1[[:space:]]+${domain}([[:space:]]|$)" /etc/hosts; then
        return 0
    fi
    echo "$managed_line" | tee -a /etc/hosts > /dev/null
}

download_and_verify_sha256() {
    local download_url="$1"
    local destination_path="$2"
    local checksums_urls_csv="$3"
    local artifact_name="$4"
    local checksum_required="${5:-true}"

    local checksums_file
    local checksums_url
    local expected_sha
    local actual_sha

    checksums_file="$(mktemp)"
    wget -qO "$destination_path" "$download_url"

    expected_sha=""
    IFS=',' read -r -a CHECKSUM_URLS <<< "$checksums_urls_csv"
    for checksums_url in "${CHECKSUM_URLS[@]}"; do
        if curl -fsSL "$checksums_url" -o "$checksums_file" 2>/dev/null; then
            expected_sha=$(awk -v target="$artifact_name" '$0 ~ target"$" { print $1; exit }' "$checksums_file")
            # Alguns endpoints retornam só o hash.
            if [ -z "$expected_sha" ]; then
                expected_sha=$(awk 'NF { print $1; exit }' "$checksums_file")
            fi
            [ -n "$expected_sha" ] && break
        fi
    done

    rm -f "$checksums_file"

    if [ -z "$expected_sha" ]; then
        if [ "$checksum_required" = "true" ]; then
            rm -f "$destination_path"
            error "Não foi possível localizar o checksum SHA256 para '$artifact_name'."
        fi
        warning "Não foi possível validar checksum de '$artifact_name' (fonte indisponível). Continuando instalação."
        return 0
    fi

    actual_sha=$(sha256sum "$destination_path" | awk '{print $1}')
    if [ "$expected_sha" != "$actual_sha" ]; then
        rm -f "$destination_path"
        error "Falha na validação de integridade de '$artifact_name'. Download abortado."
    fi
}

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
    echo "  --node                  Instala o NodeJS (LTS) via asdf."
    echo "  --mailpit               Instala o Mailpit para captura de e-mails."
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
            --mailpit) INSTALL_MAILPIT=true ;;
            -y|--yes) NON_INTERACTIVE=true ;;
        esac
    done
}

# Mostra a introdução e pede confirmação para iniciar
show_intro_and_confirm() {
    clear
    echo "🚀 Iniciando instalação do Ambiente Laravel Dev Box v11.4"
    echo "--------------------------------------------------"
    echo "Este script instalará um ambiente de desenvolvimento completo com:"
    echo "  - Múltiplas versões do PHP, Nginx, Composer"
    echo "  - NodeJS (LTS via asdf) para compilação de assets (Opcional)"
    echo "  - MariaDB, MySQL ou PostgreSQL"
    echo "  - Redis (Opcional)"
    echo "  - Mailpit para captura de e-mails (Opcional)"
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
            PHP_VERSIONS_TO_INSTALL=("8.5")
        fi
        PHP_VERSION=${PHP_VERSIONS_TO_INSTALL[0]}
        DB_CHOICE=${DB_CHOICE:-1}
        DB_ROOT_PASS=${DB_ROOT_PASS:-root}
        PROJECTS_DIR_INPUT=${PROJECTS_DIR_INPUT:-"$USER_HOME/Projetos"}
        info "Usando configurações do modo não interativo."
        return
    fi

    read -r -p "Qual(is) versão(ões) do PHP você deseja instalar? (ex: '8.4' ou '8.4,8.5') [Padrão: 8.5]: " PHP_INPUT
    PHP_INPUT=${PHP_INPUT:-8.5}
    IFS=',' read -r -a PHP_VERSIONS_TO_INSTALL <<< "$PHP_INPUT"
    PHP_VERSION=${PHP_VERSIONS_TO_INSTALL[0]}

    read -r -p "Qual banco de dados prefere? (1: MariaDB, 2: MySQL, 3: PostgreSQL) [Padrão: 1]: " DB_CHOICE
    DB_CHOICE=${DB_CHOICE:-1}

    read -r -sp "Digite uma senha para o usuário 'root'/'postgres' do banco de dados [Padrão: root]: " DB_ROOT_PASS
    echo
    DB_ROOT_PASS=${DB_ROOT_PASS:-root}
    
    read -p "Deseja instalar o Redis para cache/filas? (s/N): " -n 1 -r
    echo
    if [[ $REPLY =~ ^[Ss]$ ]]; then
        INSTALL_REDIS=true
    fi

    read -p "Deseja instalar o NodeJS (via asdf) para compilação de assets? (s/N): " -n 1 -r
    echo
    if [[ $REPLY =~ ^[Ss]$ ]]; then
        INSTALL_NODEJS=true
    fi

    read -p "Deseja instalar o Mailpit para captura de e-mails? (s/N): " -n 1 -r
    echo
    if [[ $REPLY =~ ^[Ss]$ ]]; then
        INSTALL_MAILPIT=true
    fi

    read -r -p "Qual é o caminho completo para a sua pasta de projetos? [Padrão: $USER_HOME/Projetos]: " PROJECTS_DIR_INPUT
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
    PROJECTS_LIST_FILE="$CONFIG_DIR/projects.list"
    NGINX_RUN_USER="www-data"
    NGINX_FPM_GROUP="www-data"
    if [ -f "/etc/nginx/nginx.conf" ]; then
        detected_nginx_user="$(awk '$1 == "user" {gsub(";", "", $2); print $2; exit}' /etc/nginx/nginx.conf)"
        if [ -n "$detected_nginx_user" ]; then
            NGINX_RUN_USER="$detected_nginx_user"
        fi
    fi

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
    chmod 600 "$CONFIG_DIR/db.conf"

    sudo -u "$USER_NAME" tee "$CONFIG_DIR/paths.conf" > /dev/null << EOF
PROJECTS_DIR="${PROJECTS_DIR}"
EOF
    
    # Captura e salva as versões dos serviços
    PHP_VERSION_INSTALLED=$(php -v | head -n 1 | awk '{print $2}')
    NGINX_VERSION=$(nginx -v 2>&1 | awk -F'/' '{print $2}' | awk '{print $1}')
    DB_VERSION="N/A"
    if [ "$DB_CHOICE" = "3" ]; then
        DB_VERSION=$(sudo -u postgres psql -V | head -n 1 | awk '{print $3}')
    else
        # Método mais robusto para obter a versão do MariaDB/MySQL
        DB_VERSION=$(dpkg-query -W -f='${Version}' "$DB_SERVER" | cut -d':' -f2 | cut -d'-' -f1)
    fi

    sudo -u "$USER_NAME" tee "$CONFIG_DIR/versions.conf" > /dev/null << EOF
PHP_VERSION_INSTALLED=${PHP_VERSION_INSTALLED}
NGINX_VERSION=${NGINX_VERSION}
DB_NAME=${DB_NAME}
DB_VERSION=${DB_VERSION}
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

    if [ "$VERSION_ID" != "26.04" ]; then
        # Adiciona o PPA do PHP se não existir
        if ! grep -q -R "^deb .*ondrej/php" /etc/apt/sources.list.d/ 2>/dev/null; then
            info "Adicionando o repositório PPA para o PHP (ppa:ondrej/php)..."

            # Adiciona o PPA, redirecionando o stderr para capturar erros
            if ! add-apt-repository -y ppa:ondrej/php > /dev/null 2>&1; then
                warning "O método padrão para adicionar o PPA falhou. Isto pode acontecer em derivados do Ubuntu."
                info "Tentando um método alternativo de instalação manual..."

                # Instala dependências para o método manual
                apt-get -qq install -y curl gpg

                info "Usando o codinome '$VERSION_CODENAME' como base para o PPA."

                # Adiciona a fonte e a chave manualmente
                echo "deb [signed-by=/usr/share/keyrings/ondrej-php.gpg] https://ppa.launchpadcontent.net/ondrej/php/ubuntu ${VERSION_CODENAME} main" | tee /etc/apt/sources.list.d/ondrej-php.list > /dev/null
                curl -fsSL "https://keyserver.ubuntu.com/pks/lookup?op=get&search=0x4F4EA0AAE5267A6C" | gpg --dearmor | tee /usr/share/keyrings/ondrej-php.gpg > /dev/null

                # Atualiza a lista de pacotes após a adição manual
                apt-get -qq update
            fi
            success "Repositório PPA do PHP adicionado."
        else
            success "Repositório PPA do PHP (ppa:ondrej/php) já existe."
        fi
        apt-get -qq update
    fi
    
    apt-get -qq update

    info "Criando diretórios de trabalho..."
    sudo -u "$USER_NAME" mkdir -p "$PROJECTS_DIR" "$SCRIPTS_DIR" "$BACKUP_DIR" "$LOG_DIR" "$CONFIG_DIR"
    # Adiciona a criação do arquivo de lista de projetos
    sudo -u "$USER_NAME" touch "$PROJECTS_LIST_FILE"
    success "Diretórios criados."
}

# Instala todos os pacotes
install_packages() {
    info "Verificando dependências necessárias..."
    PACKAGES=(nginx git wget curl unzip libnss3-tools vim mkcert cron)
    read -r -a DB_SERVER_PACKAGES <<< "$DB_SERVER"
    read -r -a DB_CLIENT_PACKAGES <<< "$DB_CLIENT"
    PACKAGES+=("${DB_SERVER_PACKAGES[@]}" "${DB_CLIENT_PACKAGES[@]}")

    if [ "$INSTALL_REDIS" = true ]; then
        PACKAGES+=("redis-server")
    fi

    if [ "$INSTALL_NODEJS" = true ]; then
        # dependências para compilar addons nativos do Node, para o asdf-nodejs e para o download do asdf
        PACKAGES+=("build-essential" "gpg" "jq" "golang-go")
    fi

    for version in "${PHP_VERSIONS_TO_INSTALL[@]}"; do
        PACKAGES+=(
		"php$version-common" "php$version-cli" "php$version-bcmath" "php$version-bz2" "php$version-curl" 
		"php$version-fpm" "php$version-gd" "php$version-gmagick" "php$version-intl" "php$version-mbstring" 
		"php$version-mysql" "php$version-pgsql" "php$version-redis" "php$version-readline" "php$version-soap" 
		"php$version-sqlite3" "php$version-uuid" "php$version-zip" "php$version-xml"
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
        PACKAGES_INSTALLED_BY_SCRIPT=("${packages_to_install[@]}")
        success "Dependências necessárias instaladas."
    else
        success "Todas as dependências principais já estão instaladas."
    fi
}

# Instala asdf e a versão LTS do Node.js
install_asdf_and_node() {
    if [ "$INSTALL_NODEJS" = true ]; then
        info "Instalando asdf (v0.19.0) e NodeJS (LTS)..."
        # Executa a instalação como o usuário final
        sudo -u "$USER_NAME" bash -c '
            set -e # Encerra o sub-script se qualquer comando falhar

            ASDF_VERSION="v0.19.0"
            ASDF_DATA_DIR="${HOME}/.asdf"
            ASDF_SRC_DIR="${HOME}/.local/src/asdf"
            ASDF_BIN_DIR="${HOME}/.local/bin"
            ASDF_BIN_PATH="${ASDF_BIN_DIR}/asdf"

            mkdir -p "$ASDF_DATA_DIR" "$ASDF_SRC_DIR" "$ASDF_BIN_DIR"

            echo "Clonando asdf versão ${ASDF_VERSION}..."
            rm -rf "$ASDF_SRC_DIR"
            git clone https://github.com/asdf-vm/asdf.git "$ASDF_SRC_DIR" --branch "$ASDF_VERSION"

            echo "Compilando asdf..."
            if ! command -v go >/dev/null 2>&1; then
                echo "❌ Erro: Go não encontrado. Instale o pacote golang-go e execute novamente."
                exit 1
            fi
            make -C "$ASDF_SRC_DIR"

            echo "Instalando binário do asdf em ${ASDF_BIN_PATH}..."
            if [ -f "$ASDF_SRC_DIR/asdf" ]; then
                cp "$ASDF_SRC_DIR/asdf" "$ASDF_BIN_PATH"
            elif [ -f "$ASDF_SRC_DIR/bin/asdf" ]; then
                cp "$ASDF_SRC_DIR/bin/asdf" "$ASDF_BIN_PATH"
            else
                echo "❌ Erro: binário do asdf não encontrado após compilação."
                exit 1
            fi
            chmod +x "$ASDF_BIN_PATH"

            export ASDF_DATA_DIR
            export PATH="${ASDF_BIN_DIR}:${ASDF_DATA_DIR}/shims:$PATH"

            # Verifica se asdf está acessível no PATH atual do subscript
            if ! type -a asdf >/dev/null 2>&1; then
                echo "❌ Erro: asdf não está disponível no PATH após instalação."
                exit 1
            fi

            # Adiciona o plugin do Node.js se não existir
            if ! asdf plugin-list | grep -q "nodejs"; then
                asdf plugin add nodejs https://github.com/asdf-vm/asdf-nodejs.git
            fi

            # Instala a versão LTS mais recente do Node.js
            echo "Instalando a versão LTS do Node.js (isto pode levar alguns minutos)..."
            asdf install nodejs lts
            
            # Define a versão LTS como padrão global
            echo "Definindo a versão LTS do Node.js como padrão..."
            asdf set -u nodejs lts
        '
        success "asdf e NodeJS (LTS) instalados com sucesso."
    fi
}


# Instala o Composer via script oficial
install_composer() {
    info "Baixando e instalando o Composer via script..."
    sudo -u "$USER_NAME" bash -c '
        php -r "copy(\"https://getcomposer.org/installer\", \"composer-setup.php\");"
        if [ ! -f "composer-setup.php" ]; then
            echo "❌ Falha ao baixar o instalador do Composer."
            exit 1
        fi
        
        EXPECTED_SIGNATURE="$(wget -q -O - https://composer.github.io/installer.sig)"
        # Usa sha384sum para uma verificação de hash mais fiável
        ACTUAL_SIGNATURE="$(sha384sum composer-setup.php | awk '\''{print $1}'\'')"
        
        if [ "$EXPECTED_SIGNATURE" != "$ACTUAL_SIGNATURE" ]; then
            echo "❌ O instalador do Composer está corrompido ou o hash de verificação mudou."
            echo "Esperado: $EXPECTED_SIGNATURE"
            echo "Obtido:   $ACTUAL_SIGNATURE"
            rm composer-setup.php
            exit 1
        fi
        
        php composer-setup.php --install-dir=/tmp --filename=composer.phar
        rm composer-setup.php
    '
    sudo mv /tmp/composer.phar /usr/local/bin/composer
    success "Composer instalado com sucesso."
}

# Configura o PHP-FPM para ser executado como o utilizador atual
configure_php_fpm() {
    info "Configurando o PHP-FPM para ser executado como '$USER_NAME' (grupo do socket: '$NGINX_FPM_GROUP')..."
    for version in "${PHP_VERSIONS_TO_INSTALL[@]}"; do
        sed -i "s#^user = .*#user = $USER_NAME#g" /etc/php/"$version"/fpm/pool.d/www.conf
        sed -i "s#^group = .*#group = $USER_NAME#g" /etc/php/"$version"/fpm/pool.d/www.conf
        sed -i "s#^;*listen.owner = .*#listen.owner = $USER_NAME#g" /etc/php/"$version"/fpm/pool.d/www.conf
        sed -i "s#^;*listen.group = .*#listen.group = $NGINX_FPM_GROUP#g" /etc/php/"$version"/fpm/pool.d/www.conf
        sed -i "s#^;*listen.mode = .*#listen.mode = 0660#g" /etc/php/"$version"/fpm/pool.d/www.conf
    done
    success "PHP-FPM configurado."
}

ensure_www_data_membership() {
    info "Garantindo permissões no grupo 'www-data' para '$USER_NAME' e '$NGINX_RUN_USER'..."
    local account
    for account in "$USER_NAME" "$NGINX_RUN_USER"; do
        if ! id -u "$account" >/dev/null 2>&1; then
            continue
        fi
        if id -nG "$account" | tr ' ' '\n' | grep -qx "www-data"; then
            continue
        fi
        usermod -aG www-data "$account"
    done
    success "Permissões de grupo atualizadas."
}

# Garante o snippet fastcgi-php.conf em ambientes sem layout Debian completo
ensure_nginx_fastcgi_snippet() {
    local snippet_dir="/etc/nginx/snippets"
    local snippet_file="${snippet_dir}/fastcgi-php.conf"
    local include_fastcgi_block

    if [ ! -f "$snippet_file" ]; then
        info "Criando snippet do Nginx para PHP-FPM (${snippet_file})..."
        mkdir -p "$snippet_dir"
        if [ -f "/etc/nginx/fastcgi.conf" ]; then
            include_fastcgi_block="include fastcgi.conf;"
        else
            include_fastcgi_block=$'include fastcgi_params;\nfastcgi_param SCRIPT_FILENAME $document_root$fastcgi_script_name;'
        fi
        tee "$snippet_file" > /dev/null << 'EOF'
fastcgi_split_path_info ^(.+?\.php)(/.*)$;
try_files $fastcgi_script_name =404;
set $path_info $fastcgi_path_info;
fastcgi_param PATH_INFO $path_info;
fastcgi_index index.php;
EOF
        printf '%s\n' "$include_fastcgi_block" >> "$snippet_file"
        success "Snippet fastcgi-php.conf criado."
    fi
}

nginx_uses_conf_d() {
    grep -Eq '^\s*include\s+/etc/nginx/conf\.d/\*\.conf;' /etc/nginx/nginx.conf
}

nginx_uses_sites_enabled() {
    grep -Eq '^\s*include\s+/etc/nginx/sites-enabled/\*;' /etc/nginx/nginx.conf
}

get_nginx_vhost_path() {
    local site_name="$1"
    if nginx_uses_conf_d; then
        echo "/etc/nginx/conf.d/${site_name}.conf"
    else
        echo "/etc/nginx/sites-available/${site_name}"
    fi
}

enable_nginx_site_if_needed() {
    local conf_path="$1"
    local site_name="$2"
    if nginx_uses_sites_enabled && [[ "$conf_path" == /etc/nginx/sites-available/* ]]; then
        mkdir -p /etc/nginx/sites-enabled
        ln -sf "$conf_path" "/etc/nginx/sites-enabled/${site_name}"
    fi
}

# Configura o banco de dados
configure_database() {
    info "Configurando o $DB_NAME..."
    run_mysql_root_batch() {
        if sudo mysql --user=root -e "SELECT 1;" >/dev/null 2>&1; then
            sudo mysql --user=root
            return
        fi

        if sudo mysql --user=root --password="$DB_ROOT_PASS" -e "SELECT 1;" >/dev/null 2>&1; then
            sudo mysql --user=root --password="$DB_ROOT_PASS"
            return
        fi

        error "Não foi possível autenticar no MySQL como root (com ou sem senha). Verifique DB_ROOT_PASS."
    }

    if [ "$DB_CHOICE" = "3" ]; then
        sudo -u postgres psql -c "ALTER USER postgres WITH PASSWORD '$DB_ROOT_PASS';"
        if ! sudo -u postgres psql -tAc "SELECT 1 FROM pg_roles WHERE rolname='$USER_NAME'" | grep -q 1; then
            sudo -u postgres psql -c "CREATE USER \"$USER_NAME\" WITH PASSWORD '$DB_ROOT_PASS' CREATEDB;"
        fi
    elif [ "$DB_CHOICE" = "2" ]; then
        # MySQL 8+: força autenticação por senha para login no phpMyAdmin.
        run_mysql_root_batch <<_EOF_
ALTER USER 'root'@'localhost' IDENTIFIED WITH caching_sha2_password BY '${DB_ROOT_PASS}';
DELETE FROM mysql.user WHERE User='';
DROP DATABASE IF EXISTS test;
CREATE USER IF NOT EXISTS '${USER_NAME}'@'localhost' IDENTIFIED BY '${DB_ROOT_PASS}';
GRANT ALL PRIVILEGES ON *.* TO '${USER_NAME}'@'localhost' WITH GRANT OPTION;
FLUSH PRIVILEGES;
_EOF_
    else
        # MariaDB: mantém sintaxe compatível sem plugin específico.
        run_mysql_root_batch <<_EOF_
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
PROJECTS_LIST_FILE="$USER_HOME/.config/devbox/projects.list"

if [ ! -f "$DB_CONFIG_FILE" ] || [ ! -f "$PATHS_CONFIG_FILE" ]; then
    echo "❌ Ficheiros de configuração não encontrados. Execute o script de instalação." >&2
    exit 1
fi

source "$DB_CONFIG_FILE"
source "$PATHS_CONFIG_FILE"

PROJECT_DIR="$PROJECTS_DIR/$PROJECT_NAME"
DOMAIN_SLUG=$(echo "$PROJECT_NAME" | tr '[:upper:]' '[:lower:]' | sed 's/[^a-z0-9]//g')
DOMAIN="${DOMAIN_SLUG}.test"

if [ -d "$PROJECT_DIR" ]; then echo "❌ O projeto '$PROJECT_NAME' já existe."; exit 1; fi

echo "🚀 Criando projeto Laravel '$PROJECT_NAME'..."
mkdir -p "$PROJECTS_DIR"
cd "$PROJECTS_DIR"
laravel new "$PROJECT_NAME" --vue --pest --database="$DB_CONNECTION" --npm --boost --git --branch=main --no-authentication

echo "⚙️  Configurando a base de dados..."
DB_NAME=$(echo "$PROJECT_NAME" | sed 's/[^a-zA-Z0-9_]//g')
if [ "$DB_CONNECTION" == "pgsql" ]; then
    export PGPASSWORD=$DB_PASSWORD
    createdb -U "$DB_USERNAME" "$DB_NAME"
    unset PGPASSWORD
else
    export MYSQL_PWD=$DB_PASSWORD
    mysql --user="$DB_USERNAME" -e "CREATE DATABASE IF NOT EXISTS \`$DB_NAME\` CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;"
    unset MYSQL_PWD
fi

echo "📝 Atualizando ficheiro .env..."
cd "$PROJECT_DIR"
cp .env.example .env

if [ "$DB_CONNECTION" == "pgsql" ]; then DB_PORT=5432; else DB_PORT=3306; fi

set_env_value() {
    local key="$1"
    local value="$2"
    local escaped
    escaped=$(printf '%s' "$value" | sed 's/[\/&]/\\&/g')
    if grep -Eq "^[#[:space:]]*${key}=" .env; then
        sed -i "s|^[#[:space:]]*${key}=.*|${key}=${escaped}|g" .env
    else
        echo "${key}=${value}" >> .env
    fi
}

set_env_value "DB_CONNECTION" "$DB_CONNECTION"
set_env_value "DB_HOST" "127.0.0.1"
set_env_value "DB_PORT" "$DB_PORT"
set_env_value "DB_DATABASE" "$DB_NAME"
set_env_value "DB_USERNAME" "$DB_USERNAME"
set_env_value "DB_PASSWORD" "\"$DB_PASSWORD\""
set_env_value "APP_URL" "\"https://$DOMAIN\""

rm -f database/database.sqlite

echo "⚙️  Configurando Nginx..."
if grep -Eq '^\s*include\s+/etc/nginx/conf\.d/\*\.conf;' /etc/nginx/nginx.conf; then
    NGINX_CONF="/etc/nginx/conf.d/${PROJECT_NAME}.conf"
    sudo mkdir -p /etc/nginx/conf.d
else
    NGINX_CONF="/etc/nginx/sites-available/${PROJECT_NAME}"
    sudo mkdir -p /etc/nginx/sites-available /etc/nginx/sites-enabled
fi
PHP_FPM_SOCK_PATH="/run/php/php$(php -r 'echo PHP_MAJOR_VERSION.".".PHP_MINOR_VERSION;')-fpm.sock"
sudo tee "$NGINX_CONF" > /dev/null << EOFF
server {
    listen 80;
    server_name $DOMAIN;
    root $PROJECT_DIR/public;
    index index.php;
    charset utf-8;

    location / {
        try_files \$uri \$uri/ /index.php?\$query_string;
    }

    location ~ \.php\$ {
        include snippets/fastcgi-php.conf;
        fastcgi_pass unix:$PHP_FPM_SOCK_PATH;
    }
}
EOFF

if [[ "$NGINX_CONF" == /etc/nginx/sites-available/* ]]; then
    sudo ln -sf "$NGINX_CONF" "/etc/nginx/sites-enabled/${PROJECT_NAME}"
fi
if ! grep -Eq "^[[:space:]]*127\\.0\\.0\\.1[[:space:]]+${DOMAIN}([[:space:]]|$)" /etc/hosts; then
    echo "127.0.0.1    ${DOMAIN} # devbox-managed" | sudo tee -a /etc/hosts > /dev/null
fi

echo "🔒 Gerando certificado HTTPS..."
mkcert "$DOMAIN"
sudo sed -i "s|listen 80;|listen 80;\\n    listen 443 ssl;\\n    ssl_certificate $PWD/$DOMAIN.pem;\\n    ssl_certificate_key $PWD/$DOMAIN-key.pem;|" "$NGINX_CONF"

sudo nginx -t && sudo systemctl reload nginx
php artisan key:generate --quiet

# --- Adicionado: Registra o projeto no arquivo de lista ---
echo "$PROJECT_NAME" >> "$PROJECTS_LIST_FILE"

echo ""
echo "✅ Projeto '$PROJECT_NAME' criado com sucesso!"
echo "   Acesse: https://$DOMAIN"
echo ""
echo "   PRÓXIMOS PASSOS:"
echo "   1. Acesse o diretório do projeto:"
echo "      cd \"$PROJECT_DIR\""
echo "   2. Execute as migrações da base de dados:"
echo "      php artisan migrate"
#   3. Abra no seu editor de código:
#      code . (ou phpstorm .)"

EOF
    # Script laravel-import
    sudo -u "$USER_NAME" tee "$SCRIPTS_DIR/laravel-import" > /dev/null << 'EOF'
#!/bin/bash
set -euo pipefail

PROJECT_PATH_INPUT="${1:-}"
DOMAIN_INPUT="${2:-}"
if [ -z "$PROJECT_PATH_INPUT" ]; then
    echo "❌ Uso: laravel-import <caminho-do-projeto> [dominio.test]"
    exit 1
fi

USER_NAME=$(whoami)
USER_HOME=$(getent passwd "$USER_NAME" | cut -d: -f6)
PATHS_CONFIG_FILE="$USER_HOME/.config/devbox/paths.conf"
PROJECTS_LIST_FILE="$USER_HOME/.config/devbox/projects.list"

if [ -f "$PATHS_CONFIG_FILE" ]; then
    # shellcheck source=/dev/null
    source "$PATHS_CONFIG_FILE"
else
    PROJECTS_DIR="$USER_HOME/Projetos"
fi

if [[ "$PROJECT_PATH_INPUT" = /* ]]; then
    PROJECT_DIR="$PROJECT_PATH_INPUT"
else
    PROJECT_DIR="$PROJECTS_DIR/$PROJECT_PATH_INPUT"
fi

if [ ! -d "$PROJECT_DIR" ]; then
    echo "❌ Diretório não encontrado: $PROJECT_DIR"
    exit 1
fi

if [ ! -f "$PROJECT_DIR/artisan" ] || [ ! -d "$PROJECT_DIR/public" ]; then
    echo "❌ O caminho informado não parece um projeto Laravel válido."
    echo "   Esperado: arquivos 'artisan' e diretório 'public/'."
    exit 1
fi

PROJECT_NAME=$(basename "$PROJECT_DIR")
DEFAULT_DOMAIN_SLUG=$(echo "$PROJECT_NAME" | tr '[:upper:]' '[:lower:]' | sed 's/[^a-z0-9]//g')
DOMAIN="${DOMAIN_INPUT:-$DEFAULT_DOMAIN_SLUG.test}"

echo "⚙️  Importando projeto '$PROJECT_NAME'..."
echo "   - Diretório: $PROJECT_DIR"
echo "   - Domínio..: $DOMAIN"

echo "⚙️  Configurando Nginx..."
if grep -Eq '^\s*include\s+/etc/nginx/conf\.d/\*\.conf;' /etc/nginx/nginx.conf; then
    NGINX_CONF="/etc/nginx/conf.d/${PROJECT_NAME}.conf"
    sudo mkdir -p /etc/nginx/conf.d
else
    NGINX_CONF="/etc/nginx/sites-available/${PROJECT_NAME}"
    sudo mkdir -p /etc/nginx/sites-available /etc/nginx/sites-enabled
fi

PHP_FPM_SOCK_PATH="/run/php/php$(php -r 'echo PHP_MAJOR_VERSION.".".PHP_MINOR_VERSION;')-fpm.sock"
sudo tee "$NGINX_CONF" > /dev/null << EOFF
server {
    listen 80;
    server_name $DOMAIN;
    return 301 https://\$host\$request_uri;
}

server {
    listen 443 ssl;
    server_name $DOMAIN;
    root $PROJECT_DIR/public;
    index index.php;
    charset utf-8;

    ssl_certificate $PROJECT_DIR/$DOMAIN.pem;
    ssl_certificate_key $PROJECT_DIR/$DOMAIN-key.pem;

    location / {
        try_files \$uri \$uri/ /index.php?\$query_string;
    }

    location ~ \.php\$ {
        include snippets/fastcgi-php.conf;
        fastcgi_pass unix:$PHP_FPM_SOCK_PATH;
    }
}
EOFF

if [[ "$NGINX_CONF" == /etc/nginx/sites-available/* ]]; then
    sudo ln -sf "$NGINX_CONF" "/etc/nginx/sites-enabled/${PROJECT_NAME}"
fi

if ! grep -Eq "^[[:space:]]*127\\.0\\.0\\.1[[:space:]]+${DOMAIN}([[:space:]]|$)" /etc/hosts; then
    echo "127.0.0.1    ${DOMAIN} # devbox-managed" | sudo tee -a /etc/hosts > /dev/null
fi

echo "🔒 Gerando certificado HTTPS..."
if ! command -v mkcert >/dev/null 2>&1; then
    echo "❌ mkcert não encontrado. Reinstale o devbox ou instale o pacote mkcert."
    exit 1
fi
mkcert -install >/dev/null 2>&1 || true
mkcert -cert-file "$PROJECT_DIR/$DOMAIN.pem" -key-file "$PROJECT_DIR/$DOMAIN-key.pem" "$DOMAIN" >/dev/null 2>&1

sudo nginx -t && sudo systemctl reload nginx

touch "$PROJECTS_LIST_FILE"
if ! grep -Fxq "$PROJECT_NAME" "$PROJECTS_LIST_FILE"; then
    echo "$PROJECT_NAME" >> "$PROJECTS_LIST_FILE"
fi

echo ""
echo "✅ Projeto '$PROJECT_NAME' importado com sucesso!"
echo "   Acesse: https://$DOMAIN"
EOF
    # Script laravel-remove
    sudo -u "$USER_NAME" tee "$SCRIPTS_DIR/laravel-remove" > /dev/null << 'EOF'
#!/bin/bash
PROJECT_NAME=$1
if [ -z "$PROJECT_NAME" ]; then echo "❌ Uso: laravel-remove <nome>"; exit 1; fi

USER_NAME=$(whoami)
USER_HOME=$(getent passwd "$USER_NAME" | cut -d: -f6)
PATHS_CONFIG_FILE="$USER_HOME/.config/devbox/paths.conf"
PROJECTS_LIST_FILE="$USER_HOME/.config/devbox/projects.list"

if [ -f "$PATHS_CONFIG_FILE" ]; then source "$PATHS_CONFIG_FILE"; else PROJECTS_DIR="$USER_HOME/Projetos"; fi

PROJECT_DIR="$PROJECTS_DIR/$PROJECT_NAME"
DOMAIN_SLUG=$(echo "$PROJECT_NAME" | tr '[:upper:]' '[:lower:]' | sed 's/[^a-z0-9]//g')
DOMAIN="${DOMAIN_SLUG}.test"
echo "🔥 Removendo o projeto: $PROJECT_NAME..."
sudo rm -f "/etc/nginx/conf.d/${PROJECT_NAME}.conf"
sudo rm -f "/etc/nginx/conf.d/${PROJECT_NAME}"
sudo rm -f "/etc/nginx/sites-enabled/$PROJECT_NAME"
sudo rm -f "/etc/nginx/sites-available/$PROJECT_NAME"
sudo sed -i "\|^[[:space:]]*127\\.0\\.0\\.1[[:space:]]\\+${DOMAIN}[[:space:]]\\+# devbox-managed[[:space:]]*$|d" /etc/hosts
sudo nginx -t && sudo systemctl reload nginx
echo "✅ Configurações de Nginx e hosts removidas."

# --- Adicionado: Remove o projeto do arquivo de lista ---
sed -i "/^$PROJECT_NAME$/d" "$PROJECTS_LIST_FILE"

read -p "Deseja APAGAR os arquivos em '$PROJECT_DIR'? (s/N): " -n 1 -r; echo
if [[ $REPLY =~ ^[Ss]$ ]]; then sudo rm -rf "$PROJECT_DIR"; echo "🗑️  Arquivos apagados."; fi
EOF
    # Script laravel-list
    sudo -u "$USER_NAME" tee "$SCRIPTS_DIR/laravel-list" > /dev/null << 'EOF'
#!/bin/bash
USER_NAME=$(whoami)
USER_HOME=$(getent passwd "$USER_NAME" | cut -d: -f6)
PATHS_CONFIG_FILE="$USER_HOME/.config/devbox/paths.conf"
PROJECTS_LIST_FILE="$USER_HOME/.config/devbox/projects.list"

if [ ! -f "$PROJECTS_LIST_FILE" ]; then
    echo "Nenhum projeto registrado."
    exit 0
fi

if [ -f "$PATHS_CONFIG_FILE" ]; then source "$PATHS_CONFIG_FILE"; else PROJECTS_DIR="$USER_HOME/Projetos"; fi

echo "📁 Projetos Laravel em '$PROJECTS_DIR':"
while read -r project_name; do
    PROJECT_DIR="$PROJECTS_DIR/$project_name"
    if [ -d "$PROJECT_DIR" ] && [ -f "${PROJECT_DIR}/artisan" ]; then
        DOMAIN_SLUG=$(echo "$project_name" | tr '[:upper:]' '[:lower:]' | sed 's/[^a-z0-9]//g')
        echo "✅ $project_name → https://${DOMAIN_SLUG}.test"
    fi
done < "$PROJECTS_LIST_FILE"
EOF
    # Script laravel-php-switch
    sudo -u "$USER_NAME" tee "$SCRIPTS_DIR/laravel-php-switch" > /dev/null << 'EOF'
#!/bin/bash
set -euo pipefail

NEW_VERSION="${1:-}"
if [ -z "$NEW_VERSION" ]; then
    echo "❌ Uso: laravel-php-switch <versão>"
    echo "Versões disponíveis:"
    compgen -c | grep -oE '^php[0-9]+\.[0-9]+$' | sed 's/php//' | sort -u
    exit 1
fi

if [ ! -x "/usr/bin/php${NEW_VERSION}" ]; then
    echo "❌ PHP ${NEW_VERSION} não encontrado em /usr/bin/php${NEW_VERSION}"
    exit 1
fi

echo "🔄 Alternando para PHP $NEW_VERSION..."
sudo update-alternatives --set php "/usr/bin/php${NEW_VERSION}"

echo "🔧 Atualizando configurações do Nginx..."
for conf_file in /etc/nginx/conf.d/*.conf /etc/nginx/sites-available/*; do
    [ -f "$conf_file" ] || continue
    sudo sed -Ei "s/php[0-9]+\.[0-9]+-fpm\.sock/php${NEW_VERSION}-fpm.sock/g" "$conf_file"
done

echo "🔄 Reiniciando serviços..."
for service_file in /lib/systemd/system/php*-fpm.service; do
    [ -f "$service_file" ] || continue
    service_name="$(basename "$service_file" .service)"
    sudo systemctl stop "$service_name" || true
done
sudo systemctl start "php${NEW_VERSION}-fpm.service"
sudo systemctl reload nginx

php -v
echo "✅ Ambiente alterado para usar PHP $NEW_VERSION."
EOF
    sudo chmod +x "$SCRIPTS_DIR"/laravel-*
    success "Scripts de ajuda instalados."
}

# Configura o shell do usuário
configure_shell() {
    RC_FILE="$USER_HOME/.bashrc"
    if [[ "$(getent passwd "$USER_NAME" | cut -d: -f7)" == *"zsh"* ]]; then RC_FILE="$USER_HOME/.zshrc"; fi
    info "Configurando PATH e asdf para o shell (em $RC_FILE)..."
    
    # Adiciona o PATH do Dev Box
    grep -q 'Laravel Dev Box PATH' "$RC_FILE" || printf '\n# Laravel Dev Box PATH\nexport PATH="%s/.local/bin:%s"\n' "$USER_HOME" "$PATH" | sudo -u "$USER_NAME" tee -a "$RC_FILE" > /dev/null

    # Adiciona a configuração do asdf se o NodeJS foi instalado
    if [ "$INSTALL_NODEJS" = true ]; then
        # Usa um marcador mais robusto para verificar se a configuração já existe
        grep -q '# ASDF Version Manager' "$RC_FILE" || sudo -u "$USER_NAME" tee -a "$RC_FILE" > /dev/null << 'EOF'

# ASDF Version Manager
export ASDF_DATA_DIR="${HOME}/.asdf"
export PATH="${HOME}/.local/bin:${ASDF_DATA_DIR}/shims:$PATH"

EOF
    fi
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
        download_and_verify_sha256 \
            "https://files.phpmyadmin.net/phpMyAdmin/${PHPMYADMIN_VERSION}/phpMyAdmin-${PHPMYADMIN_VERSION}-all-languages.zip" \
            "phpmyadmin.zip" \
            "https://files.phpmyadmin.net/phpMyAdmin/${PHPMYADMIN_VERSION}/SHA256SUMS,https://files.phpmyadmin.net/phpMyAdmin/${PHPMYADMIN_VERSION}/SHA256,https://files.phpmyadmin.net/phpMyAdmin/${PHPMYADMIN_VERSION}/phpMyAdmin-${PHPMYADMIN_VERSION}-all-languages.zip.sha256" \
            "phpMyAdmin-${PHPMYADMIN_VERSION}-all-languages.zip" \
            "false"
        unzip -q phpmyadmin.zip -d /usr/share; mv "/usr/share/phpMyAdmin-${PHPMYADMIN_VERSION}-all-languages" /usr/share/phpmyadmin; rm phpmyadmin.zip
        BLOWFISH_SECRET=$(openssl rand -hex 16)
        cp /usr/share/phpmyadmin/config.sample.inc.php /usr/share/phpmyadmin/config.inc.php
        sed -i "s#\['blowfish_secret'\] = ''#\['blowfish_secret'\] = '$BLOWFISH_SECRET'#" /usr/share/phpmyadmin/config.inc.php
        mkdir -p /usr/share/phpmyadmin/tmp
        chown -R "$USER_NAME":"$USER_NAME" /usr/share/phpmyadmin/tmp
        PMA_PASS=$(openssl rand -hex 16)
        MYSQL_PWD="${DB_ROOT_PASS}" mysql -u root <<_EOF_
CREATE USER IF NOT EXISTS 'pma'@'localhost';
ALTER USER 'pma'@'localhost' IDENTIFIED BY '${PMA_PASS}';
CREATE DATABASE IF NOT EXISTS phpmyadmin;
GRANT ALL PRIVILEGES ON phpmyadmin.* TO 'pma'@'localhost';
FLUSH PRIVILEGES;
_EOF_
        MYSQL_PWD="${DB_ROOT_PASS}" mysql -u root phpmyadmin < /usr/share/phpmyadmin/sql/create_tables.sql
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
        PHPMYADMIN_NGINX_CONF="$(get_nginx_vhost_path "phpmyadmin")"
        mkdir -p /etc/nginx/conf.d /etc/nginx/sites-available /etc/nginx/sites-enabled
        tee "$PHPMYADMIN_NGINX_CONF" > /dev/null << EOF
server {
    listen 80;
    server_name pma.test;
    root /usr/share/phpmyadmin;
    index index.php;
    
    location ~ \.php$ {
        include snippets/fastcgi-php.conf;
        fastcgi_pass unix:/run/php/php${PHP_VERSION}-fpm.sock;
    }
}
EOF
        enable_nginx_site_if_needed "$PHPMYADMIN_NGINX_CONF" "phpmyadmin"
        ensure_host_entry "pma.test"
        manifest_add "NGINX_FILE" "$PHPMYADMIN_NGINX_CONF"
        if nginx_uses_sites_enabled && [[ "$PHPMYADMIN_NGINX_CONF" == /etc/nginx/sites-available/* ]]; then
            manifest_add "NGINX_FILE" "/etc/nginx/sites-enabled/phpmyadmin"
        fi
        manifest_add "HOST_ENTRY" "pma.test"
        success "phpMyAdmin instalado em http://pma.test"
    fi

    info "Instalando Dashboard e mkcert..."
    sudo -u "$USER_NAME" mkdir -p "$PROJECTS_DIR/_dashboard/public"
    sudo -u "$USER_NAME" tee "$PROJECTS_DIR/_dashboard/public/index.php" > /dev/null << 'EOF'
<?php
$userHome = posix_getpwuid(posix_getuid())['dir'];
$configDir = $userHome . '/.config/devbox';
$pathsConfigFile = $configDir . '/paths.conf';
$projectsDir = $userHome . '/Projetos';
if (file_exists($pathsConfigFile)) {
    $config = parse_ini_file($pathsConfigFile);
    if (isset($config['PROJECTS_DIR'])) {
        $projectsDir = $config['PROJECTS_DIR'];
    }
}
$versions = [];
$versionsConfigFile = $configDir . '/versions.conf';
if (file_exists($versionsConfigFile)) {
    $versions = parse_ini_file($versionsConfigFile);
}
$dbName = strtolower($versions['DB_NAME'] ?? '');
$phpMyAdminInstalled = file_exists('/usr/share/phpmyadmin/index.php');
$pgAdminInstalled = strpos($dbName, 'postgres') !== false;
$mailpitInstalled = file_exists('/usr/local/bin/mailpit');
$projects = [];
$projectsListFile = $configDir . '/projects.list';
if (file_exists($projectsListFile)) {
    $projectNames = file($projectsListFile, FILE_IGNORE_NEW_LINES | FILE_SKIP_EMPTY_LINES);
    foreach ($projectNames as $name) {
        $path = $projectsDir . '/' . $name;
        if (is_dir($path) && file_exists($path . '/artisan')) {
            $laravelVersion = 'N/A';
            if (file_exists($path . '/composer.json')) {
                $composerJson = json_decode(file_get_contents($path . '/composer.json'), true);
                if (isset($composerJson['require']['laravel/framework'])) {
                    $laravelVersion = $composerJson['require']['laravel/framework'];
                }
            }
            $domainSlug = strtolower(preg_replace('/[^a-zA-Z0-9]/', '', $name));
            $projects[] = ['name' => $name, 'url' => "https://{$domainSlug}.test", 'laravelVersion' => $laravelVersion];
        }
    }
}
?>
<!DOCTYPE html>
<html lang="pt-br">
<head>
    <meta charset="UTF-8">
    <meta name="viewport" content="width=device-width, initial-scale=1.0">
    <title>Dashboard</title>
    <style>
        body { font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, Helvetica, Arial, sans-serif; background: #f8f9fa; color: #343a40; max-width: 800px; margin: 2rem auto; padding: 2rem; border-radius: .5rem; box-shadow: 0 0 10px rgba(0,0,0,.05); }
        h1 { color: #0d6efd; }
        h2 { color: #343a40; border-bottom: 1px solid #dee2e6; padding-bottom: .5rem; margin-top: 2rem; }
        ul { list-style: none; padding: 0; }
        li { background: white; border: 1px solid #dee2e6; padding: 1rem; margin-bottom: 1rem; border-radius: .3rem; display: flex; justify-content: space-between; align-items: center; }
        a { text-decoration: none; font-weight: bold; color: #0d6efd; }
        a:hover { text-decoration: underline; }
    </style>
</head>
<body>
    <h1>🚀 Dashboard Laravel Dev Box</h1>
    <h2>Links Rápidos</h2>
    <p>
        
        <?php if ($phpMyAdminInstalled): ?>
            <a href="http://pma.test" target="_blank">phpMyAdmin</a> |
        <?php endif; ?>
        <?php if ($pgAdminInstalled): ?>
            <a href="http://<?php echo htmlspecialchars($_SERVER['SERVER_ADDR'] ?? '127.0.0.1'); ?>/pgadmin4" target="_blank">pgAdmin4</a> |
        <?php endif; ?>
        <?php if ($mailpitInstalled): ?>
            <a href="http://localhost:8025" target="_blank">Mailpit</a> |
        <?php endif; ?>
        <a href="https://projetos.test/phpinfo.php" target="_blank">PHP info</a>
    </p>
    <h2>Versões do Ambiente</h2>
    <p>
        PHP: <?php echo htmlspecialchars($versions['PHP_VERSION_INSTALLED'] ?? 'N/A'); ?> |
        NGINX: <?php echo htmlspecialchars($versions['NGINX_VERSION'] ?? 'N/A'); ?> |
        <?php echo htmlspecialchars($versions['DB_NAME'] ?? 'Banco de Dados'); ?>: <?php echo htmlspecialchars($versions['DB_VERSION'] ?? 'N/A'); ?>
    </p>
    <h2>Projetos</h2>
    <ul>
        <?php if (empty($projects)): ?>
            <li>Nenhum projeto encontrado. Use <code>laravel-new</code> para criar um.</li>
        <?php else: foreach ($projects as $p): ?>
            <li>
                <div>
                    <a href="<?=$p["url"]?>" target="_blank"><?=$p["name"]?></a><br>
                    <small>Laravel: <?php echo htmlspecialchars($p['laravelVersion']); ?></small>
                </div>
                <span><?=$p["url"]?></span>
            </li>
        <?php endforeach; endif; ?>
    </ul>
</body>
</html>
EOF
    sudo -u "$USER_NAME" tee "$PROJECTS_DIR/_dashboard/public/phpinfo.php" > /dev/null << 'EOF'
<?php
phpinfo();
EOF
    
    DASHBOARD_NGINX_CONF="$(get_nginx_vhost_path "_dashboard")"
    DASHBOARD_DOMAIN="projetos.test"
    DASHBOARD_CERT_DIR="$PROJECTS_DIR/_dashboard/certs"
    DASHBOARD_CERT_FILE="$DASHBOARD_CERT_DIR/${DASHBOARD_DOMAIN}.pem"
    DASHBOARD_KEY_FILE="$DASHBOARD_CERT_DIR/${DASHBOARD_DOMAIN}-key.pem"
    mkdir -p /etc/nginx/conf.d /etc/nginx/sites-available /etc/nginx/sites-enabled
    # Instala a CA no sistema (root) e no trust store NSS do usuário (Chrome/Chromium).
    mkcert -install >/dev/null 2>&1 || true
    sudo -u "$USER_NAME" env TRUST_STORES=nss mkcert -install >/dev/null 2>&1 || true
    sudo -u "$USER_NAME" mkdir -p "$DASHBOARD_CERT_DIR"
    if ! sudo -u "$USER_NAME" mkcert -cert-file "$DASHBOARD_CERT_FILE" -key-file "$DASHBOARD_KEY_FILE" "$DASHBOARD_DOMAIN" > /dev/null 2>&1; then
        error "Falha ao gerar certificado HTTPS para $DASHBOARD_DOMAIN com mkcert."
    fi
    tee "$DASHBOARD_NGINX_CONF" > /dev/null << EOF
server {
    listen 80;
    server_name $DASHBOARD_DOMAIN;
    return 301 https://\$host\$request_uri;
}

server {
    listen 443 ssl;
    server_name $DASHBOARD_DOMAIN;
    ssl_certificate $DASHBOARD_CERT_FILE;
    ssl_certificate_key $DASHBOARD_KEY_FILE;
    root $PROJECTS_DIR/_dashboard/public;
    index index.php;

    location ~ \.php$ {
        include snippets/fastcgi-php.conf;
        fastcgi_pass unix:/run/php/php${PHP_VERSION}-fpm.sock;
    }
}
EOF
    enable_nginx_site_if_needed "$DASHBOARD_NGINX_CONF" "_dashboard"
    ensure_host_entry "$DASHBOARD_DOMAIN"
    manifest_add "NGINX_FILE" "$DASHBOARD_NGINX_CONF"
    if nginx_uses_sites_enabled && [[ "$DASHBOARD_NGINX_CONF" == /etc/nginx/sites-available/* ]]; then
        manifest_add "NGINX_FILE" "/etc/nginx/sites-enabled/_dashboard"
    fi
    manifest_add "HOST_ENTRY" "$DASHBOARD_DOMAIN"
    
    if [ "$INSTALL_MAILPIT" = true ]; then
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
        manifest_add "MAILPIT" "true"
        success "Mailpit instalado."
    fi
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
export MYSQL_PWD='${DB_ROOT_PASS}'; BACKUP_DIR="$BACKUP_DIR"; DATE=\$(date +"%Y-%m-%d_%H-%M"); mkdir -p "\$BACKUP_DIR"
databases=\$(mysql -u root -e "SHOW DATABASES;" | grep -Ev "(Database|information_schema|performance_schema|mysql|sys)")
for db in \$databases; do mysqldump -u root "\$db" | gzip > "\$BACKUP_DIR/\${db}_\$DATE.sql.gz"; done
unset MYSQL_PWD; find "\$BACKUP_DIR" -name "*.sql.gz" -mtime +7 -delete
EOF
    fi
    sudo -u "$USER_NAME" chmod +x "$SCRIPTS_DIR/db-backup"
    if ! command -v crontab >/dev/null 2>&1; then
        error "crontab não encontrado. Instale o pacote 'cron' e execute novamente."
    fi
    (crontab -l -u "$USER_NAME" 2>/dev/null | rg -vF "$SCRIPTS_DIR/db-backup" || true; echo "0 2 * * * $SCRIPTS_DIR/db-backup >> $LOG_DIR/db-backup.log 2>&1") | crontab -u "$USER_NAME" -
    success "Script de backup configurado."
}

# Finaliza a instalação
finalize_installation() {
    if [ ${#PHP_VERSIONS_TO_INSTALL[@]} -gt 1 ]; then
        info "Definindo PHP $PHP_VERSION como padrão..."
        sudo update-alternatives --set php "/usr/bin/php${PHP_VERSION}"
    fi
    info "Habilitando e reiniciando serviços..."
    systemctl enable nginx "$DB_SERVICE_NAME" > /dev/null
    for version in "${PHP_VERSIONS_TO_INSTALL[@]}"; do systemctl enable "php${version}-fpm" > /dev/null; done
    systemctl restart nginx "$DB_SERVICE_NAME"
    for version in "${PHP_VERSIONS_TO_INSTALL[@]}"; do systemctl restart "php${version}-fpm"; done
    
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
    echo "  - Dashboard de Projetos..: https://projetos.test"
    if [ "$DB_CHOICE" = "3" ]; then
        echo "  - pgAdmin4...............: http://$SERVER_IP/pgadmin4 (Email: admin@example.com, Senha: ${DB_ROOT_PASS})"
    else
        echo "  - phpMyAdmin.............: http://pma.test (usuário: root, senha: ${DB_ROOT_PASS})"
    fi
    if [ "$INSTALL_MAILPIT" = true ]; then
        echo "  - Mailpit (E-mails)......: http://localhost:8025"
    fi
    if [ "$INSTALL_REDIS" = true ]; then
        echo "  - Redis..................: Ativo e pronto para uso (localhost:6379)"
    fi
    if [ "$INSTALL_NODEJS" = true ]; then
        echo "  - NodeJS (via asdf)......: Instalado. Use 'asdf current' para ver as versões."
    fi
    echo ""
    info "📌 Comandos Disponíveis:"
    echo "  - laravel-new, laravel-import, laravel-remove, laravel-list, db-backup"
    echo "  - laravel-php-switch <versao>: Alterna a versão do PHP (ex: 8.2)."
    echo ""
    info "Log da instalação: $LOG_DIR/install_laravel_devbox.log"
    echo "========================================================================"
}

# --- Função Principal (Main) ---
main() {
    if [ "$(id -u)" -ne "0" ]; then error "Este script precisa ser executado como root (sudo)."; fi

    local log_user=${SUDO_USER:-$(whoami)}
    local log_home
    log_home=$(getent passwd "$log_user" | cut -d: -f6)
    LOG_DIR="$log_home/logs"
    mkdir -p "$LOG_DIR"
    chown "$log_user":"$log_user" "$LOG_DIR"

    exec > >(tee -a "$LOG_DIR/install_laravel_devbox.log") 2>&1

    parse_arguments "$@"
    show_intro_and_confirm
    get_user_preferences
    setup_variables
    initial_system_setup
    init_manifest
    manifest_add "MANIFEST_VERSION" "1"
    manifest_add "USER_NAME" "$USER_NAME"
    manifest_add "PROJECTS_DIR" "$PROJECTS_DIR"
    install_packages
    ensure_nginx_fastcgi_snippet
    for pkg in "${PACKAGES_INSTALLED_BY_SCRIPT[@]}"; do
        manifest_add "PACKAGE" "$pkg"
    done
    # Só define manualmente o padrão quando há múltiplas versões instaladas.
    if [ ${#PHP_VERSIONS_TO_INSTALL[@]} -gt 1 ]; then
        sudo update-alternatives --set php "/usr/bin/php${PHP_VERSION}"
    fi
    install_asdf_and_node
    ensure_www_data_membership
    configure_php_fpm
    configure_database
    install_composer
    install_helper_scripts
    manifest_add "SCRIPT" "$SCRIPTS_DIR/laravel-new"
    manifest_add "SCRIPT" "$SCRIPTS_DIR/laravel-import"
    manifest_add "SCRIPT" "$SCRIPTS_DIR/laravel-remove"
    manifest_add "SCRIPT" "$SCRIPTS_DIR/laravel-list"
    manifest_add "SCRIPT" "$SCRIPTS_DIR/laravel-php-switch"
    configure_shell
    install_additional_tools
    setup_backups
    manifest_add "SCRIPT" "$SCRIPTS_DIR/db-backup"
    manifest_add "CRON_MARKER" "db-backup"
    manifest_add "CONFIG_DIR" "$CONFIG_DIR"
    manifest_add "ASDF_DIR" "$USER_HOME/.asdf"
    manifest_add "REPOSITORY_FILE" "/etc/apt/sources.list.d/pgadmin4.list"
    save_devbox_config
    finalize_installation
}

# --- Ponto de Entrada do Script ---
main "$@"


