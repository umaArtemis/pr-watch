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
- **Auto-merge** — enquanto o CI ainda roda, o botão vira "Auto-merge":
  o GitHub mergeia sozinho quando os checks obrigatórios passarem. PRs com
  auto-merge ligado mostram a etiqueta na lista, e dá para cancelar pelo
  próprio widget.
- **Atualizar a branch** — quando o PR está atrás da base, o botão
  "Atualizar" traz a base para dentro da branch sem sair do widget.
- **Notificação de virada** — avisa quando um PR quebra o CI ou fica
  pronto para merge, sem depender de você olhar a barra de menu.
- **Atalho global** — `⌥P` abre e fecha o painel de qualquer lugar, sem
  precisar mirar no ícone da barra, e já dispara uma atualização ao abrir.
  Enquanto o app roda, essa combinação deixa de digitar `π`; para trocar,
  edite `GlobalHotKey.optionP` em `Sources/Vigia/GlobalHotKey.swift`.
- **Atualização adaptativa** — a cada 25s enquanto houver check rodando,
  a cada 90s quando está tudo estável, com recuo progressivo (até 5 min)
  quando o `gh` falha. Também atualiza ao abrir o popover.

## Autenticação

Não guarda token. Usa o [GitHub CLI](https://cli.github.com) já autenticado
na sua máquina (`gh auth status`), que lê a credencial do keychain. Se o
`gh` não estiver logado, o app diz isso em vez de falhar em silêncio.

Precisa do escopo `repo` para ler checks e mergear.

## Build

Requer Xcode Command Line Tools e `gh` instalado.

```sh
./build.sh --install
```

Monta o bundle em `dist/` e instala em `~/Applications`, substituindo a
versão anterior. Sem a flag, só monta em `dist/`.

Os testes rodam sem Xcode, compilando as fontes puras direto:

```sh
./test.sh
```

## Abrir no login

O app se registra sozinho como item de início de sessão na primeira vez que
roda, via `SMAppService`. Para desligar: Ajustes do Sistema → Geral → Itens
de Início de Sessão. Ele respeita a escolha e não volta a se registrar; para
religar pelo app, `defaults delete com.artemis.vigia loginItemRegistered` e
abra de novo.

## Observações

- **Notificação só funciona com o app instalado em `~/Applications` ou
  `/Applications`.** Rodando de dentro do repo (`dist/`), o macOS nega a
  permissão sem nem perguntar, e o widget mostra um sino cortado no rodapé.
- A busca é `is:pr is:open author:@me` — todos os seus PRs abertos, em
  qualquer organização que sua credencial alcance. Para mudar o filtro,
  edite `searchQuery` em `Sources/Vigia/GitHubClient.swift`.
- O GitHub calcula `mergeable`/`mergeStateStatus` sob demanda: um PR recém
  aberto aparece como "Calculando…" até a primeira atualização seguinte.
- O botão de auto-merge só aparece em repositório com "Allow auto-merge"
  ligado nas configurações.
- As anotações de erro só são buscadas quando você expande um PR que tem
  check falhando, para não pesar o polling.
- O merge não apaga a branch. Se o repositório tiver "automatically delete
  head branches" ligado, o GitHub apaga sozinho.
