# Laravel Dev Box para Ubuntu

Este projeto contém um conjunto de scripts para automatizar a criação, gerenciamento e destruição de um ambiente de desenvolvimento completo para projetos Laravel em sistemas operacionais baseados em Ubuntu — com opção de **instalação nativa** (`devbox-laravel-install.sh`) ou **em containers Docker** (`devbox-docker-install.sh`).

## Estrutura do Projeto

- `devbox-laravel-install.sh` / `devbox-laravel-uninstall.sh`: Instalador e desinstalador do ambiente nativo no Ubuntu.
- `devbox-docker-install.sh`: Instalador do fluxo containerizado (`Docker` + `Docker Compose`).
- `lib/common.sh`: Funções utilitárias compartilhadas (logs e `/etc/hosts`).
- `bin/`: Scripts CLI instalados em `~/.local/bin` (`laravel-new`, `laravel-import`, `laravel-remove`, `laravel-list`, `laravel-php-switch`, `db-backup` e `dbox`).
- `templates/`: Templates do dashboard (`templates/dashboard/`) e da stack Docker de desenvolvimento e produção (`templates/docker/`).

## Contribuição

Para padrão de qualidade e checklist de PR, consulte `CONTRIBUTING.md`.

## Segurança e previsibilidade da desinstalação

As versões mais recentes do instalador criam um manifesto em `~/.config/devbox/install.manifest` com os artefatos instalados pelo Dev Box (pacotes, scripts, arquivos de Nginx e entradas de hosts).

O desinstalador passa a priorizar esse manifesto para remover apenas o que foi registrado durante a instalação, reduzindo risco de apagar componentes que já existiam no sistema.

## Funcionalidades

O script de instalação (`devbox-laravel-install.sh`) configura um ambiente robusto com:

- **Servidor Web:** Nginx.
- **PHP:** Suporte à instalação de múltiplas versões (ex: 8.3, 8.2, 8.1) com fácil alternância entre elas.
- **Banco de Dados:** Opção de escolha entre MariaDB, MySQL ou PostgreSQL.
- **Ferramentas de Gerenciamento de BD:** Instalação automática de `phpMyAdmin` ou `pgAdmin4`.
- **Desenvolvimento Local Seguro:** Geração automática de certificados SSL/TLS com `mkcert` para acesso via HTTPS (`https://<projeto>.test`).
- **Captura de E-mail:** Mailpit é instalado para visualizar e-mails enviados localmente.
- **Scripts de Ajuda:** Um conjunto de comandos para agilizar o fluxo de trabalho diário.
- **Backups:** Configuração automática de um script de backup diário para os bancos de dados.

---

## Requisitos

- **Sistema Operacional:** Ubuntu (testado em 26.04 LTS, 24.04 LTS, 22.04 LTS) ou um derivado direto (Linux Mint, Pop!_OS, etc.).
- **Arquitetura:** `amd64`.
- **Permissões:** Acesso `sudo` para instalar pacotes e configurar serviços.

---

## Como Usar

### 1. Instalação do Ambiente (`devbox-laravel-install.sh`)

Este script instala e configura todo o ambiente. Ele pode ser executado de modo interativo ou não interativo.

**Uso:**

```bash
# Dê permissão de execução ao script
chmod +x devbox-laravel-install.sh

# Execute com sudo
sudo ./devbox-laravel-install.sh
```

**Modo Interativo:**
Ao executar o comando acima, o script fará perguntas sobre qual versão do PHP instalar, qual banco de dados prefere, senhas, etc.

**Modo Não Interativo (para automação):**
Você pode passar argumentos para executar a instalação sem perguntas.

```bash
# Exemplo: Instalação silenciosa com PHP 8.3, MariaDB e senha 'root'
sudo ./devbox-laravel-install.sh -y --php=8.3 --db=mariadb --password=root
```

**Argumentos disponíveis:**

