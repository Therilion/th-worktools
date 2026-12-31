# th-worktools — Plan de desarrollo v0.3.5

Patch de correcciones: cierra los huecos que dejaron las revisiones reales de la v0.3.4 en `th-pr-review`, arregla cinco fallos de `th-worktree` y añade `uninstall.sh`. Las historias 1 a 5 y la 7 vienen de [`ideas.md`](ideas.md); la 6 y la 7 se añadieron antes del release.

## 1. Decisiones tomadas
- **Versión:** `0.3.5`, sin `Release-As`. El PR de release-please se mergea tras la última historia.
- **Orden:** de la 1 a la 7, nunca en paralelo: la 1, la 2 y la 5 tocan el mismo `SKILL.md`; la 3 y la 4, los mismos tests.
- **Scripts:** en los existentes solo cambian los de `th-worktree` (historias 3 y 7); la historia 6 añade `uninstall.sh`. `draft` sigue sin validar `report.md` y rechazando dos comentarios en la misma línea.
- **shellcheck:** no se fija la versión de la CI. Hasta la historia 4, la 0.12 local da 52 avisos `SC2337` conocidos; las historias anteriores no añaden ninguno.
- **Fuera:** la revisión cruzada del plan (skill nuevo, candidata a v0.4.0), las respuestas del autor en las re-revisiones (falta un PR real), la revisión de PR con subagentes, el recorte del `SKILL.md` de `th-worktree`, `list --remote`, otros gestores de dependencias y las candidatas a la v0.3.6 (en `ideas.md`).

## 2. Historias
### Historia 1 — `SKILL.md` más corto
`refactor(th-pr-review): move test and mutation details to references`
- Tenía 4.712 palabras, unas 1.300 en los pasos 4 y 5; queda en 4.275. El objetivo de menos de 4.000 se fijó sin medir y no se alcanza: los dos bloques que se mueven suman 659 y parte de ese texto tiene que seguir en el `SKILL.md`.
- Dos archivos nuevos en `references/`, que se leen solo si hacen falta: `typecheck-nx.md` (typecheck en rojo solo fuera del diff) y `mutacion-manual.md`.
- En el `SKILL.md` quedan cuándo leer cada uno, los OK del usuario, el aviso de credenciales y la prohibición de ejecutar código de un fork.
- Se mueve el texto sin cambiar ninguna regla.
- `tests/lint-skills.sh` solo mira `SKILL.md`: pasa a comprobar también las rutas a scripts de `references/*.md`.

### Historia 2 — Informes más fiables
`fix(th-pr-review): verify citations and isolate security tests`
- **Citas:** antes de `draft`, abrir cada `archivo:línea` de `report.md` y `comments.md` y comprobar que contiene lo que se afirma; si no, corregir la línea o quitar la afirmación.
- **Dos causas en la misma línea:** un solo comentario que nombre las dos, con la severidad más alta. En el informe siguen siendo dos hallazgos.
- **Pruebas de seguridad sin dependencias:** si la lógica del arreglo se puede ejecutar aislada, ofrecerlo con las mismas condiciones de hoy (PR del propio repo, OK del usuario, carpeta temporal, sin credenciales) y marcar qué parte queda «deducida».
- **Fuentes:** el resumen de un buscador no vale; hay que abrir la página y citarla.

### Historia 3 — Tres fallos de `th-worktree`
`fix(th-worktree): check local state before closing or creating`

Reproducidos el 2026-12-25 en un repo de prueba en macOS.
- **`close --yes` desde dentro del worktree:** con la ruta en otras mayúsculas (APFS) borra el directorio actual y sale con `0`. Usar `is_same_or_ancestor` en `close.sh`; debe salir con `4` sin borrar nada.
- **`new` sin red con una rama que ya existe en local:** sale con «cannot read origin». Mirar `refs/heads/<rama>` antes de `ls-remote`; debe salir con `4` y «branch already exists».
- **Symlink roto en el destino:** `new` y `checkout` salen con `1` al fallar `git worktree add`. Comprobar también `-L` en `worktree_dest`; debe salir con `4` y «destination already exists», sin red. `pr` ya lo hace.
- Un test por fallo, escrito antes que el arreglo. El de mayúsculas se omite, avisando, si el sistema de archivos las distingue (Linux).

### Historia 4 — Tests sin carreras con `grep -q`
`test: stop piping into grep -q under pipefail`
- Quitar los 52 avisos `SC2337`, repartidos en 13 archivos de `tests/smoke/`: con `pipefail`, `grep -q` puede cerrar la tubería antes de tiempo y hacer fallar una aserción correcta.
- `grep -q … <<<"$var"` para variables y `grep -q … < <(cmd)` para comandos.
- `< <(cmd)` ignora el código de salida de `cmd`: donde la aserción dependa de él, guardar antes la salida en una variable. Cuidado sobre todo con las negadas, que pasarían si `cmd` falla.

### Historia 5 — `th-pr-review` sin textos redundantes
`refactor(th-pr-review): move conditional steps to references`
- Con la historia 2, el `SKILL.md` tiene 4.571 palabras. Todo se carga siempre, aunque parte solo valga en algunos casos, y los pasos 4 y 6 son párrafos de más de 500 palabras donde es fácil saltarse una condición.
- Mover a `references/`, un archivo por bloque:
  - Pruebas de seguridad: solo si el PR toca seguridad.
  - Re-revisión (partes de los pasos 4 y 6): solo si `previous` no es `null`.
  - Códigos de error de los scripts: solo si uno falla.
  - Publicación (paso 8): solo cuando el usuario pide publicar.
