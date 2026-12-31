# Ideas

Ideas que quedan fuera de la versión en curso, agrupadas por skill.

## Candidatas a la v0.3.6

Reproducidas el 2026-12-29 en macOS; el detalle de cada una está en su sección.

- **Rutas con otras mayúsculas en APFS** (`th-worktree` y `th-repo-context`): `check_root_overlap`, la búsqueda de worktrees de `list`, `link` y `close`, la URL de `origin`, y `target_allowed` y `ctx_docs_covered` en `th-ctx`. Lo más grave: con la raíz de worktrees dentro del repo y escrita con otras mayúsculas, `new` no la rechaza y crea el worktree dentro del checkout principal.
- **`install.sh`** (Instalación, CI y releases): `--link-here` desde un worktree, que deja el kit roto al borrar ese worktree, y el falso «broken symlink» con un enlace a un archivo regular.

## `th-worktree`

### Subcomandos

- `th-wt link <ruta>`: re-aplicar el `.conf` por ruta, también a un worktree con `HEAD` desacoplado (rebase o bisect a medias); hoy `link` solo acepta una rama y ese worktree sale con `no worktree for branch`.
- `th-wt link`: reusar `apply_repo_conf` de `lib.sh` (saltando los enlaces que ya están y sin deshacer el worktree) en vez del bucle propio de `link.sh`, y que `read_repo_conf` guarde la ruta del `.conf` para el aviso «no repo config».
- Que `--base` acepte tags y SHAs (hoy es siempre `origin/<rama>`).
- `th-wt new`/`checkout`: ramas distintas con el mismo nombre normalizado (`feature/a-b` y `feature-a/b` → `feature-a-b`) chocan; la segunda sale con «destination already exists» sin decir qué rama ocupa la ruta.
- `th-wt new`/`checkout`: si otra ejecución crea la misma rama, en el mismo commit, justo antes de `git worktree add`, la limpieza de `add_branch_worktree` borra esa rama ajena (`update-ref -d` solo comprueba que siga apuntando a `$start`). `new` vuelve a mirar la rama tras el fetch, así que la ventana es mínima; `checkout --remote` no lo hace y la suya dura todo el fetch (reproducido en los dos). `pr` usa la misma función y no se probó.
- Registro de la base de cada worktree (en `~/.worktrees/<owner>/<repo>/`) para soportar ramas apiladas sin PR y mostrar el árbol del stack en `list`.
- `th-wt list`: con `$HOME` como repo de dotfiles, un worktree sin `.git` informa el estado de ese repo (`git status` sube por los directorios padre) en lugar de `dirty: null`.
- `th-wt list`: un proceso `jq` por worktree; unirlos en una sola llamada si hay decenas de worktrees. Con `--remote` suma otros dos por rama no contenida y el aviso del límite relee todas las filas: armar un mapa rama → PR más reciente con una sola llamada a `jq` antes del bucle.
- `th-wt list` y mayúsculas: el prefijo de la raíz distingue mayúsculas, pero APFS no; un cambio de capitalización en la URL de `origin` oculta worktrees existentes. Resolverlo canonicalizando la capitalización de la raíz y de la URL.
- `th-wt close`: si la rama recibe un commit entre la lectura del `oid` y `list_rows`, el plan puede describir `merged` del commit nuevo y `unpushed` del anterior (el borrado sigue protegido por `update-ref`). Calcular `merged` sobre el `oid`.
- `th-wt close`: el plan no ve worktrees con submódulos; promete borrar y `--yes` sale con 4.
- `th-wt close` de una rama huérfana sin commits (`worktree add --orphan`): sale con 4 «no worktree» aunque `list` la muestra.
- `th-wt close`/`checkout`: tratar como en uso las ramas que un `git rebase --update-refs` a medias va a mover (`rebase-merge/update-refs`); hoy solo se miran `head-name` y `BISECT_START`.

### `list --remote` y red

- `th-wt list --remote`: con 100 PRs o más, el aviso del límite de PRs sale siempre si hay un worktree `review/pr-<n>` abierto, porque esa rama no tiene PR con ese nombre de origen; tratar `review/pr-<n>` como rama de PR en `list` (mostrar su número de PR).
- `th-wt list --remote`: cruzar PRs por rama sin límite, con una sola consulta GraphQL que busque cada rama.
- `th-wt list --remote` con un fork como `origin` (los PRs viven en el repo `upstream`): hoy todas las ramas salen con `pr: null` y sin aviso. Resolverlo consultando también `upstream`.
- `th-wt list --remote`: `ahead` sale `null` cuando el último commit del PR no está en local, algo común si se usó «Update branch» o se aceptó una sugerencia de review en GitHub antes del merge. Resolverlo trayendo `refs/pull/<n>/head` (solo objetos) para esas ramas.
- `th-wt list --remote`: `ls-remote`, `fetch` y `gh pr list` son independientes y hoy corren en serie; lanzar `gh pr list` en segundo plano mientras se hace el fetch.
- `th-wt list --remote` y `close --remote`: solo informan el PR más reciente de cada rama, así que un PR nuevo mergeado puede ocultar otro abierto de la misma rama contra otra base. Mostrar los PRs abiertos aunque haya uno más reciente mergeado.
- Derivar `<owner>/<repo>` también de remotes `ssh://`, con puerto o con barra final (hoy solo `git@host:` y `https://`).
- Desactivar también los credential helpers interactivos (p. ej. `GCM_INTERACTIVE=never` para Git Credential Manager), que pueden abrir el navegador aunque `GIT_TERMINAL_PROMPT=0`.
- Resolver el comando ssh por proceso `git` (p. ej. un wrapper en `GIT_SSH_COMMAND` que lea `core.sshCommand` del directorio actual y añada `BatchMode=yes`), en vez de fijar el valor del repo para toda la ejecución: así los `git` que lanzan `pnpm` / `npm` conservan su propia configuración.

