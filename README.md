# tmux-taskwarrior

Renomeia a window do tmux para a task do Taskwarrior que você iniciou nela, e
mostra na status bar quanto tempo você já gastou nessa task.

```
 0:nvim  1:▸ Exibir usuários inativos…  2:logs │ ▸ 2:30  Fri 2026-07-31 15:41
         └─ a window onde você deu `task start`   └─ tempo nessa task hoje

 0:nvim  1:zsh  2:logs                          │ ⏱ 6:12  Fri 2026-07-31 18:02
         └─ nenhuma task iniciada                 └─ total do dia
```

O ícone diz qual dos dois números está na tela: `▸` (task em andamento) ou `⏱`
(total do dia).

## Como funciona

São duas metades independentes. Cada uma funciona sem a outra.

**Rename da window** — um hook `on-modify` do Taskwarrior dispara no `task
start` / `stop` / `done` e chama `tmux rename-window`. O hook roda como filho do
processo `task`, então herda `$TMUX_PANE` e sabe exatamente em que window você
estava. Por isso só aquela window é renomeada, e não a ativa nem todas.

**Contador** — um script chamado pela status bar a cada `status-interval`
pergunta ao Timewarrior se há um intervalo em andamento. Se há, soma os
intervalos de hoje daquela task (`timew summary :day <tags>`); se não há, mostra
o total do dia. O intervalo em andamento entra nas duas contas.

Somar *todos* os intervalos de hoje da task, e não só o que está correndo,
significa que parar para o almoço e retomar a mesma task continua de onde parou,
em vez de zerar. Para contar só o intervalo atual, veja
`@taskwarrior_task_time_scope`.

## Requisitos

- tmux 2.9+, Taskwarrior 2.5+, Python 3 (para o hook)
- Timewarrior + o hook `on-modify.timewarrior`, para o contador

O contador por task usa `timew get dom.active.*`. Numa versão antiga do
Timewarrior, sem suporte a DOM, ele não quebra: a consulta falha e o segmento
mostra o total do dia, como antes.

O hook do Timewarrior é o que registra os intervalos. Sem ele o contador fica
permanentemente em `0:00` — veja *Solução de problemas*.

## Instalação