| Argumento                | Descrição                                                              |
| ------------------------ | ---------------------------------------------------------------------- |
| `-y`, `--yes`            | Executa o script sem pedir confirmação.                                |
| `--php=<versões>`        | Define as versões do PHP a serem instaladas (ex: `8.3,8.2`).           |
| `--db=<nome>`            | Define o banco de dados (`mariadb`, `mysql`, `postgres`).              |
| `--password=<senha>`     | Define a senha para o usuário `root`/`postgres` do banco de dados.     |
| `--projects-dir=<path>`  | Define o caminho completo para a pasta de projetos.                    |
| `--redis`                | Instala o Redis Server.                                                |
| `--node`                 | Instala o NodeJS (LTS).                                                |
| `--mailpit`              | Instala o Mailpit para captura de e-mails locais.                      |
| `--help`                 | Mostra a mensagem de ajuda.                                            |

### 2. Desinstalação do Ambiente (`devbox-laravel-uninstall.sh`)

Este script remove todos os pacotes, configurações e ferramentas instaladas pelo `devbox-laravel-install.sh`.

**Uso:**

```bash
chmod +x devbox-laravel-uninstall.sh
sudo ./devbox-laravel-uninstall.sh
```

O script irá detectar os componentes instalados, mostrar um resumo e pedir confirmação antes de remover tudo.

### 3. Hook de Commit (`commit-hook-install.sh`)