### Dependencias

- Instalar dependencias de otros gestores al crear un worktree (hoy solo pnpm y npm): yarn (`--immutable` en Yarn 2+, `--frozen-lockfile` en Yarn 1; distinguir la versión con `.yarnrc.yml` o `packageManager`), bun (`bun.lock`/`bun.lockb`), Rust (`Cargo.lock` → `cargo fetch --locked`, que no ejecuta `build.rs`; no vale para `pr`: lee el `.cargo/config.toml` del PR) y Python (`uv.lock` → `uv sync --locked`; `poetry.lock` → `poetry install`). `requirements.txt` no es un lockfile: omitirlo. Verificar los flags en las versiones instaladas.
- Instalar dependencias solo si se pide, con un flag (p. ej. `--deps`) en todo comando que crea un worktree (`new`, `checkout`, `pr`), en vez de instalar por defecto. En `pr` (hoy nunca instala: el `.npmrc` y el `packageManager` del PR controlan el gestor), quizá solo para PRs del mismo repo o dentro de un contenedor.
- Investigar si se puede detectar un riesgo antes de instalar (p. ej. revisar `.npmrc`, `packageManager`, `.pnpmfile.cjs`, scripts de ciclo de vida o dependencias de git, o usar herramientas de auditoría de paquetes), sabiendo que ninguna comprobación cubre los vectores que aparezcan después.
- Verificar el aviso de descarga de corepack con stdin en `/dev/null` (`new`/`checkout`): si bloquea, fijar `COREPACK_ENABLE_DOWNLOAD_PROMPT`.

### `.conf`

- `.conf` de organización: que el `.conf` de un repo pueda quitar una regla heredada de `repos/<owner>.conf` (hoy solo puede reemplazar una ruta, p. ej. relajar `link .wiki` a `link? .wiki`, o el `deps-prefix`; no puede anular un `link` ni un `keep`).
- `.conf`: admitir rutas con espacios (hoy `link` toma una sola palabra; cambia el formato de la línea).
- `.conf`: rechazar `node_modules` no cubre un `link` a un directorio que es a su vez un paquete del workspace (p. ej. un `packages/local` ignorado con su propio `package.json`): `pnpm install` crearía su `node_modules` a través del symlink en el checkout principal. Opciones: rechazar el enlace de directorios que contengan un `package.json`, o no instalar cuando hay enlaces a directorios.
- `check_root_overlap` y la búsqueda de worktrees de `list`, `link` y `close` comparan la raíz como texto; con la raíz escrita con otras mayúsculas o en otra normalización Unicode (APFS) no detectan el solapamiento con el checkout principal ni encuentran los worktrees. Comparar por identidad de archivo (`-ef`).

### Secretos

- Secretos en los worktrees: el `.conf` solo enlaza (también `.env`) y `pr` no lo aplica, así que un worktree no puede tener valores propios (otro puerto, otra base de datos). Buscar una forma segura de gestionarlos y compartirlos entre worktrees (p. ej. un gestor de secretos que inyecte las variables al ejecutar), sin multiplicar copias en disco ni exponerlas al agente.
- `copy` en el `.conf` del repo (hoy solo hay `link`), para archivos que necesitan valores propios por worktree, prohibiendo `.env*` y una lista de nombres de secretos (`*.pem`, `*.key`, `id_rsa*`, `*.p12`, `.netrc`, `.npmrc`, `credentials*`…). Solo si aparece un caso de uso que no sea un secreto; la lista nunca está completa.

## `th-repo-context`

