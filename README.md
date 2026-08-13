# Meus PRs

App de barra de menu para macOS que acompanha os pull requests que você
abriu no GitHub: o estado do CI de cada um, o que quebrou quando quebrou,
e o merge quando ele está liberado.

Resolve o vaivém de abrir o GitHub a cada dez minutos para ver se o CI
passou. O ícone na barra já diz: vermelho se algum PR tem check falhando,
laranja se ainda está rodando, verde se tem PR pronto para merge.

## Recursos

- **Lista dos seus PRs abertos** — ordenada pelo que precisa de você
  primeiro: falhando, pronto para merge, bloqueado, rodando, rascunho.
- **Estado do CI por PR** — quantos checks passaram, quantos estão
  rodando, quantos falharam. Cobre tanto os checks do GitHub Actions
  quanto integrações externas (CodeRabbit, GitGuardian etc.).
- **O que deu errado** — abra um PR na lista e ele mostra check por check;
  nos que falharam, traz a mensagem de erro da anotação do próprio job
  (o erro do TypeScript, a expectativa que o teste quebrou) direto no
  widget. Clicar no check abre o log no navegador.
- **Motivo do bloqueio** — quando o merge não está liberado, diz por quê:
  conflito com a base, desatualizado, falta aprovação, mudanças
  solicitadas, check obrigatório falhou.
- **Merge em dois passos** — o botão só aparece quando o PR é mergeável e
  não há check falhando nem rodando. Ao clicar, aparece a confirmação com
  os métodos que aquele repositório permite (squash/merge/rebase). Nada
  mergeia num clique só.
- **Atualização adaptativa** — a cada 25s enquanto houver check rodando,
  a cada 90s quando está tudo estável. Também atualiza ao abrir o popover.

## Autenticação

Não guarda token. Usa o [GitHub CLI](https://cli.github.com) já autenticado
na sua máquina (`gh auth status`), que lê a credencial do keychain. Se o
`gh` não estiver logado, o app diz isso em vez de falhar em silêncio.

Precisa do escopo `repo` para ler checks e mergear.

## Build

Requer Xcode Command Line Tools e `gh` instalado.

```sh
./build.sh
open "dist/Meus PRs.app"
```

## Abrir no login

Ajustes do Sistema → Geral → Itens de Início de Sessão → "+" → "Meus PRs.app".

## Observações

- A busca é `is:pr is:open author:@me` — todos os seus PRs abertos, em
  qualquer organização que sua credencial alcance. Para mudar o filtro,
  edite `searchQuery` em `Sources/Vigia/GitHubClient.swift`.
- O GitHub calcula `mergeable`/`mergeStateStatus` sob demanda: um PR recém
  aberto aparece como "Calculando…" até a primeira atualização seguinte.
- As anotações de erro só são buscadas quando você expande um PR que tem
  check falhando, para não pesar o polling.
- O merge não apaga a branch. Se o repositório tiver "automatically delete
  head branches" ligado, o GitHub apaga sozinho.
