#!/bin/bash

# ==============================================================================
# Laravel Dev Box Uninstaller
# Versão: 3.3 (Corrige erro de digitação na chamada de função)
#
# Este script remove o ambiente e as ferramentas instaladas pelo
# script devbox-laravel-install.sh.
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
PROJECTS_DIR="$USER_HOME/Projetos" # Padrão que será sobrescrito se o ficheiro de configuração existir

# --- Listas de Itens a Remover ---
packages_to_remove=()
scripts_to_remove=()
nginx_files_to_remove=()
hosts_entries_to_remove=()
detected_projects=()
cronjob_exists=false
shell_config_exists=false
config_files_to_remove=()
mailpit_installed=false

# --- Funções de Log ---
info() { echo -e "${YELLOW}➜ $1${NC}"; }
success() { echo -e "${GREEN}✔ $1${NC}"; }
error() { echo -e "${RED}✖ $1${NC}"; }
warning() { echo -e "${RED}⚠️  $1${NC}"; }

# Reúne todos os componentes instalados
gather_items_to_remove() {
    # Limpa a lista de projetos antes de redetetar
    detected_projects=()
    
    # Lê o caminho dos projetos do ficheiro de configuração, se existir
    local paths_config_file="$USER_HOME/.config/devbox/paths.conf"
    if [ -f "$paths_config_file" ]; then
        source "$paths_config_file"
    fi

    local potential_packages=(
        nginx composer mariadb-server mysql-server postgresql
        phpmyadmin pgadmin4-web redis-server nodejs build-essential
    )
    installed_php_packages=$(dpkg-query -W -f='${Package}\n' 'php*' 2>/dev/null | grep -E 'php[0-9]\.[0-9]')
    potential_packages+=($installed_php_packages)

    for pkg in "${potential_packages[@]}"; do
        if dpkg-query -W -f='${Status}' "$pkg" 2>/dev/null | grep -q "ok installed"; then
            if [[ ! " ${packages_to_remove[@]} " =~ " ${pkg} " ]]; then
                packages_to_remove+=("$pkg")
            fi
        fi
    done

    # Detecta projetos Laravel existentes baseados nos ficheiros de configuração do Nginx
    if [ -d /etc/nginx/sites-available ]; then
        for conf_file in /etc/nginx/sites-available/*; do
            project_name=$(basename "$conf_file")
            # Ignora ficheiros de configuração padrão/ferramentas
            if [[ "$project_name" != "default" && "$project_name" != "_dashboard" && "$project_name" != "phpmyadmin" ]]; then
                if [ -f "$conf_file" ]; then
                    detected_projects+=("$project_name")
                fi
            fi
        done
    fi

    local potential_scripts=(
        laravel-new laravel-remove laravel-list db-backup laravel-php-switch
    )
    for script in "${potential_scripts[@]}"; do
        if [ -f "$SCRIPTS_DIR/$script" ]; then
            scripts_to_remove+=("$script")
        fi
    done

    for site in _dashboard phpmyadmin; do
        if [ -f "/etc/nginx/sites-enabled/$site" ]; then
            nginx_files_to_remove+=("/etc/nginx/sites-enabled/$site")
        fi
        if [ -f "/etc/nginx/sites-available/$site" ]; then
            nginx_files_to_remove+=("/etc/nginx/sites-available/$site")
        fi
    done

    if grep -q "pma.test" /etc/hosts; then hosts_entries_to_remove+=("pma.test"); fi
    if grep -q "projetos.test" /etc/hosts; then hosts_entries_to_remove+=("projetos.test"); fi

    if crontab -l -u "$USER_NAME" 2>/dev/null | grep -q 'db-backup'; then cronjob_exists=true; fi

    for rcfile in "$USER_HOME/.bashrc" "$USER_HOME/.zshrc"; do
        if [ -f "$rcfile" ] && grep -q '# Laravel Dev Box PATH' "$rcfile"; then
            shell_config_exists=true
            break
        fi
    done

    if [ -d "$USER_HOME/.config/devbox" ]; then
        config_files_to_remove+=("$USER_HOME/.config/devbox")
    fi
    if [ -f "/usr/local/bin/mailpit" ] || [ -f "/etc/systemd/system/mailpit.service" ]; then
        mailpit_installed=true
    fi
}

# Lida com projetos detetados de forma interativa
handle_detected_projects() {
    while [ ${#detected_projects[@]} -gt 0 ]; do
        clear
        warning "ATENÇÃO: Foram detetados projetos Laravel criados com este Dev Box!"
        echo "  É altamente recomendável removê-los para uma desinstalação limpa."
        echo ""
        info "Projetos detetados:"
        
        for i in "${!detected_projects[@]}"; do
            echo "  [$((i+1))] ${detected_projects[$i]}"
        done
        
        echo ""
        echo "O que deseja fazer?"
        read -p "Digite o número para remover, [t]odos, [c]ontinuar sem remover, ou [s]air: " choice

        case "$choice" in
            [sS])
                echo "❌ Desinstalação cancelada."
                exit 0
                ;;
            [cC])
                return # Sai da função e continua para o resumo principal
                ;;
            [tT])
                info "Removendo todos os projetos..."
                projects_to_remove_all=("${detected_projects[@]}")
                for project in "${projects_to_remove_all[@]}"; do
                    if [ -f "$SCRIPTS_DIR/laravel-remove" ]; then
                        sudo -u "$USER_NAME" "$SCRIPTS_DIR/laravel-remove" "$project"
                    else
                        warning "Script 'laravel-remove' não encontrado. Não é possível remover '$project'."
                        sleep 2
                    fi
                done
                gather_items_to_remove # Atualiza a lista de projetos
                ;;
            *)
                if [[ "$choice" =~ ^[0-9]+$ ]] && [ "$choice" -ge 1 ] && [ "$choice" -le ${#detected_projects[@]} ]; then
                    project_to_remove="${detected_projects[$((choice-1))]}"
                    info "Removendo projeto '$project_to_remove'..."
                    if [ -f "$SCRIPTS_DIR/laravel-remove" ]; then
                        sudo -u "$USER_NAME" "$SCRIPTS_DIR/laravel-remove" "$project_to_remove"
                    else
                         warning "Script 'laravel-remove' não encontrado. Não é possível remover '$project_to_remove'."
                         sleep 2
                    fi
                    gather_items_to_remove # Atualiza a lista de projetos
                else
                    echo ""
                    error "Opção inválida. Tente novamente."
                    sleep 2
                fi
                ;;
        esac
    done
}


# Mostra um resumo e pede confirmação
show_summary_and_confirm() {
    # Lida com projetos detetados de forma interativa
    if [ ${#detected_projects[@]} -gt 0 ]; then
        handle_detected_projects
    fi

    clear
    local items_found=false
    warning "Este script irá remover os seguintes componentes do Laravel Dev Box:"
    echo ""

    if [ ${#packages_to_remove[@]} -gt 0 ]; then
        echo "  - Pacotes de Software:"
        for pkg in "${packages_to_remove[@]}"; do echo "    - $pkg"; done
        items_found=true
    fi
    if [ ${#scripts_to_remove[@]} -gt 0 ]; then
        echo "  - Scripts de Ajuda:"
        for script in "${scripts_to_remove[@]}"; do echo "    - $(basename "$script")"; done
        items_found=true
    fi
    if [ "$mailpit_installed" = true ]; then echo "  - Aplicação Mailpit e serviço"; items_found=true; fi
    if [ ${#nginx_files_to_remove[@]} -gt 0 ]; then
        echo "  - Ficheiros do Nginx:"
        for file in "${nginx_files_to_remove[@]}"; do echo "    - $file"; done
        items_found=true
    fi
    if [ ${#hosts_entries_to_remove[@]} -gt 0 ]; then
        echo "  - Entradas no Ficheiro Hosts:"
        for entry in "${hosts_entries_to_remove[@]}"; do echo "    - $entry"; done
        items_found=true
    fi
    if [ "$cronjob_exists" = true ]; then echo "  - Agendamento de Backup (cronjob)"; items_found=true; fi
    if [ "$shell_config_exists" = true ]; then echo "  - Configuração do PATH no seu shell (.bashrc/.zshrc)"; items_found=true; fi
    if [ ${#config_files_to_remove[@]} -gt 0 ]; then
        echo "  - Ficheiros de Configuração:"
        for item in "${config_files_to_remove[@]}"; do echo "    - $item"; done
        items_found=true
    fi

    if [ "$items_found" = false ]; then
        success "✅ Nenhum componente do Laravel Dev Box encontrado. O sistema está limpo."
        exit 0
    fi

    echo ""
    read -p "Tem a certeza de que deseja remover todos os itens listados? (s/N): " -n 1 -r
    echo
    if [[ ! $REPLY =~ ^[Ss]$ ]]; then
        echo "❌ Desinstalação cancelada."
        exit 0
    fi
}

# Remove os virtual hosts do Nginx
remove_nginx_sites() {
    if [ ${#nginx_files_to_remove[@]} -gt 0 ] || [ ${#hosts_entries_to_remove[@]} -gt 0 ]; then
        info "Removendo configurações do Nginx e entradas do hosts..."
        for file in "${nginx_files_to_remove[@]}"; do
            rm -f "$file"
        done
        for entry in "${hosts_entries_to_remove[@]}"; do
            sed -i "/$entry/d" /etc/hosts
        done
        warning "As configurações de projetos individuais em /etc/nginx/sites-available não foram tocadas."
        if systemctl is-active --quiet nginx; then
            nginx -t && systemctl reload nginx
        fi
        success "Configurações do Nginx e do hosts removidas."
    fi
}

# Remove o agendamento de backup do cron
remove_cronjob() {
    if [ "$cronjob_exists" = true ]; then
        info "Removendo agendamento de backup do cron..."
        # Redireciona o stderr para /dev/null para ignorar a mensagem "no crontab"
        # e garante que o comando não bloqueie se não houver saída.
        (crontab -l -u "$USER_NAME" 2>/dev/null | grep -v 'db-backup') | crontab -u "$USER_NAME" -
        success "Agendamento do cron removido."
    fi
}

# Remove os scripts de ajuda
remove_helper_scripts() {
    if [ ${#scripts_to_remove[@]} -gt 0 ]; then
        info "Removendo scripts de ajuda..."
        for script in "${scripts_to_remove[@]}"; do
            rm -f "$script"
        done
        success "Scripts de ajuda removidos."
    fi
}

# Limpa o arquivo de configuração do shell
clean_shell_config() {
    if [ "$shell_config_exists" = true ]; then
        info "Limpando configurações do shell..."
        for rcfile in "$USER_HOME/.bashrc" "$USER_HOME/.zshrc"; do
            if [ -f "$rcfile" ]; then
                sed -i '/# Laravel Dev Box PATH/,+1d' "$rcfile"
            fi
        done
        success "Configurações do shell limpas."
    fi
}

# Remove ficheiros de configuração e outros
remove_config_files() {
    if [ ${#config_files_to_remove[@]} -gt 0 ]; then
        info "Removendo ficheiros de configuração..."
        for item in "${config_files_to_remove[@]}"; do
            rm -rf "$item"
        done
        success "Ficheiros de configuração removidos."
    fi
}

# Remove o Mailpit
remove_mailpit() {
    if [ "$mailpit_installed" = true ]; then
        info "Removendo Mailpit..."
        if systemctl is-active --quiet mailpit; then
            systemctl stop mailpit
            success "Serviço Mailpit parado."
        fi
        if systemctl is-enabled --quiet mailpit; then
            systemctl disable mailpit
            success "Serviço Mailpit desativado."
        fi
        rm -f /usr/local/bin/mailpit /etc/systemd/system/mailpit.service
        systemctl daemon-reload
        success "Mailpit removido com sucesso."
    fi
}

# Remove pacotes de software instalados pelo script
remove_packages() {
    if [ ${#packages_to_remove[@]} -gt 0 ]; then
        info "Removendo pacotes de software..."
        apt-get -qq purge -y "${packages_to_remove[@]}"
        apt-get -qq autoremove -y
        success "Pacotes removidos."
    fi
}

# Remove repositórios de software
remove_repositories() {
    info "Removendo repositórios PPA..."
    if [ -f /etc/apt/sources.list.d/ondrej-ubuntu-php-*.list ] || [ -f /etc/apt/sources.list.d/ondrej-ubuntu-php-*.sources ]; then
        add-apt-repository --remove -y ppa:ondrej/php > /dev/null 2>&1 || true
    fi
    rm -f /etc/apt/sources.list.d/pgadmin4.list
    rm -f /etc/apt/sources.list.d/nodesource.list
    apt-get -qq update
    success "Repositórios removidos."
}

# Pergunta sobre a remoção de diretórios de dados
remove_data_dirs() {
    info "Remoção de diretórios de dados do usuário..."
    warning "O script NÃO removerá diretórios com seus dados por padrão."

    for dir in "$PROJECTS_DIR" "$USER_HOME/logs"; do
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

    gather_items_to_remove
    show_summary_and_confirm

    remove_nginx_sites
    remove_cronjob
    remove_helper_scripts
    clean_shell_config
    remove_config_files
    remove_mailpit
    remove_repositories
    remove_packages
    remove_data_dirs

    echo
    success "✅ Ambiente Laravel Dev Box desinstalado com sucesso."
    info "Pode ser necessário reiniciar o seu terminal para que todas as alterações tenham efeito."
}

# --- Ponto de Entrada ---
main