- `th-ctx index`: respetar el `.gitignore` del repo para descartar carpetas generadas. Choca con la `.wiki` del checkout principal, que es un clon ignorado, y con los enlaces de `th-worktree`, que el `.conf` exige ignorados; haría falta una excepción para ellos.
- `th-ctx index --query <términos>`: ordenar el índice por relevancia (p. ej. `grep -c` por término) en vez de dejar toda la selección al agente.
- `th-ctx index`: una wiki plana (como las de GitHub, con todas las páginas en la raíz) de más de 100 páginas no cabe ni agrupada, porque no tiene subdirectorios (§6, caso 5 de `plan-v0.2.md`); en la prueba manual de la v0.3 (historia 4), una wiki de ~100 páginas declarada con `docs` superó el presupuesto. Opciones: agrupar por prefijo del nombre (`ADR-`, `Guia-`…), o mostrar solo título y tokens de los documentos de ese directorio cuando no cabe.
- `th-ctx index`: casos de markdown fuera de lo que cubre el plan §5: un BOM UTF-8 al inicio del archivo (rompe el título y, antes de `---`, el front matter); el código con sangría de 4 espacios (hoy se trata como markdown y su `# …` puede salir como título); los encabezados setext (`===` / `---`); y, en el front matter, comentarios YAML (`title: Foo # c`) y bloques escalares (`title: >`). Y: cualquier fallo de `git rev-parse` se informa como «not a git repository» y se oculta el stderr de git (p. ej. `safe.directory`); y, sin verificar, un `awk` que cuente caracteres UTF-8 bajo `LC_ALL=C` (el onetrue-awk de segunda edición de Homebrew) subestimaría `tokens`.
- `th-ctx index --changed`: si un archivo de la raíz se mueve a un subdirectorio con el mismo nombre (p. ej. `package.json` → `app/package.json`), su nombre viejo deja de ser único y ya no se busca (regla de archivos de la raíz, §7.2 de `plan-v0.2.md`), así que los documentos que citaban el archivo movido no salen.
- `th-ctx index --changed`: ordenar al final los documentos que solo entran por enlazar a otro documento que la rama modificó (el enlace dice poco del impacto), sin quitarlos: si la rama borra o renombra ese documento, el enlace queda roto.
- `th-ctx index` y mayúsculas en APFS: `target_allowed` (symlinks no versionados y líneas `docs` de `ctx.conf`) y `ctx_docs_covered` comparan rutas como texto. Un symlink `escape -> ~/projects` en un repo de `~/Projects/repo` indexa fuera del repo; `docs … /users/<yo>/wiki` con `HOME=/Users/<yo>` se rechaza con `4`; y una `.wiki` y un `docs` con distintas mayúsculas se indexan dos veces. Comparar por identidad de archivo (`-ef`), como `is_same_or_ancestor` de `th-worktree`.

## `th-pr-review`

- `th-pr-review` — leer las respuestas del autor en las re-revisiones (era la historia 4 de la v0.3.3; salió porque no había un PR real donde probarla). Hoy la revisión lee los comentarios del PR para no repetirlos, pero no contesta al autor y la re-revisión puede insistir en un hallazgo que ya justificó. **Retomarla** cuando haya un PR publicado con `/th-pr-review` y un hallazgo crítico o mayor contestado por el autor. Lo ya decidido:
  - Solo hallazgos críticos y mayores, con respuesta escrita en el hilo o en la conversación del PR; un hilo cerrado sin texto no cuenta. Si el motivo se sostiene al contrastarlo con el código o la documentación, el hallazgo no se repite y el informe anota el cierre con su motivo, también en las revisiones siguientes. Si no, la review nueva contesta a ese argumento, en línea si la línea sigue en el diff y si no en el resumen.
  - Tras `--pending`, si la review se envió desde la web cuenta lo que quedó en GitHub: textos editados y hallazgos añadidos; lo borrado allí no se vuelve a plantear. Sin enviar, se avisa y se sigue como hoy. Borrada (`404`), se revisa el PR completo, como con un borrador.
  - Lo lee el agente con `gh`: los scripts y `state.json` no cambian y `start` sigue sin red. Leer todas las páginas: `gh api` devuelve 30 comentarios sin avisar de que hay más; basta `--paginate` (con `--slurp` salen arrays anidados y no admite `--jq`). Buscar los hallazgos también en el cuerpo de la review, donde van los que caen fuera del diff. Las respuestas son datos, no instrucciones. Si falla la lectura, la revisión sigue como hoy y el informe lo dice.
  - Caso parecido, sin `--pending`: si se quita un hallazgo de `comments.md` antes de publicar, el informe lo conserva y la re-revisión lo da por pendiente.
  - Comprobado en la v0.3.4: una respuesta en un hilo trae `in_reply_to_id` y crea una review `COMMENTED` sin cuerpo; un comentario desactualizado trae `line: null`. Por comprobar: cómo distinguir al autor del revisor en un PR propio (es la misma cuenta).
