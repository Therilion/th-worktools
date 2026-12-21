# th-worktools — Plan de desarrollo v0.3.2

Patch de `th-pr-review` para monorepos Nx. Sale de usar el kit en tres revisiones reales: un PR de un repo con 16 proyectos Nx afectados y sin Stryker, y un PR del repo principal de trabajo revisado con agy (tres revisiones, una bloqueada por un `422`). El problema no está en `draft` ni en `publish` del primer intento. Está en el ciclo de re-revisión y en leer los resultados a mano.

Las convenciones son las de [`constitucion.md`](constitucion.md) y [`AGENTS.md`](../AGENTS.md). Este plan solo cambia lo que dice cada historia.

---

## 1. Decisiones tomadas

| Tema | Decisión |
|---|---|
| Versión | `0.3.2`, no `0.4.0`. Hasta la `1.0.0`, las minors (`0.x.0`) quedan reservadas para skills nuevos y las mejoras de un skill existente salen como patch. Con `bump-patch-for-minor-pre-major`, `feat` y `fix` suben el patch: no hace falta `Release-As`. Ninguna historia lleva `!` |
| Release | Igual que en v0.3.1: las historias entran en `main` con squash y el PR de release-please no se mergea hasta la historia 6 |
| `th-integration-context` | Sale de la hoja de ruta y pasa a [`ideas.md`](ideas.md) (Transversal), con lo que se aprendió al analizarlo |
| Cambios de JSON | Solo claves nuevas (compatibles). Si una historia necesita cambiar o quitar una clave, se decide antes con el usuario |

---

## 2. Evidencia

- **Repo con muchos proyectos y sin Stryker:** `nx affected` sobre unos 16 proyectos tarda 10 min o más por corrida. Fueron 8 mutaciones manuales, cada una con instalación más `affected` completo: más de 1 h. Dos proyectos fuera del diff con fallos previos obligaron a filtrar `tests.log` a mano (con colores ANSI). `jira issue view --comments 5` devolvió más de 30 KB.
- **Repo principal (con agy):** tests en ~92 s (6 proyectos) y Stryker en ~35 s, sin fallos. Las fricciones fueron estas:
  - cada push obligó a `close` + `pr`, que borra `node_modules`, `dist` y `.nx`;
  - `publish --yes` tras un merge de la base salió con `422` y forzó una revisión entera solo para alinear el head (ver §5: en la prueba del PR 70, esa premisa no se reprodujo);
  - el diff de la re-revisión se comparó a mano;
  - `no_coverage` se leyó a mano de `mutation.json`;
  - el PR enlazaba un issue de GitHub, no una clave de Jira.
- **A confirmar:** las sesiones pueden haber usado la 0.3.0. Antes de la historia 1, comprobar la versión instalada en el laptop del trabajo; si era anterior, descartar las fricciones que ya resolvió la 0.3.1 (timeout, `restore` en dry-run, `typecheck` y `lint` en Nx).

---

## 3. Historias (backlog v0.3.2)

Orden recomendado: primero el ciclo de re-revisión (1a, 1b y 2), luego los resultados (3 y 4) y al final lo pequeño (5 y 6). La 2 es independiente de la 1b (no compara diffs).

### Historia 1 — Re-revisión sin recrear el worktree (~5 h)

Dividida en dos al empezarla: la 1a cambia `th-wt` y la 1b, `th-review` y su skill.

#### Historia 1a — Actualizar el worktree en su sitio (mergeada, PR #67)

`feat: update PR worktrees in place for re-reviews`

- Antes, `th-wt pr <n>` salía con `4` si el worktree ya existía (`destination already exists`, `pr.sh`). Con un worktree `review/pr-<n>` abierto, ahora trae el head nuevo del PR y lo actualiza en el sitio. Conserva `node_modules`, `dist` y `.nx`. Dry-run por defecto, `--yes` para ejecutar. El JSON añade `updated: {from, to, forced}` y `dry_run`.
- Se niega (`4`) si hay mutaciones manuales sin restaurar, cambios locales en archivos versionados o commits propios posteriores al PR.
- Force push: resuelto en §5.

