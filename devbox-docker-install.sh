#!/bin/bash

# ==============================================================================
# Laravel Dev Box (Docker) - Ambiente Containerizado para Laravel
#
# Configura templates Docker/Compose e comandos CLI para criar e gerenciar
# projetos Laravel isolados em containers sem instalar PHP/Nginx/DB no host.
# ==============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "$SCRIPT_DIR/lib/common.sh"

NON_INTERACTIVE=false
PHP_VERSION="8.4"
DB_PROFILE="mariadb"
DB_PASSWORD="root"
PROJECTS_DIR_INPUT=""
HTTP_PORT="8080"
ENABLE_REDIS=false
ENABLE_MAILPIT=false

error() { die "$1"; }

show_help() {
    echo "Uso: ./devbox-docker-install.sh [OPÇÕES]"
    echo ""
    echo "Opções para execução não interativa:"
    echo "  -y, --yes                Executa sem pedir confirmação."
    echo "  --php=<versão>           Define a versão do PHP no container (ex: 8.4, 8.3) [Padrão: 8.4]."
    echo "  --db=<nome>              Define o banco de dados (mariadb, mysql, postgres) [Padrão: mariadb]."
    echo "  --password=<senha>       Define a senha padrão do banco [Padrão: root]."
    echo "  --projects-dir=<caminho> Define a pasta dos projetos [Padrão: ~/Projetos]."
    echo "  --port=<porta>           Define a porta HTTP padrão [Padrão: 8080]."
    echo "  --redis                  Habilita Redis por padrão nos projetos."
    echo "  --mailpit                Habilita Mailpit por padrão nos projetos."
    echo "  --help                   Mostra esta mensagem de ajuda."
    exit 0
}

parse_arguments() {
    for arg in "$@"; do
        case "$arg" in
            --help) show_help ;;
            --php=*) PHP_VERSION="${arg#*=}" ;;
            --db=*)
                DB_PROFILE="${arg#*=}"
                case "$DB_PROFILE" in
                    mariadb | mysql | postgres) ;;
                    *) error "Valor inválido para --db. Use 'mariadb', 'mysql' ou 'postgres'." ;;
                esac
                ;;
            --password=*) DB_PASSWORD="${arg#*=}" ;;
            --projects-dir=*) PROJECTS_DIR_INPUT="${arg#*=}" ;;
            --port=*) HTTP_PORT="${arg#*=}" ;;
            --redis) ENABLE_REDIS=true ;;
            --mailpit) ENABLE_MAILPIT=true ;;
            -y | --yes) NON_INTERACTIVE=true ;;
            *) error "Opção desconhecida: $arg. Use --help para ver as opções." ;;
        esac
    done
}

check_prerequisites() {
    info "Verificando Docker e Docker Compose..."
    if ! command -v docker >/dev/null 2>&1; then
        error "Docker não encontrado. Instale o Docker Engine antes de continuar."
    fi
    if ! docker compose version >/dev/null 2>&1; then
        error "Plugin 'docker compose' não encontrado. Instale o docker-compose-plugin."
    fi
    success "Docker e Docker Compose disponíveis."
}

get_user_preferences() {
    if [ "$NON_INTERACTIVE" = true ]; then
        return
    fi

    echo "--- Configuração Padrão do Ambiente Containerizado ---"
    read -r -p "Versão padrão do PHP (ex: 8.4, 8.3) [Padrão: 8.4]: " input_php
    PHP_VERSION="${input_php:-8.4}"

    read -r -p "Banco de dados padrão (1: MariaDB, 2: MySQL, 3: PostgreSQL) [Padrão: 1]: " db_choice
    case "${db_choice:-1}" in
        1) DB_PROFILE="mariadb" ;;
        2) DB_PROFILE="mysql" ;;
        3) DB_PROFILE="postgres" ;;
        *) error "Opção de banco inválida." ;;
    esac

    read -r -sp "Senha padrão do banco [Padrão: root]: " input_pass
    echo
    DB_PASSWORD="${input_pass:-root}"

    read -r -p "Pasta padrão dos projetos [Padrão: $HOME/Projetos]: " input_dir
    PROJECTS_DIR_INPUT="${input_dir:-$HOME/Projetos}"

    read -r -p "Porta HTTP padrão [Padrão: 8080]: " input_port
    HTTP_PORT="${input_port:-8080}"

    read -r -p "Habilitar Redis por padrão? (s/N): " input_redis
    [[ "$input_redis" =~ ^[Ss]$ ]] && ENABLE_REDIS=true

    read -r -p "Habilitar Mailpit por padrão? (s/N): " input_mailpit
    [[ "$input_mailpit" =~ ^[Ss]$ ]] && ENABLE_MAILPIT=true
}

install_docker_devbox() {
    local config_dir="$HOME/.config/devbox"
    local templates_dest="$config_dir/docker-templates"
    local scripts_dir="$HOME/.local/bin"
    local projects_dir="${PROJECTS_DIR_INPUT:-$HOME/Projetos}"

    mkdir -p "$config_dir" "$templates_dest/nginx" "$scripts_dir" "$projects_dir"

    info "Copiando templates Docker para $templates_dest..."
    install -m 644 "$SCRIPT_DIR/templates/docker/Dockerfile" "$templates_dest/Dockerfile"
    install -m 644 "$SCRIPT_DIR/templates/docker/Dockerfile.prod" "$templates_dest/Dockerfile.prod"
    install -m 644 "$SCRIPT_DIR/templates/docker/compose.yaml" "$templates_dest/compose.yaml"
    install -m 644 "$SCRIPT_DIR/templates/docker/compose.prod.yaml" "$templates_dest/compose.prod.yaml"
    install -m 644 "$SCRIPT_DIR/templates/docker/nginx/default.conf" "$templates_dest/nginx/default.conf"
    install -m 644 "$SCRIPT_DIR/templates/docker/nginx/prod.conf" "$templates_dest/nginx/prod.conf"

    info "Salvando configuração em $config_dir/docker.conf..."
    cat >"$config_dir/docker.conf" <<EOF
PHP_VERSION="${PHP_VERSION}"
DB_PROFILE="${DB_PROFILE}"
DB_PASSWORD="${DB_PASSWORD}"
PROJECTS_DIR="${projects_dir}"
DEVBOX_HTTP_PORT="${HTTP_PORT}"
ENABLE_REDIS=${ENABLE_REDIS}
ENABLE_MAILPIT=${ENABLE_MAILPIT}
EOF
    chmod 600 "$config_dir/docker.conf"

    info "Instalando comando CLI em $scripts_dir/dbox..."
    install -m 755 "$SCRIPT_DIR/bin/dbox" "$scripts_dir/dbox"

    local rc_file="$HOME/.bashrc"
    if [[ "${SHELL:-}" == *"zsh"* ]]; then
        rc_file="$HOME/.zshrc"
    fi
    if ! grep -q 'Laravel Dev Box PATH' "$rc_file" 2>/dev/null; then
        # shellcheck disable=SC2016
        printf '\n# Laravel Dev Box PATH\nexport PATH="%s/.local/bin:$PATH"\n' "$HOME" >>"$rc_file"
    fi

    success "Laravel Dev Box (Docker) instalado com sucesso!"
    echo ""
    echo "Para criar seu primeiro projeto containerizado:"
    echo "  source $rc_file"
    echo "  dbox new meu-projeto"
}

main() {
    parse_arguments "$@"
    check_prerequisites
    get_user_preferences
    install_docker_devbox
}

main "$@"