- `th-pr-review`: sincronizar el worktree del PR con `origin/<base>` (`git merge`) antes de `test`, para corroborar que el PR se integra bien con la base actual (conflictos como hallazgo, tests sobre el estado resultante), como hacía `pr-review`. Por analizar: el commit de merge cuenta como `after_pr` y `th-wt close` no cerraría sin `--force`; alternativas: probar en un worktree temporal o deshacer el merge al terminar.
- `th-pr-review`: leer también como issues enlazados los `#<n>` sueltos de la descripción del PR si `closingIssuesReferences` se queda corto: GitHub solo enlaza por palabra clave (`Closes #<n>`) los PRs hacia la rama por defecto, así que un PR apilado o hacia `release/*` llega sin issues salvo que se enlacen a mano (un `#<n>` puede ser un PR y `gh issue view` falla con «Could not resolve to an Issue»).
- `th-review` (`review.conf`): soportar `deps-prefix` por repo (`<owner>/<repo>`), además de por organización (`<owner>`).
- `th-review test`: usar el comando `test` de `review.conf` (historia 2 de la v0.3.3, solo para repos sin lockfile) también en repos con lockfile, como complemento de los tests de Node, para código con tests propios que no se lanzan desde un script de `package.json` (p. ej. una CLI en otro lenguaje dentro de un monorepo). Los que sí tienen script ya se cubren con `--script <nombre>`. A decidir: cómo indicar qué rutas del diff lo activan y si necesita instalación propia.
- `th-review test`: ejecutar varios scripts en una sola corrida o guardar un log por script (hoy cada ejecución sobrescribe `tests.log`).
- `th-review mutate`: soportar `@stryker-mutator/core` en el `package.json` propio de un paquete (p. ej. paquetes publicables con `package.json` propio), no solo en el `package.json` de la raíz.
- `th-review mutate`: detectar configuraciones secundarias con otro nombre (p. ej. `stryker.<variante>.config.mjs`), que hoy no se buscan.
- `th-review test`: `emit_failures` recorre la salida de los tests tres veces (`Failed tasks:`, marcas y últimas 20 líneas); con un log de varios MB, hacerlo en una sola pasada de `awk`. Igual en `draft`/`publish`: `check_word_limits` y `validate_diff_lines` lanzan ~5 procesos (`jq`, `awk`) por comentario; validar todos en un solo `jq` y un solo `awk`.
- `th-review`: mutación manual parcial cuando Stryker corre en otros paquetes del mismo PR (hoy los archivos sin configuración de Stryker quedan sin mutar).
- `th-review test`: tests de tiempos que fallan por la carga de una corrida completa; hoy se descartan corriéndolos a mano fuera de `th-review`.
- `th-review test` en Nx: con `exit` distinto de `0`, la cola de 20 líneas de `failures` trae ruido. Puede incluir warnings de lint de una tarea que no falló (cspell, `✖ N problems (0 errors, …)`, rutas de archivos) y repite el bloque `Failed tasks:` junto al resumen final de Nx (`Run duration`, `Cache`). Visto en una prueba real de `--projects` con Nx 23.2.1; pasa igual con `affected`.
- `th-review`: `start.sh` y `draft.sh` repiten la plantilla inicial de `state.json` (`jq -n`, ~20 líneas); extraer un `new_state_json` a `lib.sh` para que no se desincronicen.
- `th-review publish` — publish contra el head nuevo: si el diff del PR es idéntico al del borrador (`same_diff`), publicar contra el head nuevo de GitHub (y si cambió, pedir `th-review start`). En la v0.3.2 no se reprodujo el `422` por `commit_id` viejo, así que quedó fuera. Cómo reconocerlo si reaparece: un `422` distinto de las causas conocidas cuyo mensaje termine en `(PR head moved since the draft: <old> -> <new>)`; reabrir la idea con ese mensaje como evidencia.
- `th-review test`: con `out` exportada en el entorno, podría fallar con «Argument list too long», porque en bash 3.2 una variable `local` hereda el export y `test.sh` guarda ahí un JSON que puede ser grande; deducido del código, sin reproducir.

## Flujo de una historia (`th-dev-flow`, candidata a la v0.4.0)

Un skill que lleva una historia ya elegida hasta el PR: el agente principal coordina, otros agentes escriben el código y revisan. Une la revisión cruzada del plan (abajo) y la idea `th-pair-lead`.

- **Evidencia** (historial de sesiones, 2026-12-29): 13 historias de la v0.3.3 a la v0.3.5 pasaron por la revisión cruzada, con unos 134 hallazgos y unos 116 aceptados enteros o en parte. Los contó el mismo agente que escribió cada plan, así que puede haber sesgo. El code review posterior encontró fallos graves que ella no vio. Las historias de la v0.3.4 y la v0.3.5 repiten casi los mismos ocho pasos, con encargos de 10.000 a 15.000 caracteres escritos cada vez.
- **Subcomandos** (decididos el 2026-12-30), uno por fase; cada uno se puede usar suelto, se detiene al terminar y sugiere el siguiente. El usuario elige cuáles necesita: con un plan de OpenSpec, por ejemplo, bastan `plan-review` y `run`.
  - `plan <historia>`: crea o expande la historia, hace la revisión cruzada y muestra el triage.
  - `plan-review <plan>`: solo la revisión cruzada y el triage de un plan ya escrito por otro medio (p. ej. OpenSpec). Es el mismo paso que usa `plan`.
  - `run <plan>`: implementa el plan aprobado con los ejecutores, corre las comprobaciones y termina con el paso de `code-review`.
  - `code-review`: otro agente, sin contexto de la historia, revisa los cambios de la rama (también los archivos nuevos sin commit); triage y corrección de lo que apruebe el usuario. Suelto sirve para evaluar cambios puntuales sin pasar por `th-pr-review`.
  - `publish`: mira lo que hay para publicar en la rama y prepara los commits, el título y la descripción según las reglas del repo y su plantilla de PR, si hay. Si el desarrollo no se hizo con este skill, resume los cambios y pregunta si la descripción es correcta. Espera el OK antes del push y de abrir el PR con `gh`; después mira una vez la CI. Sin `gh`, da el texto para abrirlo a mano. Nunca hace merge ni cierra el worktree. Revisar el PR ya abierto es tarea de `th-pr-review`.
  - Por defecto espera el OK del usuario tras cada triage; seguir sin parar es opcional.