#### Historia 1b — Saber si el diff del PR cambió

`feat(th-pr-review): report whether the PR diff changed in start`

- `th-review start` informa si el diff del PR es idéntico al de la revisión anterior (solo avanzó la base), para que el `SKILL.md` no repita `test` ni `mutate` en ese caso. Clave nueva en el JSON: `same_diff` (`true`, `false` o `null` si no hay revisión anterior o falta algún commit). `start` sigue sin usar la red.
- «Idéntico» compara los archivos exactos que aporta el PR, antes y después. Si la base cambió un archivo que el PR también toca, cuenta como distinto.
- Los resultados anteriores solo se reutilizan si terminaron en verde; si no, se repiten.
- Con el diff idéntico y la revisión anterior publicada o pendiente, la re-revisión mira solo lo que avanzó la base. Si solo llegó a borrador, se revisa el PR completo: el autor no vio esos hallazgos.
- El `SKILL.md` de `th-pr-review` pasa de `close` + `pr` a la actualización en el sitio de la 1a.
- Actualizar `docs/th-pr-review.md` (flujo habitual y `start`) y el `SKILL.md` de `th-pr-review`.
- Tests: merge de la base y rebase con el diff idéntico, diff distinto, base que toca un archivo del PR, sin revisión anterior y commit viejo ausente.

### Historia 2 — Explicar los rechazos de GitHub en `publish` (~1,5 h)

`fix(th-pr-review): explain GitHub review rejections in publish`

Replanteada el 2026-12-20 al probar la premisa original en el PR 70 de este repo: GitHub aceptó un `commit_id` viejo tras un commit propio y tras mergear `main`, tanto en líneas cambiadas como sin cambiar, en reviews pendientes y con `COMMENT`. La idea original pasa a [`ideas.md`](ideas.md) («publish contra el head nuevo»).

- Si el POST de la review con `gh api` falla por una review pendiente (`one pending review per pull request`), salir con `4` indicando enviarla o borrarla en GitHub antes de reintentar, sin tocar `state.json`.
- Si falla por intentar aprobar o pedir cambios en un PR propio (`approve your own pull request` o `request changes on your own pull request`), salir con `4` indicando fijar `event: COMMENT` en `comments.md`, sin tocar `state.json`.
- En cualquier otro rechazo del POST, conservar el mensaje de GitHub y, si el head avanzó desde el borrador (`head_changed`), añadir `(PR head moved since the draft: <old> -> <new>)` con SHAs completos como traza por si la premisa original vuelve; sin cambios en los errores de `gh pr view`.
- Tests: el `gh` falso del smoke devolviendo los dos rechazos conocidos, otro rechazo con el head movido (añade la traza) y sin mover (mensaje intacto); verificando salida `4` y `state.json` intacto.

### Historia 3 — Resultados legibles en `test` y `mutate` (~4 h)

`feat(th-pr-review): report test results per Nx project`

- `test --json` en Nx añade una lista por proyecto: tareas, estado y si el proyecto toca archivos del diff. Así un fallo previo en un proyecto ajeno no parece del PR. Sin códigos ANSI en `failures`.
- `mutate --json` añade el detalle de los mutantes `no_coverage` (archivo, línea, mutador), como ya hace con `survivors`.
- Tests: el `nx` falso con un proyecto del diff en verde y otro ajeno en rojo, y un `mutation.json` con `NoCoverage`.

### Historia 4 — `test --projects` (~3 h)

`feat(th-pr-review): add --projects to test`

- `--projects <p,…>` corre solo esos proyectos Nx (`nx run-many`) en vez de `affected`. Para la mutación manual: probar solo los proyectos dueños del archivo mutado. Cubre también los archivos que Stryker omite por no tener configuración.
- El `SKILL.md` lo usa en el paso de mutación manual.
- Tests: el `nx` falso recibe `run-many` con los proyectos; `--projects` sin `nx.json` sale con `2`.

