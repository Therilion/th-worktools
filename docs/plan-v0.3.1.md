# th-worktools — Plan de desarrollo v0.3.1

Patch de la v0.3 antes de empezar la v0.4: corrige fallos de `th-worktree` que exponen el repo o muestran un plan falso, y lo que salió al usar `th-pr-review` y `th-repo-context` en el trabajo. Todas las ideas vienen de [`ideas.md`](ideas.md); al terminar cada historia, su entrada se borra de allí.

Las convenciones son las de [`plan-v0.1.md`](plan-v0.1.md) y [`AGENTS.md`](../AGENTS.md). Este plan solo cambia lo que dice cada historia.

---

## 1. Decisiones tomadas

| Tema | Decisión |
|---|---|
| Versión | `0.3.1`. Con `bump-patch-for-minor-pre-major`, `feat` y `fix` suben el patch, así que no hace falta `Release-As`. Ninguna historia lleva `!` |
| Release | Igual que en v0.2 y v0.3: las historias entran en `main` con squash y el PR de release-please no se mergea hasta la historia 8 |
| `restore --json` en dry-run | Cambia la clave: `{"dry_run": true, "to_restore": [...]}` sin `--yes` y `{"dry_run": false, "restored": [...]}` con `--yes`. Reemplaza lo decidido en §7.1 de `plan-v0.3.md` y en la sección `restore` de `docs/th-pr-review.md`. No se marca como breaking: el único consumidor del JSON es el `SKILL.md` del kit, que cambia en la misma historia; el changelog lo menciona |
| Límite de tiempo de `test` y `mutate` | Un plazo único para instalación + ejecución, por defecto `540` s (por debajo de los 600000 ms de Claude Code), configurable con `--timeout <s>` (`0` = sin límite, para la terminal). Al vencer mata el grupo de procesos y devuelve JSON igual. En vez de lanzarlo en segundo plano desde el `SKILL.md`, porque eso no es portable a agy |
| Nx en `test` | `nx affected -t typecheck,lint,test`: Nx omite los proyectos sin ese objetivo. `--script` no cambia |

---

## 2. Historias (backlog v0.3.1)

Orden recomendado: primero los fallos de `th-worktree` (1 y 2), luego `th-pr-review` (3 a 5) y al final `th-repo-context` y los errores de uso (6 a 8). La 5 depende de la 4 (con más objetivos, Nx tarda más).

### Historia 1 — `.conf`: orígenes de `link` prohibidos (~2,5 h)

`fix(th-worktree): reject link origins in the git dir or the worktrees root`

- `check_conf_origin` (`lib.sh`) rechaza con `4` un origen que sea la ruta canónica de `git rev-parse --git-common-dir` o esté debajo. Cubre `<checkout>/.wiki -> .git` y un git dir separado (`--separate-git-dir`).
- Comprueba el solapamiento con la raíz de worktrees **antes** de aceptar un origen por estar dentro del checkout principal (repo en `~`, o `TH_WORKTREES_ROOT` dentro del repo).
- Una `.wiki` que es un clon con su propio `.git` sigue aceptándose.
- Tests: los dos casos rechazados en `new`, `checkout`, `link` y `close` (que también valida el `.conf`), y la `.wiki` clonada aceptada.

### Historia 2 — `list`/`close`: worktrees bloqueados y ref de la rama por defecto (~3 h)

`fix(th-worktree): show locked worktrees and use the full default ref`

- `list_rows` lee `locked` del porcelain de `git worktree list`. `close` lo muestra en el plan y no promete borrar un worktree bloqueado: `delete: nothing (blocked: worktree is locked)`. `list --json` añade `locked: boolean` (cambio compatible).
- La contención se calcula contra `refs/remotes/origin/<rama>`, no contra el nombre corto `origin/<rama>`, igual que `new` y `checkout`. La salida sigue mostrando `origin/<rama>`.
- Tests: un worktree con `git worktree lock` (plan y `--yes`), y una rama local llamada `origin/main` que hoy cambia el resultado de `merged`.

### Historia 3 — `restore --json` en dry-run (~2 h)

`fix(th-pr-review): mark restore --json dry-run with to_restore`

- El JSON cambia como dice §1. `restore.sh`, `docs/th-pr-review.md` y el `SKILL.md` (pasos 4 y 5, que leen la lista antes de restaurar).
- Tests: actualizar `tests/smoke/review-restore.sh` (hoy comprueba `keys == ["restored"]`).

### Historia 4 — Límite de tiempo en `test` y `mutate` (~4 h)

`feat(th-pr-review): add --timeout to test and mutate`

