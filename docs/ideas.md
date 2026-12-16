# Ideas

Ideas que quedan fuera de la versión en curso, agrupadas por skill.

## `th-worktree`

### Subcomandos

- `th-wt link <ruta>`: re-aplicar el `.conf` por ruta, también a un worktree con `HEAD` desacoplado (rebase o bisect a medias); hoy `link` solo acepta una rama y ese worktree sale con `no worktree for branch`.
- `th-wt link`: reusar `apply_repo_conf` de `lib.sh` (saltando los enlaces que ya están y sin deshacer el worktree) en vez del bucle propio de `link.sh`, y que `read_repo_conf` guarde la ruta del `.conf` para el aviso «no repo config».
- Que `--base` acepte tags y SHAs (hoy es siempre `origin/<rama>`).
- `th-wt new`/`checkout`: ramas distintas con el mismo nombre normalizado (`feature/a-b` y `feature-a/b` → `feature-a-b`) chocan; la segunda sale con «destination already exists» sin decir qué rama ocupa la ruta.
- `th-wt checkout` de una rama abierta en un worktree «prunable» (directorio borrado a mano): sale con 4 y da una ruta que ya no existe; sugerir `git worktree prune`.
- Registro de la base de cada worktree (en `~/.worktrees/<owner>/<repo>/`) para soportar ramas apiladas sin PR y mostrar el árbol del stack en `list`.
- `th-wt list`: con `$HOME` como repo de dotfiles, un worktree sin `.git` informa el estado de ese repo (`git status` sube por los directorios padre) en lugar de `dirty: null`.
- `th-wt list`: un proceso `jq` por worktree; unirlos en una sola llamada si hay decenas de worktrees. Con `--remote` suma otros dos por rama no contenida y el aviso del límite relee todas las filas: armar un mapa rama → PR más reciente con una sola llamada a `jq` antes del bucle.
- `th-wt list` y mayúsculas: el prefijo de la raíz distingue mayúsculas, pero APFS no; un cambio de capitalización en la URL de `origin` oculta worktrees existentes. Resolverlo canonicalizando la capitalización de la raíz y de la URL.
- `th-wt list`/`close`: `default` es el nombre corto `origin/<rama>` (ambiguo si existe una rama o tag local con ese nombre); usar `refs/remotes/origin/<rama>` como ya hacen `new` y `checkout`.
- `th-wt close`: si la rama recibe un commit entre la lectura del `oid` y `list_rows`, el plan puede describir `merged` del commit nuevo y `unpushed` del anterior (el borrado sigue protegido por `update-ref`). Calcular `merged` sobre el `oid`.
- `th-wt close`: el plan no ve worktrees bloqueados (`git worktree lock`) ni con submódulos; promete borrar y `--yes` sale con 4 (con lock, `--force` tampoco basta: git pide `-f -f`). Leer `locked` del porcelain en `list_rows` y mostrarlo en el plan.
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
- `.conf`: `keep refs/heads/<rama>` u `keep origin/<rama>` pasan la validación (son nombres de rama válidos) pero nunca coinciden con la rama que se cierra, que se borra si está contenida. Rechazar o avisar de esos prefijos.
- `.conf`: un origen de `link` dentro del checkout principal se acepta siempre, también el directorio git compartido (p. ej. `<checkout principal>/.wiki -> .git`): el worktree recibiría `.git/hooks` y `.git/config` del repo, y editarlos desde allí cambia los de todos los worktrees. Rechazar un origen que sea la ruta canónica de `git rev-parse --git-common-dir` o esté debajo; cubre también un git dir separado (`git init --separate-git-dir ~/gitdirs/demo.git`), que hoy pasa por estar dentro de `$HOME` y fuera del repo. Una `.wiki` que es un clon con su propio `.git` no está afectada.
- `.conf`: si el checkout principal contiene la raíz de worktrees (un repo en `~`, como unos dotfiles, o `TH_WORKTREES_ROOT` dentro del repo), un `link` a esa raíz o a un worktree hermano se acepta, porque «dentro del checkout principal» se acepta antes de mirar la raíz de worktrees; el worktree recibiría un enlace a la carpeta que lo contiene. Comprobar el solapamiento con la raíz de worktrees antes de esa aceptación.

### Secretos

- Secretos en los worktrees: el `.conf` solo enlaza (también `.env`) y `pr` no lo aplica, así que un worktree no puede tener valores propios (otro puerto, otra base de datos). Buscar una forma segura de gestionarlos y compartirlos entre worktrees (p. ej. un gestor de secretos que inyecte las variables al ejecutar), sin multiplicar copias en disco ni exponerlas al agente.
- `copy` en el `.conf` del repo (hoy solo hay `link`), para archivos que necesitan valores propios por worktree, prohibiendo `.env*` y una lista de nombres de secretos (`*.pem`, `*.key`, `id_rsa*`, `*.p12`, `.netrc`, `.npmrc`, `credentials*`…). Solo si aparece un caso de uso que no sea un secreto; la lista nunca está completa.

