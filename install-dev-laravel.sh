#!/bin/bash
# =============================================
# Laravel Dev Box - Ambiente completo para Ubuntu 24.04
# Autor: Seu Nome
# GitHub: github.com/seu-usuario/laravel-dev-box
# =============================================

exec > >(tee -a "$HOME/logs/install_laravel.log") 2>&1
set -euo pipefail

echo "🚀 Iniciando instalação do Ambiente Laravel Dev Box"
echo "Este script instalará:"
echo "  - PHP 8.3, Nginx, MySQL, Composer"
echo "  - Ferramentas: laravel-new, laravel-remove, laravel-list"
echo "  - Dashboard, HTTPS (mkcert), Mailpit, Backups"
echo "--------------------------------------------------"

read -p "Continuar? (s/N): " -n 1 -r
echo
if [[ ! $REPLY =~ ^[Ss]$ ]]; then
    echo "❌ Instalação cancelada."
    exit 1
fi

# Variáveis
USER_NAME=$(whoami)
USER_HOME="/home/$USER_NAME"
PROJECTS_DIR="$USER_HOME/Projetos/PHP"
SCRIPTS_DIR="$USER_HOME/scripts"
MYSQL_ROOT_PASS="root123"  # ⚠️ Altere se quiser
PHP_VERSION="8.3"

# Função: executa com sudo se necessário
run() {
    echo "🔧 $1"
    shift
    sudo -u root bash -c "$*"
}

# Atualizar sistema
echo "📦 Atualizando sistema..."
sudo apt update && sudo apt upgrade -y

# Instalar dependências
echo "📥 Instalando dependências principais..."
sudo apt install -y \
    nginx \
    mysql-server \
    php$PHP_VERSION-fpm \
    php$PHP_VERSION-cli \
    php$PHP_VERSION-mysql \
    php$PHP_VERSION-curl \
    php$PHP_VERSION-mbstring \
    php$PHP_VERSION-xml \
    php$PHP_VERSION-bcmath \
    php$PHP_VERSION-gd \
    php$PHP_VERSION-zip \
    php$PHP_VERSION-intl \
    composer \
    git \
    wget \
    curl \
    unzip \
    libnss3-tools \
    vim

# Configurar MySQL
echo "🔐 Configurando MySQL..."
sudo mysql -e "ALTER USER 'root'@'localhost' IDENTIFIED BY '$MYSQL_ROOT_PASS';"
sudo mysql -e "DELETE FROM mysql.user WHERE User='';"
sudo mysql -e "DELETE FROM mysql.user WHERE User='root' AND Host NOT IN ('localhost', '127.0.0.1');"
sudo mysql -e "DROP DATABASE IF EXISTS test;"
sudo mysql -e "FLUSH PRIVILEGES;"

# Habilitar serviços
sudo systemctl enable nginx
sudo systemctl enable php$PHP_VERSION-fpm
sudo systemctl enable mysql
sudo systemctl start nginx
sudo systemctl start php$PHP_VERSION-fpm
sudo systemctl start mysql

# Criar diretórios
mkdir -p "$PROJECTS_DIR" "$SCRIPTS_DIR" "$USER_HOME/Backups/MySQL" "$USER_HOME/logs"

# Scripts principais
cat > "$SCRIPTS_DIR/laravel-new" << 'EOF'
#!/bin/bash
PROJECT_NAME=$1
USER_NAME=$(whoami)
PROJECT_DIR="/home/$USER_NAME/Projetos/PHP/$PROJECT_NAME"
DOMAIN="$PROJECT_NAME.test"
NGINX_CONF="/etc/nginx/sites-available/$PROJECT_NAME"
PHP_VERSION="php8.3-fpm"

if [ -z "$PROJECT_NAME" ]; then
    echo "❌ Uso: laravel-new <nome>"
    exit 1
fi

if [ -d "$PROJECT_DIR" ]; then
    echo "❌ Já existe: $PROJECT_DIR"
    exit 1
fi

