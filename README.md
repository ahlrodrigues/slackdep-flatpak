# slackdep-flatpak

Módulo flatpak do slackdep: gerencia apps do Flathub pelo flatpak do sistema
(`/var/lib/flatpak`).

Este módulo não é instalado pelo núcleo por padrão. Para usar:

```
slackdep module install flatpak
```

Depois de instalado, os comandos são:

| Comando | O que faz |
|---|---|
| `slackdep flatpak search TERMO [--all]` | procura no Flathub pelo nome ou ID; `--all` procura também na descrição |
| `slackdep flatpak info APP` | versão, download e runtime no remote |
| `slackdep flatpak install APP...` | instala no sistema; adiciona o remote `flathub` se faltar |
| `slackdep flatpak remove APP...` | remove do sistema |
| `slackdep flatpak update [APP...]` | atualiza os apps do sistema |
| `slackdep flatpak list` | apps instalados no sistema |
| `slackdep flatpak apply` | instala os apps de `/etc/slackdep/flatpak.list` que faltam |

`install`, `remove`, `update` e `apply` exigem root, exceto com `-dry_run=on`,
que só mostra o plano.

## Lista de apps

`/etc/slackdep/flatpak.list` tem um ID por linha. `#` comenta:

```
# apps do sistema
com.valvesoftware.Steam
```

## Limites

- O slackdep não resolve dependências de apps flatpak: o próprio flatpak
  instala os runtimes.
- O flatpak em si é um SlackBuild do SlackBuilds.org: `slackdep install flatpak`.
- `search` e `info` precisam do remote `flathub`. Se ele não estiver configurado,
  o comando adiciona-o sozinho quando rodado como root; sem root, mostra como fazer.
- `list` mostra uma mensagem quando não há apps instalados.
- O catálogo de `search` e `info` (appstream) não é atualizado pelo flatpak sozinho.
  Se tiver mais de um dia, como root o módulo o atualiza; sem root, avisa.
- As ações são registradas em `/var/lib/slackdep/logs/flatpak.log`.

## Arquivos

- `module.info`: nome, versão e descrição (lido pelo `slackdep module install`).
- `module.sh`: as funções do módulo. Só define funções; não executa nada ao ser carregado.

Licença: GPL versão 2 ou posterior, como o slackdep.
