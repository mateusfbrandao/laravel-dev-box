#!/bin/bash

# --- Início do Script de Validação ---
# Este conteúdo será escrito no arquivo .git/hooks/commit-msg
# shellcheck disable=SC2016
COMMIT_MSG_VALIDATION_SCRIPT='#!/bin/bash

# Regex para validar a mensagem de commit de acordo com os tipos especificados.
COMMIT_MSG_REGEX="^(feat|fix|docs|style|refactor|test|chore|build|ci|perf|revert)(\(.+\))?: .{1,}"

# Mensagem de erro que será exibida se o padrão não for seguido.
ERROR_MSG="
--------------------------------------------------------------------------------
[ERRO] A mensagem de commit não segue o padrão do projeto.

O formato correto da mensagem de commit é obrigatório:
  <tipo>(<escopo opcional>): <descrição>

Os tipos válidos são:
  feat:     Uma nova funcionalidade.
  fix:      Correção de um bug.
  docs:     Alterações na documentação.
  style:    Alterações de estilo de código (formatação, etc.).
  refactor: Refatoração de código que não corrige bug nem adiciona funcionalidade.
  test:     Adicionar ou atualizar testes.
  chore:    Tarefas rotineiras como atualização de dependências.
  build:    Alterações que afetam o sistema de build ou dependências.
  ci:       Alterações nos arquivos e scripts de CI.
  perf:     Melhorias de desempenho.
  revert:   Reverter um commit anterior.
--------------------------------------------------------------------------------
"

# Pega o arquivo da mensagem de commit passado como argumento pelo Git.
COMMIT_MSG_FILE=$1
COMMIT_MSG=$(head -n1 "$COMMIT_MSG_FILE")

# Verifica se a mensagem de commit corresponde ao regex.
if ! [[ "$COMMIT_MSG" =~ $COMMIT_MSG_REGEX ]]; then
    echo -e "$ERROR_MSG"
    exit 1
fi

exit 0
'
# --- Fim do Script de Validação ---

# Função principal de instalação
main() {
    # Define o diretório do projeto. Usa o primeiro argumento ou o diretório atual se nenhum for passado.
    PROJECT_DIR=${1:-.}

    echo "Iniciando a instalação do hook de commit no diretório: '$PROJECT_DIR'"

    # Verifica se o diretório do projeto existe
    if [ ! -d "$PROJECT_DIR" ]; then
        echo "ERRO: O diretório '$PROJECT_DIR' não foi encontrado."
        exit 1
    fi

    # Define os caminhos relativos ao diretório do projeto
    local GIT_DIR="$PROJECT_DIR/.git"
    local HOOK_DIR="$GIT_DIR/hooks"
    local HOOK_FILE="$HOOK_DIR/commit-msg"

    # Verifica se o diretório é um repositório Git
    if [ ! -d "$GIT_DIR" ]; then
        echo "ERRO: O diretório '$PROJECT_DIR' não é um repositório Git. Execute 'git init' dentro dele primeiro."
        exit 1
    fi

    # Cria o diretório de hooks se ele não existir
    mkdir -p "$HOOK_DIR"

    # Cria ou substitui o arquivo do hook com o script de validação
    echo "$COMMIT_MSG_VALIDATION_SCRIPT" >"$HOOK_FILE"

    # Dá permissão de execução ao arquivo do hook
    chmod +x "$HOOK_FILE"

    echo "✅ Hook 'commit-msg' instalado com sucesso em '$HOOK_FILE'"
    echo "A partir de agora, todas as mensagens de commit no repositório em '$PROJECT_DIR' serão validadas."
}

# Executa a função principal, passando todos os argumentos do script para ela
main "$@"
