#!/bin/bash

# ==============================================================================
# Laravel Dev Box Uninstaller
# Versão: 3.7 (Desinstalação segura via manifesto)
#
# Este script remove o ambiente e as ferramentas instaladas pelo
# script devbox-laravel-install.sh.
# ==============================================================================

# --- Configurações Iniciais ---
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "$SCRIPT_DIR/lib/common.sh"

# --- Variáveis Globais ---
USER_NAME=${SUDO_USER:-$(whoami)}
USER_HOME=$(getent passwd "$USER_NAME" | cut -d: -f6)
SCRIPTS_DIR="$USER_HOME/.local/bin"
PROJECTS_DIR="$USER_HOME/Projetos" # Padrão que será sobrescrito se o ficheiro de configuração existir
MANIFEST_FILE="$USER_HOME/.config/devbox/install.manifest"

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
asdf_installed=false
PURGE_STACK_PACKAGES=false
PURGE_STACK_EXPLICIT=false
core_packages_to_remove=()

# --- Funções de Log ---
error() { echo -e "${RED}✖ $1${NC}"; }

array_contains() {
    local needle="$1"
    shift
    local item
    for item in "$@"; do
        if [ "$item" = "$needle" ]; then
            return 0
        fi
    done
    return 1
}

show_help() {
    echo "Uso: sudo ./devbox-laravel-uninstall.sh [OPÇÕES]"
    echo ""
    echo "Opções:"
    echo "  --purge-stack       Faz purge também de PHP, Nginx, phpMyAdmin/pgAdmin e banco instalado."
    echo "  --no-purge-stack    Não faz purge da stack principal."
    echo "  --help              Mostra esta mensagem de ajuda."
    exit 0
}

parse_arguments() {
    for arg in "$@"; do
        case "$arg" in
            --help) show_help ;;
            --purge-stack)
                PURGE_STACK_PACKAGES=true
                PURGE_STACK_EXPLICIT=true
                ;;
            --no-purge-stack)
                PURGE_STACK_PACKAGES=false
                PURGE_STACK_EXPLICIT=true
                ;;
            *)
                error "Opção desconhecida: $arg. Use --help para ver as opções."
                exit 1
                ;;
        esac
    done
}

collect_core_packages() {
    core_packages_to_remove=()
    local core_candidates=(
        nginx phpmyadmin pgadmin4-web mariadb-server mysql-server postgresql postgresql-contrib
    )
    local pkg
    for pkg in "${core_candidates[@]}"; do
        if dpkg-query -W -f='${Status}' "$pkg" 2>/dev/null | grep -q "ok installed"; then
            core_packages_to_remove+=("$pkg")
        fi
    done

    # Para evitar remoções agressivas, só inclui pacotes PHP já detectados
    # no fluxo (tipicamente vindos do manifesto do Dev Box).
    for pkg in "${packages_to_remove[@]}"; do
        if [[ "$pkg" =~ ^php[0-9]+\.[0-9]+ ]] && ! array_contains "$pkg" "${core_packages_to_remove[@]}"; then
            core_packages_to_remove+=("$pkg")
        fi
    done
}

