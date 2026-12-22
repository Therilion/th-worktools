# th-worktools — Plan de desarrollo v0.3.3

Patch de `th-pr-review`: revisiones de seguridad más completas, tests en repos sin lockfile de Node y mutaciones manuales más rápidas. Las ideas de las historias 1 a 3 vienen de [`ideas.md`](ideas.md).

Las convenciones son las de [`constitucion.md`](constitucion.md) y [`AGENTS.md`](../AGENTS.md). Este plan solo cambia lo que dice cada historia.

## 1. Decisiones tomadas
- **Versión:** `0.3.3`, sin `Release-As`. El PR de release-please se mergea tras la última historia.
- **Orden:** se empieza por la 2, que ya está detallada; luego la 1 y la 3. La 2 y la 3 tocan la misma parte de `test`: no van en paralelo.
- **Comando de tests:** línea `test <owner>/<repo> <comando completo>` en `review.conf`, ejecutada con `bash -c`. Solo vale si no hay `pnpm-lock.yaml` ni `package-lock.json`, y sin paso de instalación.
- **JSON:** `install` vale `null` en el dry-run cuando no hay instalación.
- **Corte por tiempo en una mutación manual:** no cuenta como test fallido ni como superviviente, en ningún repo.
- **Duración de la mutación:** se muestra lo que tardó la corrida en verde y cuántas mutaciones se harán, sin prometer un total: las estimaciones suelen fallar.
- **Reinstalar:** si cambia el commit del PR, o si hay cambios locales en el lockfile, en cualquier `package.json`, o en el `.npmrc` o el `pnpm-workspace.yaml` de la raíz. Se mira el commit porque los parches y el código que genera un `postinstall` cambian sin tocar el lockfile.

## 2. Historias

### Historia 1 — Criterio de seguridad
`feat(th-pr-review): check real input formats on security changes`
- Si el PR toca secretos, validación de entradas o permisos, la revisión enumera los formatos de entrada reales (documentación de la herramienta, no solo los casos del PR) y prueba que ninguno se salta el arreglo.
- El informe dice qué formatos se probaron y cómo. Solo cambian el `SKILL.md`, la plantilla y la referencia.
- Prueba manual: repetirla sobre el primer commit del PR 70; debe encontrar las URLs `<helper>::<url>`.

### Historia 2 — Comando de tests configurable
`feat(th-pr-review): run a configured test command without a lockfile`
- **Configuración:** `read_review_conf` acepta `test`, compara el repo sin distinguir mayúsculas y rechaza con `4` (archivo, línea y motivo) una línea sin comando, con un repo mal formado o acabado en `.git`, o repetida.
- **Ejecución:** mismo plazo, resumen y avisos que hoy. Al no instalar, vacía igual el log y no exige gestor ni `deps-prefix`. Un fork nunca lo ejecuta.
- **Opciones:** `--script` y `--projects` salen con `2` si aplica el comando configurado; `--base` se valida como hoy.
- **Mutación manual:** el `SKILL.md` trata `no supported lockfile` como «sin Stryker» si los tests configurados terminaron en verde. En ese caso no usa `--projects`.
- **Mensaje:** `no supported lockfile` indica que se puede declarar un comando en `review.conf`.
- **Documentación:** referencia, README, ayuda y ejemplo ficticio; avisar de no poner secretos en el comando, porque se muestra completo.
- **Tests:** ciclo real sin gestor (verde, mutar, `restore`, verde), rojo, corte por tiempo, log anterior sobrescrito, dry-run en texto y JSON, fork, lockfile con línea `test`, `deps-prefix` ausente, Nx sin lockfile, opciones rechazadas, errores de configuración y `mutate` sin lockfile.

### Historia 3 — No reinstalar sin cambios
`feat(th-pr-review): skip install when dependencies did not change`
- `test` y `mutate` saltan la instalación si no cambiaron el lockfile ni ningún `package.json` desde la última que terminó bien. Sin `node_modules`, o tras un fallo o corte, reinstalan.
- El plan dice si va a instalar o no, y el log se vacía igual.
- **Tests:** segunda corrida sin instalar en `test` y `mutate`; reinstala con lockfile cambiado, `package.json` de un paquete cambiado, `node_modules` borrado o instalación fallida; `restore` no obliga a reinstalar.

### Historia 4 — Respuestas del autor (fuera de la versión)
Dependía de poder probarla en un PR real, y no hay ninguno con un hallazgo crítico o mayor contestado por el autor. Pasó a [`ideas.md`](ideas.md) con lo ya decidido; la versión cierra con la 3.

## 3. Detalles decididos por historia
- **Historia 1:** criterio propio, solo si el PR toca seguridad; ejecutar los formatos en PRs del propio repo y razonarlo en forks.
- **Historia 3:** sin opción para forzar la reinstalación; basta con borrar `node_modules`.

## 4. Por verificar al empezar
- **Historia 3:** si `.npmrc`, `pnpm-workspace.yaml` o los parches de pnpm también obligan a reinstalar, y si la marca puede vivir dentro de `node_modules` (así desaparece con él).

## 5. Definition of Done — v0.3.3
- [x] Historias 1 a 3 mergeadas con squash.
- [x] `shellcheck`, `tests/lint-skills.sh` y `tests/smoke.sh` en verde en macOS y Ubuntu.
- [x] Referencia y `SKILL.md` actualizados en cada historia, y su idea borrada de `ideas.md`.
- [x] PR de release-please mergeado: release `v0.3.3`.
