# Laravel Dev Box para Ubuntu

Este projeto contém um conjunto de scripts para automatizar a criação, gerenciamento e destruição de um ambiente de desenvolvimento completo para projetos Laravel em sistemas operacionais baseados em Ubuntu.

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

- `laravel-remove <nome-do-projeto>`
  - Remove um projeto, limpando as configurações do Nginx e do arquivo `hosts`.

- `laravel-list`
  - Lista todos os projetos Laravel detectados no seu diretório de projetos.

- `laravel-php-switch <versao>`
  - Alterna a versão padrão do PHP para todos os projetos (ex: `laravel-php-switch 8.2`).

- `db-backup`
  - Executa manualmente o script de backup dos bancos de dados.

## URLs Padrão

- **Dashboard de Projetos:** [https://projetos.test](https://projetos.test)
- **phpMyAdmin:** [http://pma.test](http://pma.test)
- **pgAdmin4:** `http://<seu-ip-local>/pgadmin4`
- **Mailpit (E-mails):** [http://localhost:8025](http://localhost:8025)