echo "🚀 Criando $PROJECT_NAME..."
cd /home/$USER_NAME/Projetos/PHP
composer create-project laravel/laravel $PROJECT_NAME

sudo chown -R $USER_NAME:www-data $PROJECT_DIR
sudo chmod -R 755 /home/$USER_NAME
sudo chmod -R 755 $PROJECT_DIR
sudo chmod -R 775 $PROJECT_DIR/storage $PROJECT_DIR/bootstrap/cache

sudo tee $NGINX_CONF << EOFF
server {
    listen 80;
    server_name $DOMAIN;
    root $PROJECT_DIR/public;
    index index.html index.htm index.php;

    charset utf-8;

    location / {
        try_files \$uri \$uri/ /index.php?\$query_string;
    }

    location ~ \\.php$ {
        include snippets/fastcgi-php.conf;
        fastcgi_pass unix:/run/php/$PHP_VERSION.sock;
        fastcgi_index index.php;
        fastcgi_param SCRIPT_FILENAME \$realpath_root\$fastcgi_script_name;
        include fastcgi_params;
    }
    location ~ /\\.(?!well-known).* {
        deny all;
    }
}
EOFF

sudo ln -sf $NGINX_CONF /etc/nginx/sites-enabled/
grep -q "$DOMAIN" /etc/hosts || echo "127.0.0.1   $DOMAIN" | sudo tee -a /etc/hosts
sudo nginx -t && sudo systemctl reload nginx
cd $PROJECT_DIR && php artisan key:generate
echo "✅ Acesse: http://$DOMAIN"
EOF

cat > "$SCRIPTS_DIR/laravel-remove" << 'EOF'
#!/bin/bash
PROJECT_NAME=$1
DOMAIN="$PROJECT_NAME.test"
NGINX_LINK="/etc/nginx/sites-enabled/$PROJECT_NAME"

if [ -z "$PROJECT_NAME" ]; then
    echo "❌ Uso: laravel-remove <nome>"
    exit 1
fi

if [ -L "$NGINX_LINK" ]; then
    sudo rm "$NGINX_LINK"
    sudo nginx -t && sudo systemctl reload nginx
    sudo sed -i "/$DOMAIN/d" /etc/hosts
    echo "✅ Site removido: $DOMAIN"
fi

echo -n "Apagar arquivos? (s/N): "
read CONFIRM
if [[ "$CONFIRM" =~ ^[Ss]$ ]]; then
    rm -rf "/home/$(whoami)/Projetos/PHP/$PROJECT_NAME"
    echo "🗑️ Projeto apagado."
fi
EOF