## `th-repo-context`

- `th-ctx index`: respetar el `.gitignore` del repo para descartar carpetas generadas. Choca con la `.wiki` del checkout principal, que es un clon ignorado, y con los enlaces de `th-worktree`, que el `.conf` exige ignorados; haría falta una excepción para ellos.
- `th-ctx index`: usar el `description:` del front matter como resumen cuando existe, antes que el primer párrafo.
- `th-ctx index --query <términos>`: ordenar el índice por relevancia (p. ej. `grep -c` por término) en vez de dejar toda la selección al agente.
- `th-ctx index`: una wiki plana (como las de GitHub, con todas las páginas en la raíz) de más de 100 páginas no cabe ni agrupada, porque no tiene subdirectorios (§6, caso 5 de `plan-v0.2.md`); en la prueba manual de la v0.3 (historia 4), una wiki de ~100 páginas declarada con `docs` superó el presupuesto. Opciones: agrupar por prefijo del nombre (`ADR-`, `Guia-`…), o mostrar solo título y tokens de los documentos de ese directorio cuando no cabe.
- `th-ctx index`: añadir a la lista fija otras carpetas de configuración de agentes que repiten skills y no son documentación del repo, como `.agent`, `.claude` y `.gemini` (hoy solo `.agents`, `.cursor` y `.opencode`; mientras tanto, `exclude` en `ctx.conf`).
- `th-ctx index`: casos de markdown fuera de lo que cubre el plan §5: un BOM UTF-8 al inicio del archivo (rompe el título y, antes de `---`, el front matter); el código con sangría de 4 espacios (hoy se trata como markdown y su `# …` puede salir como título); los encabezados setext (`===` / `---`); y, en el front matter, comentarios YAML (`title: Foo # c`) y bloques escalares (`title: >`). Y: cualquier fallo de `git rev-parse` se informa como «not a git repository» y se oculta el stderr de git (p. ej. `safe.directory`); y, sin verificar, un `awk` que cuente caracteres UTF-8 bajo `LC_ALL=C` (el onetrue-awk de segunda edición de Homebrew) subestimaría `tokens`.
- `th-ctx index --changed`: si un archivo de la raíz se mueve a un subdirectorio con el mismo nombre (p. ej. `package.json` → `app/package.json`), su nombre viejo deja de ser único y ya no se busca (regla de archivos de la raíz, §7.2 de `plan-v0.2.md`), así que los documentos que citaban el archivo movido no salen.
- `th-ctx index --changed`: ordenar al final los documentos que solo entran por enlazar a otro documento que la rama modificó (el enlace dice poco del impacto), sin quitarlos: si la rama borra o renombra ese documento, el enlace queda roto.
- `th-ctx index --changed --ticket`: buscar la clave también en el historial del repo, limitado a los documentos indexados. En la prueba del trabajo (historia 5 de la v0.3), commits con la clave tocaban un `AGENTS.md` y un `README.md` del repo que salieron con `ticket: false`, porque hoy solo se busca en el historial de los symlinks seguidos y de los directorios `docs` declarados (§8.2 de `plan-v0.3.md`).

## `th-pr-review`

- `th-pr-review`: sincronizar el worktree del PR con `origin/<base>` (`git merge`) antes de `test`, para corroborar que el PR se integra bien con la base actual (conflictos como hallazgo, tests sobre el estado resultante), como hacía `pr-review`. Por analizar: el commit de merge cuenta como `after_pr` y `th-wt close` no cerraría sin `--force`; alternativas: probar en un worktree temporal o deshacer el merge al terminar.
- `th-review` (`review.conf`): soportar `deps-prefix` por repo (`<owner>/<repo>`), además de por organización (`<owner>`).
- `th-review test`: sin límite de tiempo en `<pm> test`; un agente corta el comando hacia los 10 min (Claude Code a los 600000 ms), así que una suite larga o colgada (handle abierto, modo watch) no devuelve JSON y deja un `tests.log` a medias. Opciones: lanzarlo en segundo plano desde el `SKILL.md`, o un timeout configurable en el script.
- `th-review test`: incluir otros objetivos Nx como `typecheck` y `lint` (`-t typecheck,lint,test`).
- `th-review test`: ejecutar varios scripts en una sola corrida o guardar un log por script (hoy cada ejecución reinstala y sobrescribe `tests.log`).
- `th-review mutate`: soportar `@stryker-mutator/core` en el `package.json` propio de un paquete (p. ej. paquetes publicables con `package.json` propio), no solo en el `package.json` de la raíz.
- `th-review mutate`: detectar configuraciones secundarias con otro nombre (p. ej. `stryker.<variante>.config.mjs`), que hoy no se buscan.
- `th-review restore --json` sin `--yes` devuelve `{restored: [...]}` con los archivos que restauraría, y parece que ya los restauró (visto en la prueba del trabajo, historia 5 de la v0.3). Usar otra clave en el dry-run (p. ej. `to_restore`) o añadir `dry_run: true`; cambia lo decidido en §7.4 de `plan-v0.3.md`.