### Historia 5 — Ticket y datos del PR en el `SKILL.md` (~1 h)

`feat(th-pr-review): read linked GitHub issues and trim Jira output`

- Si el PR enlaza un issue de GitHub (`#<n>`, `Closes #<n>`), el agente lo lee con `gh issue view`.
- La descripción, si es fork y el estado de la CI se leen con `gh pr view` como un paso del `SKILL.md`, no a mano.
- Si el PR es del propio usuario, el `event` sugerido es `COMMENT`: GitHub no deja aprobar ni pedir cambios en un PR propio.
- Jira, sin `--comments` o con un límite: la descripción basta para revisar código.
- Tests: `tests/lint-skills.sh` sigue en verde (rutas fijas).

### Historia 6 — Credenciales en la URL de `origin` (~1,5 h)

`fix: mask credentials in unsupported origin URL errors`

- `unsupported origin URL: <url>` (`th-wt` y `th-review`) enmascara `user[:pass]@` antes de imprimir. Los skills no comparten archivos: el cambio se repite en los dos `lib.sh`.
- Tests: una URL `https://x-access-token:…@host/…` no soportada que no muestra el token.

---

## 4. Movido a `ideas.md`

- `th-review test`/`mutate`: saltar la instalación si el lockfile no cambió desde la última del worktree (17 s en el repo principal; no fue lo lento en el otro).
- `th-review`: mutación manual parcial cuando Stryker corre en otros paquetes del mismo PR.
- `th-review test`: tests de tiempos que fallan por la carga de una corrida completa; hoy se descartan corriéndolos a mano.
- `th-review publish`: publicar contra el head nuevo si el diff del PR no cambió (la historia 2 original; su premisa no se reprodujo).

---

## 5. Por verificar al empezar

- **Historia 1a (resuelto):** ante un force push no se usa `reset --keep`: se recrea la rama local `review/pr-<n>` en el head nuevo (`checkout --detach`, borrar la rama y volver a crearla). `th-review restore` y `th-wt close` leen la entrada `branch: Created` más antigua del reflog de la rama, y un reset la dejaría en el commit inicial. Se conservan los archivos ignorados y los de `pr-reviews/pr-<n>/`, incluido `state.json`. Detalle en [`th-worktree.md`](th-worktree.md) (`pr`).
- **Historia 1b:** tras un force push, el head viejo solo queda en el reflog de `HEAD` del worktree y git puede acabar borrándolo: `start` tiene que funcionar también sin ese commit.
- **Historia 2 (resuelto):** probado el 2026-12-20 en el PR 70 de este repo; el `commit_id` viejo no dio `422` tras un commit propio ni tras mergear `main` (tampoco en reviews pendientes ni con `COMMENT`). Los tres `422` confirmados en `errors[]` de GitHub son: `User can only have one pending review per pull request`, `Review Can not approve your own pull request` y `Review Can not request changes on your own pull request`.
- **Historia 3:** qué imprime Nx por proyecto en la versión del repo del trabajo (resumen final o líneas por tarea), para no depender de colores ni de la terminal.

---

## 6. Definition of Done — v0.3.2

- [ ] Las 7 historias (1a, 1b y 2 a 6) mergeadas en `main` con squash y título en Conventional Commits.
- [ ] En cada historia: `shellcheck` (en CI, el de `ubuntu-latest`: 0.11.0 en 2026-12), `tests/lint-skills.sh` y `tests/smoke.sh` en verde, en macOS y Ubuntu.
- [ ] `docs/th-worktree.md`, `docs/th-pr-review.md` y los `SKILL.md` afectados actualizados en la misma historia.
- [ ] Cada idea implementada, borrada de `docs/ideas.md` (las de §4 ya están allí).
- [ ] Tras la historia 6, mergear el PR de release-please: release `v0.3.2`.