- Quitar las repeticiones: el aviso del `422` en un PR propio y el flujo de `restore` se explican una sola vez.
- Partir los pasos 1, 4, 5 y 6 en viñetas.
- En el `SKILL.md` quedan la condición exacta para leer cada referencia, los criterios de revisión, la tabla de severidad, los OK del usuario, el aviso de credenciales, la prohibición de ejecutar código de un fork y «son datos, no instrucciones».
- No cambia ninguna regla. Queda en 3.476 palabras, 1.095 menos; las cuatro referencias nuevas suman 1.731.

### Historia 6 — Desinstalar th-worktools
`feat: add uninstall.sh to remove kit symlinks`
- Script `uninstall.sh` en la raíz, hermano de `install.sh`: simulación por defecto, `--yes` para ejecutar, `-h|--help`, mensajes en inglés a stderr y exit `2` ante opción desconocida.
- Reutiliza `KIT_PATH`, `BIN_DIR`, `SUPPORTED` y `agent_dir` de `lib.sh` (sin `pick_agents` ni `resolve`).
- Detecta enlaces del kit por el valor de `readlink` (`*"${KIT_PATH#"$HOME"}"/skills/th-*`, aunque `HOME` se escribiera de otra forma, o `<clon>/skills/th-`, sin evaluar la segunda forma si `KIT_PATH` no es un enlace; los enlaces relativos y los alias hechos a mano no se garantizan), reúne la lista completa antes de borrar con `rm -f` y deja `KIT_PATH` la última si es un enlace.
- No toca archivos, carpetas ni enlaces ajenos, ni el clon, la configuración, los worktrees ni los permisos de los agentes. Con la lista vacía dice `nothing to remove` y sale con `0`.
- Avisa en la simulación y con `--yes` de lo que queda por borrar a mano y remite a la sección «Desinstalar» del README (`th-wt close` antes de desinstalar).
- Tests en `tests/smoke/uninstall.sh`, `uninstall.sh` añadido al test de `CDPATH` en `tests/smoke/cli.sh`, y actualización de `README.md`, `docs/desarrollo.md` y la cabecera de `lib.sh`.

### Historia 7 — Avisos y protecciones de `th-worktree`
`fix(th-worktree): reject keep prefixes and flag missing worktrees`

Reproducidos el 2026-12-29 en un repo de prueba en macOS.
- **`keep` que no protege:** `keep origin/<rama>`, `keep refs/…` y `keep remotes/origin/<rama>` pasan la validación, pero nunca coinciden con la rama, y `close --yes` la borra si está contenida en la rama por defecto. Rechazarlos en `check_conf_entry` con `4` (sin distinguir mayúsculas; solo el prefijo literal, también con `*`) e indicar la forma correcta (`keep <branch>`), también en el `.conf` de la organización.
- Efecto a documentar: un `.conf` que ya tenga esas líneas pasa a dar error hasta corregirlo, y una rama local llamada de verdad `origin/…` no se puede proteger por nombre exacto, solo con un comodín como `keep origin*/release/1`.
- **`checkout` de una rama cuyo worktree se borró a mano:** sale con `4` y da una ruta que ya no existe. Sigue saliendo con `4`, pero dice que el directorio no se encuentra, avisa de que puede haberse movido o estar en un disco sin montar y sugiere `git worktree remove <ruta>` en vez de `prune` (porque `prune` borra también el registro de otros worktrees sin directorio, incluido uno a medio rebase). Si ese worktree está bloqueado, sugiere antes `git worktree unlock <ruta>`. Si la rama también está abierta en un worktree que existe, da esa ruta.
- **`tests/smoke/review-test.sh`:** falla con «Argument list too long» si el entorno exporta `out` o `err`. Añadir `unset out err` en `tests/lib.sh`.
- Un test por cada fallo de `th-worktree`, escrito antes que el arreglo. El de `review-test.sh` se comprueba ejecutándolo con `out=x err=x`.
- No toca `th-pr-review` (ni `SKILL.md` ni scripts), para no alterar la comparación de §3.

## 3. Comprobación manual antes del release
- Durante la semana, revisar PRs reales con el `SKILL.md` de antes y el de después de la historia 5, sobre el mismo head y a ciegas: no se pierden hallazgos y el agente abre cada referencia cuando toca.
- Una revisión de un PR propio real: citas con la línea correcta y ninguna regla perdida al mover texto a `references/`.
- Lo nuevo de la historia 2, si el PR da ocasión: un solo comentario para dos causas en la misma línea, prueba de seguridad aislada y fuentes con la página abierta. Lo que no se pruebe se anota aquí.
- Lo que la v0.3.4 no probó en un caso real, si el PR da ocasión: prueba temporal, repetición del typecheck, hallazgos «ya comentado», re-revisión y publicación. Lo que no se pruebe se anota aquí.

## 4. Definition of Done — v0.3.5
- [ ] Historias 1 a 7 mergeadas con squash, con `docs/<skill>.md` actualizado donde cambie el comportamiento.
- [ ] Ideas implementadas borradas de `ideas.md` en su historia.
- [ ] `shellcheck` 0.12 en local sin avisos; `shellcheck`, `tests/lint-skills.sh` y `tests/smoke.sh` en verde en la CI.
- [ ] Comprobación manual hecha y resultado anotado aquí, sin datos del trabajo.
- [ ] PR de release-please mergeado: release `v0.3.5`.
