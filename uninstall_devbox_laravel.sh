#!/bin/bash

# ==============================================================================
# Laravel Dev Box Uninstaller
# Versão: 1.6 (Mostra um resumo do que será removido antes da confirmação)
#
# Este script remove o ambiente e as ferramentas instaladas pelo
# script install_devbox.sh.
# ==============================================================================

# --- Configurações Iniciais ---
set -euo pipefail

# --- Variáveis Globais e Cores ---
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
NC='\033[0m'
USER_NAME=${SUDO_USER:-$(whoami)}
USER_HOME=$(getent passwd "$USER_NAME" | cut -d: -f6)
SCRIPTS_DIR="$USER_HOME/.local/bin"

# Variáveis para armazenar os itens a serem removidos
PACKAGES_TO_REMOVE=()
SCRIPTS_TO_REMOVE=()
NGINX_FILES_TO_REMOVE=()
HOSTS_ENTRIES_TO_REMOVE=()
CRONJOB_EXISTS=false
SHELL_CONFIG_EXISTS=false

# --- Funções de Log ---
info() { echo -e "${YELLOW}➜ $1${NC}"; }
success() { echo -e "${GREEN}✔ $1${NC}"; }
error() { echo -e "${RED}✖ $1${NC}"; exit 1; }
warning() { echo -e "${RED}⚠️  $1${NC}"; }

# Verifica e reúne todos os componentes do Dev Box a serem removidos
gather_items_to_remove() {
    # Lista de pacotes específicos a verificar
    local packages_to_check=(
        nala nginx composer mailpit
        mariadb-server mariadb-client
        mysql-server mysql-client
        postgresql postgresql-client postgresql-contrib
        pgadmin4-web redis-server nodejs
    )
    for pkg in "${packages_to_check[@]}"; do
        if dpkg-query -W -f='${Status}' "$pkg" 2>/dev/null | grep -q "ok installed"; then
            PACKAGES_TO_REMOVE+=("$pkg")
        fi
    done
    local php_packages
    php_packages=$(dpkg-query -W -f='${Package}\n' 'php*' 2>/dev/null)
    if [ -n "$php_packages" ]; then
        PACKAGES_TO_REMOVE+=($php_packages)
    fi

    # Verifica scripts de ajuda
    local helper_scripts=("laravel-new" "laravel-remove" "laravel-list" "db-backup" "laravel-php-switch")
    for script in "${helper_scripts[@]}"; do
        if [ -f "$SCRIPTS_DIR/$script" ]; then
            SCRIPTS_TO_REMOVE+=("$SCRIPTS_DIR/$script")
        fi
    done

    # Verifica ficheiros de configuração do Nginx
    local nginx_files=("/etc/nginx/sites-enabled/_dashboard" "/etc/nginx/sites-enabled/phpmyadmin" "/etc/nginx/sites-available/_dashboard" "/etc/nginx/sites-available/phpmyadmin")
    for file in "${nginx_files[@]}"; do
        if [ -L "$file" ] || [ -f "$file" ]; then # Verifica se é ficheiro ou link simbólico
            NGINX_FILES_TO_REMOVE+=("$file")
        fi
    done

    # Verifica entradas no ficheiro hosts
    if grep -q "pma.test" /etc/hosts; then HOSTS_ENTRIES_TO_REMOVE+=("pma.test"); fi
    if grep -q "projetos.test" /etc/hosts; then HOSTS_ENTRIES_TO_REMOVE+=("projetos.test"); fi

    # Verifica o cronjob
    if (crontab -l -u "$USER_NAME" 2>/dev/null | grep -q 'db-backup'); then
        CRONJOB_EXISTS=true
    fi

    # Verifica a configuração do shell
    for rcfile in "$USER_HOME/.bashrc" "$USER_HOME/.zshrc"; do
        if [ -f "$rcfile" ] && grep -q '# Laravel Dev Box PATH' "$rcfile"; then
            SHELL_CONFIG_EXISTS=true
            break
        fi
    done
}