Com [TPM](https://github.com/tmux-plugins/tpm), no `~/.tmux.conf`:

```tmux
set -g @plugin 'walter/tmux-taskwarrior'
```

`prefix + I` para instalar. Depois, o hook do Taskwarrior (o TPM não instala
hooks, ele só gerencia arquivos em `~/.tmux/plugins`):

```sh
cd ~/.tmux/plugins/tmux-taskwarrior && make install
```

Sem TPM: clone o repositório, adicione
`run-shell ~/caminho/tmux-taskwarrior/taskwarrior.tmux` ao `~/.tmux.conf` e rode
`make install`.

### Configuração da status bar

Coloque o placeholder em `status-left` ou `status-right`, **acima** da linha
`run '~/.tmux/plugins/tpm/tpm'`:

```tmux
set -g status-right '#{taskwarrior_time} %a %Y-%m-%d %H:%M'
set -g status-right-length 100
```

O `status-right-length` não é cosmético. O padrão do tmux é 40, o que já é
apertado para um relógio mais a data; sem aumentar, o tmux corta o lado direito
**em silêncio** e parece que o plugin não funciona.

`#{taskwarrior_day_time}`, o nome antigo de quando o segmento só mostrava o
total do dia, continua valendo — os dois renderizam a mesma coisa.

## Opções

Todas opcionais — sem configurar nada, funciona.

### Status bar

| Opção | Padrão | Descrição |
|---|---|---|
| `@taskwarrior_format_begin` | `#[fg=white,bg=colour236]` | Prefixo de estilo |
| `@taskwarrior_format_end` | `#[fg=default,bg=default]` | Reset de estilo |
| `@taskwarrior_icon_task` | `▸ ` | Ícone quando há uma task em andamento |
| `@taskwarrior_icon_time` | `⏱ ` | Ícone quando não há — o número é o total do dia |
| `@taskwarrior_task_time_scope` | `day` | `day` → tudo que você gastou hoje na task · `interval` → só o intervalo atual, zera a cada `task stop` |
| `@taskwarrior_time_format` | `hm` | `hm` → `6:12` · `hms` → `6:12:44` · `compact` → `6h12` |
| `@taskwarrior_no_time_text` | `0:00` | Sem task rodando e sem tempo registrado hoje. String vazia esconde o segmento |

### Rename da window

| Opção | Padrão | Descrição |
|---|---|---|
| `@taskwarrior_window_rename` | `on` | Liga/desliga o rename sem desinstalar o hook |
| `@taskwarrior_window_prefix` | `▸ ` | Marca visual de "task em andamento" |
| `@taskwarrior_window_max_length` | `50` | Máx. de caracteres da descrição no nome |
| `@taskwarrior_window_ellipsis` | `…` | Marcador de truncamento |
| `@taskwarrior_hook_warning` | `on` | Avisa uma vez se o hook não estiver instalado |

## Comportamento

- **`task start` fora do tmux** (cron, celular, outro terminal): nada acontece,
  sem erro. O hook precisa de `$TMUX_PANE`.
- **Duas tasks na mesma window**: a window mostra a mais recente. O nome
  original continua guardado, e só volta quando a última task para.
- **`task stop` numa task que não é mais a dona da window**: a window fica como
  está. Cada window guarda o UUID da task que a renomeou.
- **Window fechada antes do `task stop`**: nada a limpar. O estado vive em
  opções da própria window e morre junto com ela.
- **Editar a descrição de uma task em andamento**: o nome atualiza na hora, sem
  perder o nome original guardado.
- **`prefix + ,`** continua funcionando. Ele é sobrescrito no próximo `task
  start` naquela window.
- **Task iniciada fora do tmux**: o contador mostra o tempo dela mesmo assim. Ele
  pergunta ao Timewarrior o que está correndo, não ao tmux — só o rename da
  window depende do `$TMUX_PANE`.
- **Task que atravessa a meia-noite**: `:day` corta em 00:00, então o contador
  nunca mostra menos do que o intervalo em andamento já tem.
- **Duas tasks rodando ao mesmo tempo**: o Timewarrior só registra um intervalo
  por vez, então o contador é o da última que você iniciou.

O nome anterior é restaurado no `stop`. Se a window era auto-nomeada (o padrão
do tmux), o `automatic-rename` volta a ficar *não definido* em vez de virar um
`on` explícito, então sua configuração global continua valendo.

## Solução de problemas

**O segmento não aparece na status bar.** Confira o `status-right-length`
primeiro — é de longe a causa mais comum:

```sh
tmux show-option -gv status-right-length   # precisa caber o segmento
tmux show-option -gv status-right          # o placeholder tem que ter virado #(...)
~/.tmux/plugins/tmux-taskwarrior/scripts/taskwarrior_time.sh   # roda direto
```

Se o placeholder continuar literal, ele foi definido *depois* da linha do tpm.

**O contador fica travado em `0:00`.** O Timewarrior não está registrando nada:

```sh
timew summary :day     # vazio => o hook on-modify.timewarrior não está ativo
ls ~/.task/hooks/
```

**O ícone é `⏱` mesmo com uma task iniciada.** O Timewarrior não sabe que ela
está correndo — de novo, o hook `on-modify.timewarrior`:

```sh
timew get dom.active.duration dom.active.tags   # erro => nada sendo rastreado
```

**O número é maior do que o intervalo atual.** É o esperado: são todos os
intervalos de hoje dessa task. Para contar só o intervalo em andamento:

```tmux
set -g @taskwarrior_task_time_scope interval
```

**A window não renomeia.**

```sh
ls -l ~/.task/hooks/on-modify.tmux-window   # o symlink existe e aponta pro lugar certo?
echo $TMUX_PANE                             # vazio => você não está num tmux
tmux show-option -gv @taskwarrior_window_rename
```

**Removendo.** Rode `make uninstall` **antes** de mover ou apagar o
repositório. O hook é um symlink; se ele ficar apontando para o nada, o
Taskwarrior reporta erro em todo comando `task`.

## Desenvolvimento

```sh
make test    # 88 asserções, bash puro, sem dependências
make lint    # shellcheck se estiver instalado
```

Os testes usam binários falsos de `tmux` e `timew` (`tests/fakes/`), para
exercitar os casos difíceis sem sujar o banco real do Timewarrior com
intervalos de teste.

Para um teste ponta a ponta com o `task` de verdade sem tocar nas suas tasks,
aponte o banco para um diretório temporário — os hooks vêm de
`<data.location>/hooks`, então só o hook que você linkar ali vai rodar:

```sh
sandbox=$(mktemp -d); mkdir -p "$sandbox/hooks"
ln -s "$PWD/hooks/on-modify.tmux-window" "$sandbox/hooks/"
task rc.data.location="$sandbox" add "teste" && task rc.data.location="$sandbox" 1 start
```

O mesmo vale para o contador: `TIMEWARRIORDB` aponta o Timewarrior para outro
banco, então dá para montar um dia inteiro de intervalos falsos e rodar o worker
contra ele sem sujar o seu.

```sh
export TIMEWARRIORDB=$(mktemp -d)
timew track 08:00 - 10:00 "task A" && timew start "task A"
./scripts/taskwarrior_time.sh    # 2h de manhã + o intervalo em andamento
```

## Licença

MIT