## Instalación, CI y releases

- `install.sh`: soportar más agentes: Pi y GitHub Copilot (hoy solo `claude` y `agy`).
- `install.sh --link-here` desde un worktree: detectarlo (`git rev-parse --git-dir` distinto de `--git-common-dir`) y salir con `4`; hoy solo lo advierte el README.
- Un instalador que descargue el proyecto y copie solo lo necesario, en vez de enlazar un clon (hoy `install.sh --link-here` deja el kit atado al clon).
- `install.sh`: ofrecer instalar codegraph si no está instalado, con un flag explícito (p. ej. `--with-codegraph`), sin prompts y sin volverlo obligatorio: el kit sigue funcionando sin él.
- Versionar cada skill por separado con release-please: un paquete por skill en `release-please-config.json` (tag `<skill>-vX.Y.Z` y changelog propio) y `exclude-paths` en el paquete raíz. Mientras `install.sh` instale el kit completo, esa versión solo informa.
- Lint de skills más estricto: comprobar `description` y `disable-model-invocation` en los skills con efectos secundarios.
- CI: shellcheck usa la versión que trae `ubuntu-latest` (0.9) y en local la 0.11; fijar la versión (binario descargado con checksum) si un aviso nuevo hace diferir ambos.
- Test de `list --remote` con el fetch fallando: fuerza el fallo con un archivo `.lock`, que solo bloquea con el backend de refs `files`. Cuando `reftable` sea el predeterminado de git, condicionarlo con `git rev-parse --show-ref-format` o buscar otra forma de hacer fallar el fetch.

## Transversal

- Unificar la configuración de los skills: hoy `th-worktree` lee `repos/<owner>[/<repo>].conf`, `th-ctx` su propio `ctx.conf` global (solo `exclude` y `docs`) y `th-review` su propio `review.conf` global (`deps-prefix <owner> <comando>`, duplicado del `.conf` de `th-worktree`), porque los skills no comparten archivos. Un formato común permitiría exclusiones o prefijos por repo u organización en un solo lugar, y que `th-ctx index` leyera el `.conf` de `th-worktree` (también el de la organización) para indexar sus enlaces aunque estén fuera de las rutas habituales. Hay que decidir quién define y valida el formato: hoy `th-wt` rechaza con `4` toda acción que no conoce.
- Varias cuentas o hosts de GitHub: hoy `list --remote` consulta `gh` con `owner/repo` (github.com, o `GH_HOST` para Enterprise) y no entiende alias SSH. Idea: un configurador propio de multicuentas (una o varias keys por cuenta) en el directorio de configuración, que resuelva cuenta y host por repo. Además, `th-review` (`resolve_pr_worktree`) descarta el host de `origin` y llama a `gh ... --repo owner/repo`, así que en GitHub Enterprise Server (host propio) `test` y `publish` consultarían `github.com` (Enterprise Cloud en `github.com` no está afectado); arreglo: pasar `HOST/OWNER/REPO` o `GH_HOST`.
- Errores de uso (`bad_usage` de `th-wt`, `th-ctx` y `th-review`): tras el mensaje imprimen la ayuda completa (~25 líneas). Mostrar solo el mensaje y la línea `Usage:`, o «see --help».
- MCP de documentación: un servidor MCP al que se le enlaza la documentación local (p. ej. `.wiki`) y que responde preguntas sobre ella con otro modelo o agente, para ahorrar tokens del modelo principal. Podría reemplazar o complementar `th-repo-context`.
- Skill `th-pair-lead` (nombre tentativo): el agente principal hace de TL y delega cada ciclo TDD a un subagente «driver» (definido en `.claude/agents/`, con modelo y esfuerzo propios). Objetivo a futuro: un flujo autónomo de agentes que desarrolle un feature completo, del plan a la revisión. Aprendizajes de la story 3, donde se probó a mano:
  - Haiku sirve para refactors mecánicos con la spec cerrada; Sonnet, para TDD con casos de borde y criterio propio.
  - Un commit por paso, nunca pedir varios pasos en tanda: si no, el refactor se mezcla con el fix y no se puede separar.
  - Exigir que el test se escriba antes que el código: el RED obtenido corriendo el test contra el código viejo es un TDD menos estricto.
  - Incluir en la lista de tests inicial los casos de borde (directorio borrado, estado desconocido, archivos ignorados, rama en dos worktrees); en la story 3 aparecieron recién en los reviews y costaron dos rondas extra.
  - Tras cada review, mostrar el triage (corregir ahora o mandar a Ideas) y esperar la aprobación del usuario antes de delegar los fixes.
  - Los subagentes son una extensión de Claude Code: el skill debe seguir funcionando en Antigravity si la ignora (§4 del plan), por ejemplo haciendo el ciclo el propio agente.
