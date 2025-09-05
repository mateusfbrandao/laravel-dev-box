#!/bin/bash

# ==============================================================================
# Laravel Dev Box Uninstaller
# Versão: 1.3 (Adicionado suporte para remoção do NodeJS)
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

# --- Funções de Log ---
info() { echo -e "${YELLOW}➜ $1${NC}"; }
success() { echo -e "${GREEN}✔ $1${NC}"; }
error() { echo -e "${RED}✖ $1${NC}"; exit 1; }
warning() { echo -e "${RED}⚠️  $1${NC}"; }

# Pede confirmação antes de executar
confirm_uninstallation() {
    clear
    warning "Este script irá remover o ambiente Laravel Dev Box do seu sistema."
    echo "Isto inclui pacotes de software, arquivos de configuração, scripts de ajuda e o agendamento de backup."
    echo ""
    read -p "Tem certeza de que deseja continuar? (s/N): " -n 1 -r
    echo
    if [[ ! $REPLY =~ ^[Ss]$ ]]; then
        echo "❌ Desinstalação cancelada."
        exit 0
    fi
}

# Remove os virtual hosts do Nginx
remove_nginx_sites() {
    info "Removendo configurações do Nginx (Dashboard e DB Admin)..."
    rm -f /etc/nginx/sites-enabled/_dashboard /etc/nginx/sites-enabled/phpmyadmin
    rm -f /etc/nginx/sites-available/_dashboard /etc/nginx/sites-available/phpmyadmin
    sed -i '/pma.test/d' /etc/hosts
    sed -i '/projetos.test/d' /etc/hosts
    warning "As configurações de projetos individuais em /etc/nginx/sites-available não foram tocadas."
    nginx -t && systemctl reload nginx
    success "Configurações do Nginx removidas."
}

# Remove o agendamento de backup do cron
remove_cronjob() {
    info "Removendo agendamento de backup do cron..."
    (crontab -l -u "$USER_NAME" 2>/dev/null | grep -v 'db-backup' | crontab -u "$USER_NAME" -) || true
    success "Agendamento do cron removido."
}

# Remove os scripts de ajuda
remove_helper_scripts() {
    info "Removendo scripts de ajuda de $SCRIPTS_DIR..."
    rm -f "$SCRIPTS_DIR/laravel-new" \
          "$SCRIPTS_DIR/laravel-remove" \
          "$SCRIPTS_DIR/laravel-list" \
          "$SCRIPTS_DIR/db-backup" \
          "$SCRIPTS_DIR/laravel-php-switch"
    success "Scripts de ajuda removidos."
}

# Limpa o arquivo de configuração do shell
clean_shell_config() {
    info "Limpando configurações do shell..."
    for rcfile in "$USER_HOME/.bashrc" "$USER_HOME/.zshrc"; do
        if [ -f "$rcfile" ]; then
            sed -i '/# Laravel Dev Box PATH/,+2d' "$rcfile"
        fi
    done
    success "Configurações do shell limpas."
}

# Remove pacotes de software instalados pelo script
remove_packages() {
    info "Removendo pacotes de software..."
    warning "A lista a seguir é uma estimativa dos pacotes instalados."
    PACKAGES_TO_REMOVE=(
        nala nginx composer mailpit 'php*'
        mariadb-server mariadb-client
        mysql-server mysql-client
        postgresql postgresql-client postgresql-contrib
        pgadmin4-web redis-server nodejs
    )
    apt-get purge --auto-remove -y "${PACKAGES_TO_REMOVE[@]}"
    success "Pacotes removidos."
}

# Remove repositórios de software
remove_repositories() {
    info "Removendo repositórios de software..."
    add-apt-repository --remove -y ppa:ondrej/php > /dev/null 2>&1 || true
    rm -f /etc/apt/sources.list.d/pgadmin4.list /usr/share/keyrings/packages-pgadmin-org.gpg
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
    
    confirm_uninstallation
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