cat > "$SCRIPTS_DIR/laravel-list" << 'EOF'
#!/bin/bash
echo "📁 Projetos:"
for d in /home/$(whoami)/Projetos/PHP/*/; do
    name=$(basename "$d")
    if [ -f "$d/artisan" ]; then
        https=""
        [ -f "$d/$name.test.pem" ] && https=" 🔐 https://$name.test"
        echo "✅ $name → http://$name.test $https"
    fi
done
EOF

# Permissões
chmod +x "$SCRIPTS_DIR/"laravel-*

# PATH
grep -q "scripts" "$USER_HOME/.bashrc" || echo 'export PATH="$HOME/scripts:$PATH"' >> "$USER_HOME/.bashrc"

# Auto-complete
cat >> "$USER_HOME/.bashrc" << 'EOF'

# Auto-complete laravel-*
_laravel_commands() {
    local cur="${COMP_WORDS[COMP_CWORD]}"
    COMPREPLY=( $(compgen -W "new remove list" -- ${cur}) )
}
complete -F _laravel_commands laravel-new
complete -F _laravel_commands laravel-remove
complete -F _laravel_commands laravel-list
EOF

# Dashboard
mkdir -p "$PROJECTS_DIR/_dashboard/public"
cat > "$PROJECTS_DIR/_dashboard/public/index.php" << 'EOF'
<?php
$projectsDir = '/home/' . get_current_user() . '/Projetos/PHP';
$projects = [];
foreach (scandir($projectsDir) as $item) {
    $path = "$projectsDir/$item";
    if ($item !== '.' && $item !== '..' && is_dir($path) && file_exists("$path/artisan")) {
        $projects[] = ['name' => $item, 'http' => "http://$item.test", 'https' => file_exists("$path/$item.test.pem")];
    }
}
?>
<!DOCTYPE html>
<html>
<head><title>Meus Projetos</title><style>body{font-family:sans-serif;max-width:800px;margin:auto;padding:2rem}a{margin-right:1rem}</style></head>
<body><h1>🚀 Meus Projetos Laravel</h1>
<?php foreach($projects as $p): ?>
    <p><b><?= $p['name'] ?></b> —
    <a href="<?= $p['http'] ?>" target="_blank">🌐 HTTP</a>
    <?php if($p['https']): ?><a href="https://<?= $p['name'] ?>.test" target="_blank">🔐 HTTPS</a><?php endif; ?>
    </p>
<?php endforeach; ?>
</body>
</html>
EOF

# Dashboard Nginx
sudo tee "/etc/nginx/sites-available/_dashboard" << EOF
server {
    listen 80;
    server_name projetos.test;
    root $PROJECTS_DIR/_dashboard/public;
    index index.php;
    location ~ \\.php$ {
        include snippets/fastcgi-php.conf;
        fastcgi_pass unix:/run/php/php8.3-fpm.sock;
    }
}
EOF
sudo ln -sf "/etc/nginx/sites-available/_dashboard" "/etc/nginx/sites-enabled/"
# Verifica se a linha já existe antes de adicionar
if ! grep -q "projetos.test" /etc/hosts; then
    echo "127.0.0.1   projetos.test" | sudo tee -a /etc/hosts > /dev/null
    echo "✅ projetos.test adicionado ao /etc/hosts"
else
    echo "ℹ️  projetos.test já está no /etc/hosts"
fi

# Baixar e instalar mkcert manualmente
wget -qO mkcert https://github.com/FiloSottile/mkcert/releases/download/v1.4.4/mkcert-v1.4.4-linux-amd64
sudo chmod +x mkcert
sudo mv mkcert /usr/local/bin/
mkcert -install

# Mailpit
echo "🔧 Instalando Mailpit..."
sudo sh < <(curl -sL https://raw.githubusercontent.com/axllent/mailpit/develop/install.sh)

echo "🔧 Configurando serviço Mailpit..."
sudo tee "/etc/systemd/system/mailpit.service" > /dev/null << EOF
[Unit]
Description=Mailpit
After=network.target
[Service]
Type=simple
User=$USER_NAME
ExecStart=/usr/local/bin/mailpit -l :8025 --smtp-port 1025
Restart=always
[Install]
WantedBy=multi-user.target
EOF

sudo systemctl enable mailpit
sudo systemctl start mailpit

# Backup Script
cat > "$SCRIPTS_DIR/db-backup" << 'EOF'
#!/bin/bash
BACKUP_DIR="$HOME/Backups/MySQL"
DATE=$(date +"%Y-%m-%d_%H-%M")
mkdir -p "$BACKUP_DIR"
databases=$(mysql -e "SHOW DATABASES;" | grep "^laravel_")
for db in $databases; do
    mysqldump "$db" | gzip > "$BACKUP_DIR/${db}_$DATE.sql.gz"
done
find "$BACKUP_DIR" -name "*.sql.gz" -mtime +7 -delete
EOF
chmod +x "$SCRIPTS_DIR/db-backup"
(crontab -l 2>/dev/null; echo "0 2 * * * $SCRIPTS_DIR/db-backup >> $HOME/logs/db-backup.log 2>&1") | crontab -

# Recarregar
source "$USER_HOME/.bashrc"
sudo nginx -t && sudo systemctl reload nginx

echo "🎉 AMBIENTE LARAVEL COMPLETO INSTALADO!"
echo "📌 Comandos:"
echo "   laravel-new blog"
echo "   laravel-list"
echo "   http://projetos.test"
echo "   Mailpit: http://localhost:8025"
echo "   Backups diários em ~/Backups/MySQL"