# Contribuindo com o Laravel Dev Box

Obrigado por contribuir! Este projeto prioriza previsibilidade em scripts de instalação/desinstalação e segurança em ambiente local.

## Pré-requisitos para contribuir

- Bash disponível no sistema.
- `shellcheck` instalado.
- `shfmt` instalado.

## Fluxo recomendado

- Crie uma branch para sua alteração.
- Mantenha mudanças pequenas e focadas.
- Atualize documentação quando alterar comportamento.

## Padrão mínimo de qualidade

Antes de abrir PR, execute na raiz do projeto:

```bash
bash -n devbox-laravel-install.sh
bash -n devbox-laravel-uninstall.sh
bash -n commit-hook-install.sh
shellcheck ./*.sh
shfmt -d -i 4 -ci ./*.sh
```

Se o `shfmt` mostrar diff, formate os arquivos e rode novamente.

## Checklist de Pull Request

- [ ] Scripts executam sem erro de sintaxe (`bash -n`).
- [ ] `shellcheck` sem novos avisos relevantes.
- [ ] Código shell formatado (`shfmt`).
- [ ] Mudança testada (ao menos fluxo afetado).
- [ ] README/CONTRIBUTING atualizados, quando necessário.

## Diretrizes importantes

- Evite comandos destrutivos sem confirmação explícita.
- Preserve compatibilidade com instalações já existentes.
- Prefira alterações idempotentes (rodar duas vezes não deve quebrar).
- Nunca incluir credenciais/senhas em logs.
