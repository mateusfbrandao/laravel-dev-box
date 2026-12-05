#!/bin/bash

# Utilitários compartilhados entre instalador e desinstalador do Laravel Dev Box.

# shellcheck disable=SC2034
GREEN='\033[0;32m'
# shellcheck disable=SC2034
YELLOW='\033[1;33m'
# shellcheck disable=SC2034
RED='\033[0;31m'
# shellcheck disable=SC2034
NC='\033[0m'
HOSTS_MANAGED_TAG="# devbox-managed"

info() { echo -e "${YELLOW}➜ $1${NC}"; }
success() { echo -e "${GREEN}✔ $1${NC}"; }
warning() { echo -e "${RED}⚠️  $1${NC}"; }
die() {
    echo -e "${RED}✖ $1${NC}"
    exit 1
}

ensure_host_entry() {
    local domain="$1"
    local managed_line="127.0.0.1    ${domain} ${HOSTS_MANAGED_TAG}"
    if grep -Eq "^[[:space:]]*127\\.0\\.0\\.1[[:space:]]+${domain}([[:space:]]|$)" /etc/hosts; then
        return 0
    fi
    echo "$managed_line" | tee -a /etc/hosts >/dev/null
}