resolve_stack_purge_choice() {
    if [ ${#core_packages_to_remove[@]} -eq 0 ]; then
        return
    fi

    if [ "$PURGE_STACK_EXPLICIT" = false ]; then
        read -p "Deseja fazer purge da stack principal (PHP, Nginx, phpMyAdmin/pgAdmin e banco)? (s/N): " -n 1 -r
        echo
        if [[ $REPLY =~ ^[Ss]$ ]]; then
            PURGE_STACK_PACKAGES=true
        else
            PURGE_STACK_PACKAGES=false
        fi
    fi

    if [ "$PURGE_STACK_PACKAGES" = true ]; then
        local pkg
        for pkg in "${core_packages_to_remove[@]}"; do
            if ! array_contains "$pkg" "${packages_to_remove[@]}"; then
                packages_to_remove+=("$pkg")
            fi
        done
        info "Purge da stack principal ativado."
    fi
}

# Reúne todos os componentes instalados
gather_items_to_remove() {
    packages_to_remove=()
    scripts_to_remove=()
    nginx_files_to_remove=()
    hosts_entries_to_remove=()
    detected_projects=()
    config_files_to_remove=()
    cronjob_exists=false
    shell_config_exists=false
    mailpit_installed=false
    asdf_installed=false

    # Limpa a lista de projetos antes de redetetar
    detected_projects=()

    # Lê o caminho dos projetos do ficheiro de configuração, se existir
    local paths_config_file="$USER_HOME/.config/devbox/paths.conf"
    if [ -f "$paths_config_file" ]; then
        # shellcheck source=/dev/null
        source "$paths_config_file"
    fi

    if [ -f "$MANIFEST_FILE" ]; then
        while IFS='|' read -r entry_type entry_value; do
            [ -n "${entry_type}" ] || continue
            [[ "$entry_type" =~ ^# ]] && continue
            case "$entry_type" in
                PACKAGE) packages_to_remove+=("$entry_value") ;;
                SCRIPT) scripts_to_remove+=("$entry_value") ;;
                NGINX_FILE) nginx_files_to_remove+=("$entry_value") ;;
                HOST_ENTRY) hosts_entries_to_remove+=("$entry_value") ;;
                CRON_MARKER)
                    if crontab -l -u "$USER_NAME" 2>/dev/null | grep -q "$entry_value"; then
                        cronjob_exists=true
                    fi
                    ;;
                MAILPIT)
                    if [ "$entry_value" = "true" ]; then
                        mailpit_installed=true
                    fi
                    ;;
                CONFIG_DIR)
                    config_files_to_remove+=("$entry_value")
                    ;;
                ASDF_DIR)
                    if [ -d "$entry_value" ]; then
                        asdf_installed=true
                    fi
                    ;;
            esac
        done <"$MANIFEST_FILE"
    else
        warning "Manifesto de instalação não encontrado. Entrando em modo conservador."
    fi

    collect_core_packages

    # Detecta projetos Laravel existentes baseados nos ficheiros de configuração do Nginx
    for conf_file in /etc/nginx/conf.d/*.conf /etc/nginx/sites-available/*; do
        [ -f "$conf_file" ] || continue
        project_name="$(basename "$conf_file")"
        project_name="${project_name%.conf}"
        # Ignora ficheiros de configuração padrão/ferramentas
        if [[ "$project_name" != "default" && "$project_name" != "_dashboard" && "$project_name" != "phpmyadmin" ]]; then
            detected_projects+=("$project_name")
        fi
    done

    # Compatibilidade para estruturas sem *.conf em conf.d
    if [ "${#detected_projects[@]}" -eq 0 ] && [ -d /etc/nginx/sites-available ]; then
        for conf_file in /etc/nginx/sites-available/*; do
            [ -f "$conf_file" ] || continue
            project_name=$(basename "$conf_file")
            # Ignora ficheiros de configuração padrão/ferramentas
            if [[ "$project_name" != "default" && "$project_name" != "_dashboard" && "$project_name" != "phpmyadmin" ]]; then
                detected_projects+=("$project_name")
            fi
        done
    fi

    local fallback_scripts=(
        "$SCRIPTS_DIR/laravel-new" "$SCRIPTS_DIR/laravel-remove" "$SCRIPTS_DIR/laravel-list"
        "$SCRIPTS_DIR/db-backup" "$SCRIPTS_DIR/laravel-php-switch"
    )
    for script in "${fallback_scripts[@]}"; do
        if [ -f "$script" ] && ! array_contains "$script" "${scripts_to_remove[@]}"; then
            scripts_to_remove+=("$script")
        fi
    done

    for site in _dashboard phpmyadmin; do
        if [ -f "/etc/nginx/conf.d/${site}.conf" ] && ! array_contains "/etc/nginx/conf.d/${site}.conf" "${nginx_files_to_remove[@]}"; then
            nginx_files_to_remove+=("/etc/nginx/conf.d/${site}.conf")
        fi
        if [ -f "/etc/nginx/sites-enabled/$site" ] && ! array_contains "/etc/nginx/sites-enabled/$site" "${nginx_files_to_remove[@]}"; then
            nginx_files_to_remove+=("/etc/nginx/sites-enabled/$site")
        fi
        if [ -f "/etc/nginx/sites-available/$site" ] && ! array_contains "/etc/nginx/sites-available/$site" "${nginx_files_to_remove[@]}"; then
            nginx_files_to_remove+=("/etc/nginx/sites-available/$site")
        fi
    done

    if grep -Eq "^[[:space:]]*127\\.0\\.0\\.1[[:space:]]+pma\\.test[[:space:]]+# devbox-managed[[:space:]]*$" /etc/hosts && ! array_contains "pma.test" "${hosts_entries_to_remove[@]}"; then hosts_entries_to_remove+=("pma.test"); fi
    if grep -Eq "^[[:space:]]*127\\.0\\.0\\.1[[:space:]]+projetos\\.test[[:space:]]+# devbox-managed[[:space:]]*$" /etc/hosts && ! array_contains "projetos.test" "${hosts_entries_to_remove[@]}"; then hosts_entries_to_remove+=("projetos.test"); fi
    if [ "$cronjob_exists" = false ] && crontab -l -u "$USER_NAME" 2>/dev/null | grep -q 'db-backup'; then cronjob_exists=true; fi

    for rcfile in "$USER_HOME/.bashrc" "$USER_HOME/.zshrc"; do
        if [ -f "$rcfile" ] && (grep -q '# Laravel Dev Box PATH' "$rcfile" || grep -q 'asdf.sh' "$rcfile"); then
            shell_config_exists=true
            break
        fi
    done

    if [ -d "$USER_HOME/.config/devbox" ] && ! array_contains "$USER_HOME/.config/devbox" "${config_files_to_remove[@]}"; then
        config_files_to_remove+=("$USER_HOME/.config/devbox")
    fi
    if [ -f "/usr/local/bin/mailpit" ] || [ -f "/etc/systemd/system/mailpit.service" ]; then
        mailpit_installed=true
    fi
    if [ -d "$USER_HOME/.asdf" ]; then
        asdf_installed=true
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
            echo "  [$((i + 1))] ${detected_projects[$i]}"
        done

        echo ""
        echo "O que deseja fazer?"
        read -r -p "Digite o número para remover, [t]odos, [c]ontinuar sem remover, ou [s]air: " choice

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
                    project_to_remove="${detected_projects[$((choice - 1))]}"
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
    resolve_stack_purge_choice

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
    if [ "$asdf_installed" = true ]; then
        echo "  - asdf (Version Manager) e todas as ferramentas instaladas por ele"
        items_found=true
    fi
    if [ ${#scripts_to_remove[@]} -gt 0 ]; then
        echo "  - Scripts de Ajuda:"
        for script in "${scripts_to_remove[@]}"; do echo "    - $script"; done
        items_found=true
    fi
    if [ "$mailpit_installed" = true ]; then
        echo "  - Aplicação Mailpit e serviço"
        items_found=true
    fi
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
    if [ "$cronjob_exists" = true ]; then
        echo "  - Agendamento de Backup (cronjob)"
        items_found=true
    fi
    if [ "$shell_config_exists" = true ]; then
        echo "  - Configuração do PATH e asdf no seu shell (.bashrc/.zshrc)"
        items_found=true
    fi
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
            sed -i "\|^[[:space:]]*127\\.0\\.0\\.1[[:space:]]\\+${entry}[[:space:]]\\+# devbox-managed[[:space:]]*$|d" /etc/hosts
        done
        warning "As configurações de projetos individuais do Nginx não foram tocadas."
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
        local tmp_cron
        tmp_cron="$(mktemp)"
        if crontab -l -u "$USER_NAME" >"$tmp_cron" 2>/dev/null; then
            sed -i '/db-backup/d' "$tmp_cron"
            if [ -s "$tmp_cron" ]; then
                crontab -u "$USER_NAME" "$tmp_cron"
            else
                crontab -u "$USER_NAME" -r 2>/dev/null || true
            fi
        fi
        rm -f "$tmp_cron"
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
                # Remove a linha do PATH do Dev Box
                sed -i '/# Laravel Dev Box PATH/,+1d' "$rcfile"
                # Remove o bloco de inicialização do asdf
                sed -i '/# ASDF Version Manager/,+1d' "$rcfile"
            fi
        done
        success "Configurações do shell limpas."
    fi
}

# Remove o asdf
remove_asdf() {
    if [ "$asdf_installed" = true ]; then
        info "Removendo asdf..."
        rm -rf "$USER_HOME/.asdf"
        success "Diretório asdf ($USER_HOME/.asdf) removido."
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
    if compgen -G "/etc/apt/sources.list.d/ondrej-ubuntu-php-*.list" >/dev/null || compgen -G "/etc/apt/sources.list.d/ondrej-ubuntu-php-*.sources" >/dev/null; then
        add-apt-repository --remove -y ppa:ondrej/php >/dev/null 2>&1 || true
    fi
    if [ -f /etc/apt/sources.list.d/pgadmin4.list ]; then
        rm -f /etc/apt/sources.list.d/pgadmin4.list
    fi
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
                if [ "$dir" = "$PROJECTS_DIR" ]; then
                    local unexpected_entries=()
                    local entry_name=""
                    local entry_path=""
                    shopt -s nullglob dotglob
                    for entry_path in "$PROJECTS_DIR"/*; do
                        entry_name="$(basename "$entry_path")"
                        case "$entry_name" in
                            _dashboard | Backups) ;;
                            *)
                                unexpected_entries+=("$entry_name")
                                ;;
                        esac
                    done
                    shopt -u nullglob dotglob

                    if [ ${#unexpected_entries[@]} -gt 0 ]; then
                        warning "Diretório '$PROJECTS_DIR' contém itens fora do escopo do Dev Box e não será removido:"
                        for entry_name in "${unexpected_entries[@]}"; do
                            echo "  - $entry_name"
                        done
                        info "Diretório '$PROJECTS_DIR' mantido para proteger os seus ficheiros."
                        continue
                    fi
                fi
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
    if [ "$(id -u)" -ne "0" ]; then error "Este script precisa ser executado como root (sudo)."; fi

    parse_arguments "$@"
    gather_items_to_remove
    show_summary_and_confirm

    remove_nginx_sites
    remove_cronjob
    remove_helper_scripts
    clean_shell_config
    remove_asdf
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
main "$@"
