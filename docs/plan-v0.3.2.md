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
  - `publish --yes` tras un merge de la base salió con `422` y forzó una revisión entera solo para alinear el head;
  - el diff de la re-revisión se comparó a mano;
  - `no_coverage` se leyó a mano de `mutation.json`;
  - el PR enlazaba un issue de GitHub, no una clave de Jira.
- **A confirmar:** las sesiones pueden haber usado la 0.3.0. Antes de la historia 1, comprobar la versión instalada en el laptop del trabajo; si era anterior, descartar las fricciones que ya resolvió la 0.3.1 (timeout, `restore` en dry-run, `typecheck` y `lint` en Nx).

---

## 3. Historias (backlog v0.3.2)

Orden recomendado: primero el ciclo de re-revisión (1 y 2), luego los resultados (3 y 4) y al final lo pequeño (5 y 6). La 2 depende de la 1: reutiliza la comparación de diffs.

### Historia 1 — Re-revisión sin recrear el worktree (~5 h)

`feat: update PR worktrees in place for re-reviews`

- Hoy `th-wt pr <n>` sale con `4` si el worktree ya existe (`destination already exists`, `pr.sh`). Con un worktree `review/pr-<n>` abierto, en vez de eso trae el head nuevo del PR y lo actualiza en el sitio. Conserva `node_modules`, `dist` y `.nx`. Dry-run por defecto, `--yes` para ejecutar, como hoy.
- Se niega (`4`) si hay mutaciones manuales sin restaurar o cambios locales en archivos versionados.
- `th-review start` informa si el diff del PR es idéntico al de la revisión anterior (solo avanzó la base), para que el `SKILL.md` no repita `test` ni `mutate` en ese caso. Clave nueva en el JSON.
- Actualizar `docs/th-worktree.md`, `docs/th-pr-review.md` y los dos `SKILL.md`.
- Tests: reabrir con commits nuevos, con force push, con mutación pendiente (rechazado) y un merge de la base con el diff idéntico.

### Historia 2 — `publish` con el head movido (~3 h)

`fix(th-pr-review): handle a moved PR head in publish`

- Reproducir el `422` de `publish --yes` cuando la base se mergeó en el PR después de `draft`.
- Si el diff del PR es idéntico (historia 1), publicar contra el head nuevo. Si no lo es, salir con un mensaje que pida `th-review start` en vez del `422` de GitHub.
- Tests: el `gh` falso del smoke con el head cambiado, con diff idéntico y distinto.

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
- La descripción y si es fork se leen con `gh pr view` como un paso del `SKILL.md`, no a mano.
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

---

## 5. Por verificar al empezar

- **Historia 1:** cómo actualizar el worktree ante un force push (`reset --keep` o volver a crear la rama local) sin perder los archivos que `th-wt close` conserva (`kept`) ni romper `state.json`.
- **Historia 2:** la causa exacta del `422`: el `commit_id` viejo del cuerpo de la review (`publish.sh`) o una review pendiente previa.
- **Historia 3:** qué imprime Nx por proyecto en la versión del repo del trabajo (resumen final o líneas por tarea), para no depender de colores ni de la terminal.

---

## 6. Definition of Done — v0.3.2

- [ ] Las 6 historias mergeadas en `main` con squash y título en Conventional Commits.
- [ ] En cada historia: `shellcheck` (0.9.0 en CI), `tests/lint-skills.sh` y `tests/smoke.sh` en verde, en macOS y Ubuntu.
- [ ] `docs/th-worktree.md`, `docs/th-pr-review.md` y los `SKILL.md` afectados actualizados en la misma historia.
- [ ] Cada idea implementada, borrada de `docs/ideas.md` (las de §4 ya están allí).
- [ ] Tras la historia 6, mergear el PR de release-please: release `v0.3.2`.