# Mostra o resumo e pede confirmação
show_summary_and_confirm() {
    clear
    warning "Este script irá remover o ambiente Laravel Dev Box do seu sistema."
    echo ""
    info "A verificar os componentes instalados..."
    
    gather_items_to_remove

    echo "--------------------------------------------------"
    echo "            RESUMO DA DESINSTALAÇÃO"
    echo "--------------------------------------------------"
    
    # Exibe os itens encontrados
    if [ ${#PACKAGES_TO_REMOVE[@]} -gt 0 ]; then
        info "Pacotes de software a serem removidos:"
        printf "  - %s\n" "${PACKAGES_TO_REMOVE[@]}"
    fi

    if [ ${#SCRIPTS_TO_REMOVE[@]} -gt 0 ]; then
        info "Scripts de ajuda a serem removidos:"
        printf "  - %s\n" "${SCRIPTS_TO_REMOVE[@]}"
    fi

    if [ ${#NGINX_FILES_TO_REMOVE[@]} -gt 0 ] || [ ${#HOSTS_ENTRIES_TO_REMOVE[@]} -gt 0 ]; then
        info "Configurações de Nginx e Hosts a serem removidas:"
        printf "  - Ficheiro: %s\n" "${NGINX_FILES_TO_REMOVE[@]}"
        printf "  - Entrada em /etc/hosts: %s\n" "${HOSTS_ENTRIES_TO_REMOVE[@]}"
    fi

    if $CRONJOB_EXISTS; then
        info "Agendamento de Tarefas (Cron):"
        echo "  - O agendamento de backup será removido."
    fi

    if $SHELL_CONFIG_EXISTS; then
        info "Configuração do Shell:"
        echo "  - As entradas do PATH serão removidas do(s) seu(s) ficheiro(s) de configuração."
    fi

    if [ ${#PACKAGES_TO_REMOVE[@]} -eq 0 ] && [ ${#SCRIPTS_TO_REMOVE[@]} -eq 0 ] && [ ${#NGINX_FILES_TO_REMOVE[@]} -eq 0 ] && ! $CRONJOB_EXISTS && ! $SHELL_CONFIG_EXISTS; then
        echo "--------------------------------------------------"
        success "✔ Nenhum componente do Laravel Dev Box foi encontrado. O sistema está limpo."
        exit 0
    fi
    echo "--------------------------------------------------"
    
    read -p "Tem a certeza de que deseja remover permanentemente os itens listados acima? (s/N): " -n 1 -r
    echo
    if [[ ! $REPLY =~ ^[Ss]$ ]]; then
        echo "❌ Desinstalação cancelada."
        exit 0
    fi
}


# Remove os virtual hosts do Nginx
remove_nginx_sites() {
    if [ ${#NGINX_FILES_TO_REMOVE[@]} -gt 0 ] || [ ${#HOSTS_ENTRIES_TO_REMOVE[@]} -gt 0 ]; then
        info "Removendo configurações do Nginx e do ficheiro hosts..."
        rm -f "${NGINX_FILES_TO_REMOVE[@]}"
        for entry in "${HOSTS_ENTRIES_TO_REMOVE[@]}"; do
            sed -i "/$entry/d" /etc/hosts
        done
        warning "As configurações de projetos individuais em /etc/nginx/sites-available não foram tocadas."
        nginx -t && systemctl reload nginx
        success "Configurações do Nginx removidas."
    fi
}

# Remove o agendamento de backup do cron
remove_cronjob() {
    if $CRONJOB_EXISTS; then
        info "Removendo agendamento de backup do cron..."
        (crontab -l -u "$USER_NAME" 2>/dev/null | grep -v 'db-backup' | crontab -u "$USER_NAME" -) || true
        success "Agendamento do cron removido."
    fi
}

# Remove os scripts de ajuda
remove_helper_scripts() {
    if [ ${#SCRIPTS_TO_REMOVE[@]} -gt 0 ]; then
        info "Removendo scripts de ajuda..."
        rm -f "${SCRIPTS_TO_REMOVE[@]}"
        success "Scripts de ajuda removidos."
    fi
}

# Limpa o arquivo de configuração do shell
clean_shell_config() {
    if $SHELL_CONFIG_EXISTS; then
        info "Limpando configurações do shell..."
        for rcfile in "$USER_HOME/.bashrc" "$USER_HOME/.zshrc"; do
            if [ -f "$rcfile" ]; then
                sed -i '/# Laravel Dev Box PATH/,+2d' "$rcfile"
            fi
        done
        success "Configurações do shell limpas."
    fi
}

# Remove pacotes de software instalados pelo script
remove_packages() {
    if [ ${#PACKAGES_TO_REMOVE[@]} -gt 0 ]; then
        info "Removendo pacotes de software..."
        apt purge --auto-remove -y "${PACKAGES_TO_REMOVE[@]}"
        success "Pacotes removidos."
    fi
}


# Remove repositórios de software
remove_repositories() {
    info "Removendo repositórios de software..."
    # Remove o PPA do PHP se existir
    if grep -q -R "^deb .*ondrej/php" /etc/apt/sources.list.d/ 2>/dev/null; then
        add-apt-repository --remove -y ppa:ondrej/php > /dev/null 2>&1 || true
    fi
    
    # Remove o repositório do pgAdmin4 se existir
    rm -f /etc/apt/sources.list.d/pgadmin4.list /usr/share/keyrings/packages-pgadmin-org.gpg
    
    # Remove o repositório do NodeSource se existir
    rm -f /etc/apt/sources.list.d/nodesource.list
    
    apt-get update
    success "Repositórios removidos."
}

# Pergunta sobre a remoção de diretórios de dados
remove_data_dirs() {
    info "Remoção de diretórios de dados do usuário..."
    warning "O script NÃO removerá diretórios com seus dados por padrão."
    
    for dir in "$USER_HOME/Projetos" "$USER_HOME/logs"; do
        if [ -d "$dir" ]; then
            read -p "Deseja remover o diretório '$dir' e todo o seu conteúdo? (s/N): " -n 1 -r
            echo
            if [[ $REPLY =~ ^[Ss]$ ]]; then
                rm -rf "$dir"
                success "Diretório '$dir' removido."
            else
                info "Diretório '$dir' mantido."
            fi
        fi
    done
}

# --- Função Principal (Main) ---
main() {
    if [ "$(id -u)" -ne "0" ]; then error "Este script precisa ser executado como root."; fi
    
    show_summary_and_confirm
    
    remove_nginx_sites
    remove_cronjob
    remove_helper_scripts
    clean_shell_config
    remove_repositories
    remove_packages
    remove_data_dirs

    echo
    success "✅ Ambiente Laravel Dev Box desinstalado com sucesso."
    info "Pode ser necessário reiniciar o seu terminal para que todas as alterações tenham efeito."
}

# --- Ponto de Entrada ---
main