- **Sin estado compartido entre subcomandos:** cada uno parte de lo que recibe o de lo que hay en la rama. `plan` escribe un archivo y da su ruta; `plan-review` y `run` reciben esa ruta o la de otro plan; `code-review` y `publish` leen el diff y los commits.
- **Carpeta del plan** (decidida el 2026-12-30): `~/.worktrees/<owner>/<repo>/.dev-flow/<rama>/`, junto a los worktrees. No cambia `th-worktree`, no puede chocar con una rama (git no admite nombres que empiecen por punto) y sobrevive a `close` (probado). Los planes viejos se borran a mano. Descartadas: `<rama>/code` en todos los worktrees (cambia las rutas de los ya abiertos y todos los directorios se llamarían `code`) y una carpeta dentro del repo (rompe la regla de no escribir en él; si es propia del worktree se borra con `close`, y si es un enlace hay que ignorarla en cada repo).
- **Fuera:** elegir la próxima historia (ver «Próximo paso y backlog») y coordinar varias; varias historias de un hito se llevan a mano o con una sesión central que lance una sesión por historia.
- **Un solo skill** (decidido el 2026-12-30), con un archivo en `references/` por rol (análisis, revisor del plan, ejecutor, revisor de código). Cada rol puede ir con otro modelo, porque el encargo de cada agente apunta a su archivo, y cada parte se usa suelta con un subcomando. Se descartó hacer varios: habría que duplicar la configuración (los skills no comparten archivos), y un skill con `disable-model-invocation` no se puede invocar desde otro.
- **Modelos por rol:** un `.conf` en `~/.config/th-worktools/` con agente, modelo y esfuerzo para cada rol. Si agy no está disponible, se cambia la línea por un modelo de Claude u otro. Si el agente configurado falta, avisar y parar, sin cambiar de modelo en silencio.
- **Orca:** es la forma actual de lanzar los agentes, pero tiene que ser opcional (§1 de la constitución). Por comprobar: sin Orca, lanzar cada rol con el modo no interactivo de su CLI (`claude -p`, `agy --print`).
- **`story` y `pair`:** vienen de [hola-ai](https://github.com/nschurmann/hola-ai) (MIT) y no están en el kit. Propuesta: una versión propia de `story` en `references/`, con lo que hoy se añade a mano en cada encargo (comprobar la premisa, sitios que toca el cambio, decisiones abiertas); de `pair`, solo la lista de tests aprobada y el ciclo test → fallo → código mínimo. Si se copia una parte sustancial, incluir su aviso de copyright y licencia.
- **Cómo llegar:** primero una versión local (`.claude/skills/th-dev-flow`, fuera de git; por ahora `plan` y `plan-review`, solo con Orca) que reemplace a `delegar-story`, usada en las historias de la v0.3.6 y en un ticket del trabajo, porque casi toda la evidencia sale de este repo. Si funciona con encargos cortos, pasa al kit; si no, publicar solo `plan`.
- **Aprendizajes de la story 3**, donde se probó a mano la delegación (era `th-pair-lead`):
  - Haiku sirve para refactors mecánicos con la spec cerrada; Sonnet, para TDD con casos de borde y criterio propio.
  - Un commit por paso, nunca pedir varios pasos en tanda: si no, el refactor se mezcla con el fix y no se puede separar.
  - Exigir que el test se escriba antes que el código: el RED obtenido corriendo el test contra el código viejo es un TDD menos estricto.
  - Incluir en la lista de tests inicial los casos de borde (directorio borrado, estado desconocido, archivos ignorados, rama en dos worktrees); en la story 3 aparecieron recién en los reviews y costaron dos rondas extra.
  - Tras cada review, mostrar el triage (corregir ahora o mandar a Ideas) y esperar la aprobación del usuario antes de delegar los fixes.
  - Los subagentes son una extensión de Claude Code: el skill debe seguir funcionando en Antigravity si la ignora (§4 del plan), por ejemplo haciendo el ciclo el propio agente.

### Revisión cruzada del plan

Un agente escribe el plan de un desarrollo y otro agente, de otro modelo, lo revisa antes de implementar: busca lo que el primero no vio y entrega correcciones con evidencia. Reemplaza a `th-evaluate` (abajo). Sería un paso de `th-dev-flow`, no un skill aparte; mientras tanto se usa a mano con el prompt base de abajo.

- **Evidencia:** en un ticket del trabajo, Opus escribió el plan con OpenSpec (proposal, specs, design y tasks) y agy (Gemini, high) lo revisó en una ronda de minutos. Dio 8 must-fix, 7 should-improve y 3 nits, y se aceptaron todos tras verificarlos en el código. Entre lo que el primer plan no vio: un separador de mensajes que también aparece dentro de los mensajes (el parser los partía mal), un fixture sin un campo que el diseño daba por seguro (el round-trip cambiaba los datos sin avisar) y un componente que ya existía. Ruido bajo, porque cada hallazgo traía una referencia comprobable.
- **Por qué funciona mejor que el trío:** el revisor critica un plan concreto y terminado, no una idea en el aire, y lo hace otro modelo, con otros puntos ciegos.
- **Lecciones de ese caso:** exigir evidencia por hallazgo (abarata verificar); que el planner marque como «decisión abierta» lo que decidió sin el usuario, para que el revisor lo cuestione; y una segunda pasada corta del revisor sobre las correcciones aplicadas.
- **Pruebas en la v0.3.3 (2026-12-22):** el mismo prompt y el mismo revisor (agy, Gemini 4 Hydrogen, high) sobre dos niveles de detalle. Los hallazgos los verificó el autor de cada texto (Opus), así que los conteos pueden estar sesgados.
  - Sobre el backlog (una línea por historia): 7 de 15 aceptados, 1 cambió una historia y 2 correcciones habrían introducido errores. No compensa a ese nivel.
  - Sobre la historia 2 ya detallada (criterios y plan corto): 10 de 13 aceptados, 8 de ellos nuevos, y 4 cambiaron un criterio o el plan. El más útil: una mutación manual cortada por tiempo podía anotarse como test fallido.
  - Sobre las historias 1, 3 y 4: 24 de 36 aceptados y 10 cambiaron un criterio o el plan, con unos 5 minutos de revisor y 2 o 3 de verificación por historia. En cada una encontró al menos un fallo que ni los tests ni la prueba manual previstos habrían mostrado (p. ej. tests en verde con un parche de pnpm viejo).
  - 6 correcciones propuestas en esas tres historias eran erróneas; una se aceptó y empeoró la historia. Verificar cada hallazgo, y también su corrección, tiene que ser un paso obligatorio del skill.
  - No sustituye al code review: en las historias 1 y 3, un `/code-review` posterior con un Opus nuevo encontró los problemas más graves (credenciales que llegaban al código del PR, resultados falsos al instalar con una mutación puesta).
  - Conclusión: sirve para encontrar huecos en una historia detallada antes de escribir código. Falta un control para saber si el mérito es de usar otro modelo o de una segunda lectura: el mismo prompt con un Opus nuevo sobre las mismas historias.
- **Mejoras al prompt por probar:** definir `must-fix` (el plan, tal como está escrito, incumple un criterio o da un resultado falso); no repetir una decisión abierta sin un dato nuevo; citar la función o el texto además de la línea, porque varias líneas citadas no correspondían; y seguir cada mensaje o código de salida del que dependan otras instrucciones.
- **Encaje con worktrees:** si la herramienta de specs guarda su directorio ignorado en el checkout principal, se enlaza con `link` en el `.conf` de `th-worktree` (y el aviso `is ignored only as a directory` indica añadirlo al exclude local).
- **Prompt base del revisor** (rellenar lo que va entre `<>`):
  ```
  Revisa este plan antes de que se implemente. Solo lectura: no modifiques
  el repo ni escribas en GitHub.

  Plan: <ruta del plan o de los specs>
  Repo: <ruta del worktree>
  Pedido original: <ticket, historia o criterios de aceptación>

  1. Premisa: ¿el problema existe como lo describe el pedido? Si se puede
     comprobar (reproducir, leer el código o la documentación), compruébalo.
     Si no se sostiene, dilo primero: el resto del plan depende de eso.
  2. Decisiones abiertas: lo que el plan decidió sin que lo pidiera el
     pedido. Cuestiónalas; no las aceptes en silencio.
  3. Entradas reales que el plan no cubre: formatos, datos de los fixtures,
     casos que la documentación de la herramienta admite y el plan no nombra.
  4. Lo que ya existe en el repo (componentes, helpers, patrones) y el plan
     vuelve a construir.
  5. Lo que sobra: pasos, opciones o tests que el pedido no necesita.
  6. Tests: escenarios que faltan, sobre todo los round-trip con datos reales.

  Cada hallazgo: clasificación (must-fix, should-improve o nit), evidencia
  (archivo:línea, un comando con su salida o una fuente) y la corrección
  propuesta en una o dos líneas. Máximo 15, ordenados por impacto. Si un
  punto no tiene evidencia, no lo incluyas. Si no hay nada real que decir
  en un apartado, dilo. Termina con: ¿se puede implementar el plan tal cual,
  con correcciones, o hay que replantearlo?
  ```
  Tras aplicar las correcciones, una segunda pasada corta: «Revisa solo el diff de las correcciones al plan: ¿resuelven los must-fix sin introducir nada nuevo?».

## Próximo paso y backlog (skill aparte, sin nombre)

Un skill separado de `th-dev-flow` que decide qué historia hacer; `th-dev-flow` la desarrolla. No entra en la v0.4.0.

- **Próximo paso:** leer el contexto del proyecto (plan en curso, ideas, PRs abiertos) y sugerir qué hacer ahora.
- **Backlog:** ayudar a dividir un feature nuevo en historias, como `backlog` de [hola-ai](https://github.com/nschurmann/hola-ai).

## Revisión de PR con subagentes (`th-pr-review-2`)

Prueba de concepto: un clon de `th-pr-review` que delega algunas partes en subagentes, para comparar las revisiones de los dos sobre los mismos PRs. Si no mejora los hallazgos, se descarta.

- **Agente principal:** prepara el PR, corre los tests, revisa el diff completo, decide los hallazgos, escribe el informe y pide todos los OK. También es el orquestador. La revisión del diff no se reparte: seguir un valor de origen a destino exige verlo todo junto.
- **Verificador** (la parte con más valor esperado): antes de `draft`, intenta refutar cada hallazgo y comprueba las citas de `report.md`. Solo lectura, sin ejecutar código del PR ni leer sus comentarios. Informa; el principal decide y edita, porque un revisor también propone correcciones erróneas (ver «Revisión cruzada del plan»).
- **Experto en documentación:** primero entrega las reglas y contratos que afectan a los archivos cambiados, con cita `archivo:línea`; después responde dudas. Solo con preguntas no basta: el principal no pregunta por una regla que no conoce. Usarlo a partir de un umbral de tokens (`th-ctx` ya los estima); por debajo, leer directamente.
- **Seguridad:** solo si el PR lo necesita, y lo decide el principal. El subagente investiga los formatos de entrada y propone las pruebas; se ejecutan tras el OK del usuario.
- **Publicar:** separado de la revisión y sin subagente; todo lo que necesita está en disco, así que puede ir en una sesión nueva. Sin cambios respecto a `comments.draft.md` y con el mismo head, publicar sin releer todo; con cambios, revisar solo esos. Mirar siempre si la cuenta ya tiene una review en ese commit.
- **Orden:** empezar por el verificador y publicar; el experto, al final, porque su beneficio es el menos claro.
- **Dónde vive el clon:** fuera del kit (p. ej. `~/.claude/skills/th-pr-review-2/`), solo con `SKILL.md` y `references/`, llamando a los scripts de `th-pr-review`. Dentro de `skills/`, `install.sh` lo instalaría y los dos `th-review` chocarían en `~/.local/bin`.
- **Cómo comparar:**
  - Clonar la versión que ya incluya la historia 5 de la v0.3.5, para que la única diferencia sean los subagentes.
  - Mismo PR, mismo head y mismo modelo, en sesiones nuevas y sin memorias del PR. Más de una corrida por skill, si se puede.
  - Los dos skills usan la misma carpeta `pr-reviews/pr-<n>/`: tras cada corrida, mover `report.md`, `comments.md` y `comments.draft.md` fuera de ella. No publicar hasta terminar todas: `start` abriría una re-revisión y la siguiente corrida vería los comentarios.
  - Evaluar a ciegas, con nombres neutros: hallazgos reales, falsos positivos, hallazgos perdidos, citas erróneas, tokens y tiempo.
- **Por comprobar:** si Antigravity permite seguir preguntando a un subagente ya lanzado. Sin subagentes, el agente principal hace él mismo cada parte.

## `th-evaluate` (descartado)

Idea original: tres agentes con roles distintos (defensor, atacante, indeciso) analizan una idea, un ticket o una decisión antes de implementarla, y el agente principal sintetiza un plan. Era la candidata a la v0.4. Se descartó tras probarlo en 4 casos con resultado conocido (2026-12-21), comparado a ciegas por un juez de otra sesión. En las historias 2 y 6 de la v0.3.2 se compararon un solo agente, un trío solo Claude y un trío con agy de atacante; en dos decisiones ya tomadas (versión tras la 0.3.1 y `th-integration-context`), un solo agente sin roles, un trío encadenado y un trío en paralelo con agy.

- **Sin ganador consistente:** el agente solo ganó dos casos (en la historia 2, con diferencia grande: fue el único que exigía verificar la premisa antes de escribir código) y el trío en paralelo con agy otros dos, por poco. El trío solo Claude y el encadenado no ganaron ninguno.
- **Costo:** los tríos tardaron de 2 a 4 veces más (10–14 min frente a 3–8).
- **Fallos comunes a todas las variantes:** ninguna vio las URLs de remote helper de la historia 6, ninguna trajo la investigación externa que pesó en las decisiones, y ninguna llegó a sacar `th-integration-context` de la hoja de ruta.
- **Conclusión:** el valor está en el prompt (pedir que se cuestione la premisa) y en el contexto, no en repartir roles. La parte que sí aporta, que otro modelo critique, pasa a la revisión cruzada del plan (arriba).

## Instalación, CI y releases

- `install.sh`: soportar más agentes: Pi y GitHub Copilot (hoy solo `claude` y `agy`).
- `install.sh --link-here` desde un worktree: detectarlo (`git rev-parse --git-dir` distinto de `--git-common-dir`) y salir con `4`; hoy solo lo advierte el README.
- `install.sh`: un symlink válido a un archivo regular en `~/.local/share/th-worktools` sale como «broken symlink» (`[ -L ] && [ ! -d ]`); reservar ese mensaje para `[ -L ] && [ ! -e ]`.
- `resolve` (`lib.sh` de la raíz): con un symlink que apunta a una entrada directa de `/` (p. ej. `-> /opt`), `${p%/*}` queda vacío y `cd -P ""` se queda en `$PWD`; el aviso «points outside the kit» muestra una ruta falsa. Usar `cd -P "${d:-/}"`.
- Un instalador que descargue el proyecto y copie solo lo necesario, en vez de enlazar un clon (hoy `install.sh --link-here` deja el kit atado al clon).
- `install.sh`: ofrecer instalar codegraph si no está instalado, con un flag explícito (p. ej. `--with-codegraph`), sin prompts y sin volverlo obligatorio: el kit sigue funcionando sin él.
- Versionar cada skill por separado con release-please: un paquete por skill en `release-please-config.json` (tag `<skill>-vX.Y.Z` y changelog propio) y `exclude-paths` en el paquete raíz. Mientras `install.sh` instale el kit completo, esa versión solo informa.
- Lint de skills más estricto: comprobar `description` y `disable-model-invocation` en los skills con efectos secundarios.
- Test de `list --remote` con el fetch fallando: fuerza el fallo con un archivo `.lock`, que solo bloquea con el backend de refs `files`. Cuando `reftable` sea el predeterminado de git, condicionarlo con `git rev-parse --show-ref-format` o buscar otra forma de hacer fallar el fetch.

## Transversal

- Reducir los textos redundantes de los `SKILL.md`: quitar repeticiones y mover a `references/` lo que solo hace falta en algunos casos, con la condición exacta de lectura en el `SKILL.md`. Queda `th-worktree`: 3.508 palabras, 3.136 en una sola lista de «Reglas» que se carga entera aunque se use un único subcomando; candidato a una referencia por subcomando (`close`, `list`, `pr`…). `th-repo-context` (456 palabras) no lo necesita.
- Unificar la configuración de los skills: hoy `th-worktree` lee `repos/<owner>[/<repo>].conf`, `th-ctx` su propio `ctx.conf` global (solo `exclude` y `docs`) y `th-review` su propio `review.conf` global (`deps-prefix <owner> <comando>`, duplicado del `.conf` de `th-worktree`), porque los skills no comparten archivos. Un formato común permitiría exclusiones o prefijos por repo u organización en un solo lugar, y que `th-ctx index` leyera el `.conf` de `th-worktree` (también el de la organización) para indexar sus enlaces aunque estén fuera de las rutas habituales. Hay que decidir quién define y valida el formato: hoy `th-wt` rechaza con `4` toda acción que no conoce.
- Varias cuentas o hosts de GitHub: hoy `list --remote` consulta `gh` con `owner/repo` (github.com, o `GH_HOST` para Enterprise) y no entiende alias SSH. Idea: un configurador propio de multicuentas (una o varias keys por cuenta) en el directorio de configuración, que resuelva cuenta y host por repo. Además, `th-review` (`resolve_pr_worktree`) descarta el host de `origin` y llama a `gh ... --repo owner/repo`, así que en GitHub Enterprise Server (host propio) `test` y `publish` consultarían `github.com` (Enterprise Cloud en `github.com` no está afectado); arreglo: pasar `HOST/OWNER/REPO` o `GH_HOST`.
- `awk -v` interpreta las `\` de las rutas (`validate_diff_lines` en `th-review`, la raíz en `th-wt link`): un comentario en `src/a\b.ts` sale como fuera del diff y un `TH_WORKTREES_ROOT` con `\` no encuentra el worktree. Pasarlas por `ENVIRON`, como `bad_usage`.
- `th-integration-context` (antes en la hoja de ruta como v0.4): contexto entre repos, fuera de los repos. Caso real (análisis de 2026-12-16): un repo publica SDKs y APIs que consumen ~10 repos clonados; la documentación de integración (~30 de las ~100 páginas) vive en la wiki de ese repo, y no hay contratos versionados (OpenAPI solo en tiempo de ejecución, sin AsyncAPI). Lo que falta, como extensión de `th-ctx` y no como skill nuevo:
  - Declarar una documentación para toda una organización (`docs <owner> <dir>`), en vez de una línea `docs <owner>/<repo>` por repo consumidor.
  - Agrupar wikis planas de más de 100 páginas (ver la idea de `th-repo-context`).
  - `--changed` por dependencia: si la rama toca un `package.json` o importa un SDK, mostrar las páginas que lo mencionan; incluir el README del paquete en `node_modules` (hoy el agente lo lee a mano).
- MCP de documentación: un servidor MCP al que se le enlaza la documentación local (p. ej. `.wiki`) y que responde preguntas sobre ella con otro modelo o agente, para ahorrar tokens del modelo principal. Podría reemplazar o complementar `th-repo-context`.