Este script opcional instala um hook de Git para validar as mensagens de commit, forçando o padrão [Conventional Commits](https://www.conventionalcommits.org/).

**Uso:**

```bash
chmod +x commit-hook-install.sh
./commit-hook-install.sh
```

Após a instalação, qualquer `git commit` neste repositório terá sua mensagem validada.

---

## Ferramentas e Comandos Adicionais

Após a instalação, os seguintes comandos estarão disponíveis em seu terminal (pode ser necessário reiniciar o terminal ou executar `source ~/.bashrc`):

- `laravel-new <nome-do-projeto>`
  - Cria um projeto Laravel completo, incluindo configuração do banco de dados, Nginx e certificado SSL.

- `laravel-import <caminho-do-projeto> [dominio.test]`
  - Importa um projeto Laravel já existente e cria automaticamente vhost no Nginx, entrada no `hosts`, certificado HTTPS e registro no dashboard.
  - Exemplo: `laravel-import /home/mateus/Projetos/minha-api` ou `laravel-import minha-api api.local.test`.

- `laravel-remove <nome-do-projeto>`
  - Remove um projeto, limpando as configurações do Nginx e do arquivo `hosts`.

- `laravel-list`
  - Lista todos os projetos Laravel detectados no seu diretório de projetos.

- `laravel-php-switch <versao>`
  - Alterna a versão padrão do PHP para todos os projetos (ex: `laravel-php-switch 8.2`).

- `db-backup`
  - Executa manualmente o script de backup dos bancos de dados.

## Node.js com asdf (troca de versão)

Se o ambiente foi instalado com a opção `--node`, o Node.js é gerenciado via `asdf`.

Documentação oficial do asdf: [https://asdf-vm.com/guide/introduction.html](https://asdf-vm.com/guide/introduction.html)
Referência de comandos do asdf: [https://asdf-vm.com/manage/commands.html](https://asdf-vm.com/manage/commands.html)

Comandos úteis:

```bash
# Lista versões instaladas
asdf list nodejs

# Lista todas as versões disponíveis
asdf list all nodejs

# Instala uma versão específica (exemplo)
asdf install nodejs 22.16.0

# Define versão global para o usuário
cd ~ && asdf set nodejs 22.16.0

# Define versão especifica para o projeto
cd /projeto_dir && asdf set nodejs 22.16.0

# Verifica versões ativas
asdf current
node -v
npm -v
```

Você pode alternar entre versões sempre que necessário no seu fluxo de desenvolvimento.

### Entendendo as flags `-u` e `-p`

Essas flags são úteis quando você está em uma subpasta (ex: `~/projeto/src`) e quer atualizar o arquivo de versão na raiz do projeto (`~/projeto/`) sem precisar navegar de diretório.

- `asdf set -u nodejs <versão>` (*upwards*):
  - procura um arquivo `.tool-versions` no diretório atual ou em qualquer diretório acima até encontrar;
  - se não encontrar nenhum, cria um no diretório atual.

- `asdf set -p nodejs <versão>` (*parent*):
  - ignora o diretório atual;
  - procura apenas nos diretórios acima.

## URLs Padrão (Ambiente Nativo)

- **Dashboard de Projetos:** [https://projetos.test](https://projetos.test)
- **phpMyAdmin:** [http://pma.test](http://pma.test)
- **pgAdmin4:** `http://<seu-ip-local>/pgadmin4`
- **Mailpit (E-mails):** [http://localhost:8025](http://localhost:8025)

---

## Ambiente em Container (Docker / Docker Compose)

Como alternativa à instalação nativa de pacotes no sistema, o `devbox-docker-install.sh` configura templates e o comando `dbox` para criar e gerenciar projetos Laravel isolados em containers.

### Requisitos (Docker)

- **Docker Engine** e plugin **`docker compose`** instalados.

### Instalação (`devbox-docker-install.sh`)

```bash
chmod +x devbox-docker-install.sh
./devbox-docker-install.sh
```

**Modo Não Interativo:**

```bash
./devbox-docker-install.sh -y --php=8.4 --db=mariadb --redis --mailpit
```

**Argumentos disponíveis:**

| Argumento                | Descrição                                                                 |
| ------------------------ | ------------------------------------------------------------------------- |
| `-y`, `--yes`            | Executa sem pedir confirmação.                                            |
| `--php=<versão>`         | Versão do PHP no container (ex: `8.4`, `8.3`) [Padrão: `8.4`].            |
| `--db=<nome>`            | Banco de dados (`mariadb`, `mysql`, `postgres`) [Padrão: `mariadb`].      |
| `--password=<senha>`     | Senha padrão do banco [Padrão: `root`].                                   |
| `--projects-dir=<path>`  | Diretório padrão dos projetos [Padrão: `~/Projetos`].                     |
| `--port=<porta>`         | Porta HTTP padrão [Padrão: `8080`].                                       |
| `--redis`                | Habilita o container Redis por padrão.                                    |
| `--mailpit`              | Habilita o container Mailpit por padrão.                                  |
| `--help`                 | Mostra a mensagem de ajuda.                                               |

### Gerenciamento com `dbox`

Após a instalação (reinicie o terminal ou execute `source ~/.bashrc`), utilize o comando `dbox`:

```bash
# Cria um novo projeto Laravel containerizado (porta opcional)
dbox new meu-app

# Dentro da pasta do projeto:
cd ~/Projetos/meu-app
dbox up                 # Sobe os containers
dbox down               # Para e remove os containers
dbox ps                 # Lista status dos containers
dbox logs [serviço]     # Exibe logs
dbox build              # Reconstroi a imagem PHP
dbox artisan migrate    # Executa php artisan no container app
dbox composer require   # Executa composer no container app
dbox npm run dev        # Executa npm no container app
dbox shell              # Abre bash interativo no container app
```

Os containers de banco (`mariadb`, `mysql`, `postgres`), `redis` e `mailpit` utilizam **`profiles`** do Docker Compose via `COMPOSE_PROFILES` no `.env`, subindo apenas os serviços configurados para o projeto.

### Produção com Docker (`Dockerfile.prod` e `compose.prod.yaml`)

Cada projeto criado com `dbox new` também recebe os arquivos de produção:

- **`.docker/php/Dockerfile.prod`:** *multi-stage build* (compila assets com Node, instala dependências Composer `--no-dev`, habilita OPcache e gera imagens separadas `app` e `web` sem Node.js na imagem final).
- **`compose.prod.yaml`:** remove bind-mount de código, persiste apenas `db_data` e `storage_data`, não expõe portas de banco/Redis no host e habilita **HTTPS na porta `443`** direto no container `web` (`.docker/nginx/prod.conf`).

Para subir em produção, defina `SSL_CERT_DIR` no `.env` apontando para a pasta que contém `fullchain.pem` e `privkey.pem` (ex.: `/etc/letsencrypt/live/seudominio.com` ou `./.docker/ssl`):

```bash
docker compose -f compose.prod.yaml up -d --build
docker compose -f compose.prod.yaml exec app php artisan migrate --force
docker compose -f compose.prod.yaml exec app php artisan optimize
```