- `--timeout <s>` en los dos subcomandos, con el valor por defecto de §1, validado como entero `>= 0` (si no, sale con `2`).
- Al vencer:
  - durante la instalación, sale con `1` (`<pm> install timed out after <s>s; see <log>`);
  - durante los tests, sale con `0` y el JSON lleva `timed_out: true` y `exit: 124`. `failures` se construye igual con lo que haya en el log;
  - durante Stryker, sale con `0` con el resumen parcial de las configuraciones que terminaron y `timed_out: true` (sin `exit`, que `mutate` no tiene).
- `timed_out` va siempre en el JSON (`false` si no vence). Al vencer, `TERM` al grupo y `KILL` a los 2 s; el vigilante también mata el comando si muere `th-review`.
- El `SKILL.md` mantiene el timeout máximo de la herramienta (Claude Code usa 120000 ms por defecto, menos que los 540 s del script) y dice qué hacer con `timed_out: true`: avisar al usuario y sugerir el comando con `--timeout 0` en su terminal.
- Tests: un comando de test falso que duerme más que un `--timeout 1`, para comprobar que no quedan procesos hijos vivos.

### Historia 5 — Nx: `typecheck` y `lint` en `test` (~2 h)

`feat(th-pr-review): run typecheck and lint with nx affected`

- Cambia `-t test` por `-t typecheck,lint,test`. El dry-run lo muestra.
- `failures` incluye las tareas fallidas que Nx lista al final (`Failed tasks:`), para que un lint roto no parezca un test roto.
- Tests: el `nx` falso del smoke recibe los tres objetivos.

### Historia 6 — `--ticket` también en el historial del repo (~3 h)

`feat(th-repo-context): search the ticket key in the repo history`

- `ctx_ticket_hits` busca además con `git log --grep` en el historial del propio repo, limitado a los documentos indexados.
- Caso que lo motiva: en la prueba del trabajo (historia 5 de la v0.3) salieron con `ticket: false` un `AGENTS.md` y un `README.md` tocados por commits con la clave.
- Actualizar §8.2 de `plan-v0.3.md` (o enlazar a este plan) y `docs/th-repo-context.md`.
- Tests: un commit con la clave que toca un documento del repo, y otro que toca solo código (ese no cuenta).

### Historia 7 — Errores de uso cortos (~1,5 h)

`fix: print only the usage line on usage errors`

- `bad_usage` de `th-wt`, `th-ctx` y `th-review` imprime el mensaje y una línea `Usage: <script> <subcomando> … (see --help)`, no la ayuda completa. Sigue saliendo con `2`.
- Los skills no comparten archivos: el cambio se repite en los tres `lib.sh`.
- Tests: los smoke que hoy esperan la ayuda tras un error de uso.

### Historia 8 — `th-ctx`: carpetas de agentes y `description:` (~2 h)

`feat(th-repo-context): skip agent config dirs and use description as summary`

- Poda las subcarpetas de skills, comandos y agentes de `.claude`, `.gemini` y `.agent`, pero no la carpeta entera (ver §3).
- Si el front matter tiene `description:`, se usa como resumen antes que el primer párrafo.
- Actualizar la lista de podados en la ayuda de `th-ctx` y en `docs/th-repo-context.md`.
- Tests: un `.claude/skills/x/SKILL.md` podado, un `.claude/CLAUDE.md` indexado y un documento con `description:`.

---

## 3. Por verificar al empezar

- **Historia 4:** cómo matar el grupo de procesos en Bash 3.2 sin `timeout` (no viene en macOS): lanzar el comando con `set -m` para que tenga su propio grupo y `kill -TERM -- -<pgid>` desde un vigilante en segundo plano. Probarlo en macOS y Linux. Averiguar también el límite de agy para un comando (si es menor que 540 s, bajar el valor por defecto).
- **Historia 5:** qué imprime Nx al fallar una tarea en la versión del repo del trabajo, para detectar `Failed tasks:`.
- **Historia 8:** qué hay en `.claude`, `.gemini` y `.agent` en el repo del trabajo. Si `.gemini/styleguide.md` o `.agent/rules/` sirven como documentación, no se podan.

---

## 4. Definition of Done — v0.3.1

- [ ] Las 8 historias mergeadas en `main` con squash y título en Conventional Commits.
- [ ] En cada historia: `shellcheck` (0.9.0 en CI), `tests/lint-skills.sh` y `tests/smoke.sh` en verde, en macOS y Ubuntu.
- [ ] `docs/th-worktree.md`, `docs/th-pr-review.md`, `docs/th-repo-context.md` y los `SKILL.md` afectados actualizados en la misma historia.
- [ ] Cada idea implementada, borrada de `docs/ideas.md`.
- [ ] Tras la historia 8, mergear el PR de release-please: release `v0.3.1`.
