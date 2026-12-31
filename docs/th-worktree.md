# Referencia de `th-wt` (`th-worktree`)

`th-wt` (`skills/th-worktree/scripts/th-wt`) es el script del skill `th-worktree`. Crea, abre (también un PR de GitHub), lista y cierra git worktrees del repositorio actual sin modificar el checkout principal.

Se invoca como `th-wt <subcomando>` (con el enlace que crea `install.sh` en `~/.local/bin`) o con la ruta completa `"$HOME/.local/share/th-worktools/skills/th-worktree/scripts/th-wt"`. La instalación, los requisitos y los permisos sugeridos están en el README.

---

## 1. Qué es y dónde vive cada cosa

### Layout en disco

Todos los worktrees se crean bajo la raíz de worktrees (`~/.worktrees` por defecto; ver «Configuración»):

```text
~/.worktrees/<owner>/<repo>/<rama-normalizada>
```

- **`<rama-normalizada>`:** cada `/` del nombre de la rama se reemplaza por `-` en el nombre del directorio (`feature/login` → `feature-login`). La rama de git conserva su nombre original (`feature/login`).
- **PRs (`pr`):** `~/.worktrees/<owner>/<repo>/pr-reviews/pr-<n>/code`, en la rama local `review/pr-<n>`. Los demás archivos de `pr-reviews/pr-<n>/` (por ejemplo `report.md`) son tuyos: `pr` y `close` no los tocan. `pr-reviews` es un nombre reservado: `new` y `checkout` rechazan con código `2` una rama cuyo nombre normalizado sea `pr-reviews` (`pr-reviews`, `pr/reviews`).
- **Checkout principal intacto:** `th-wt` no cambia la rama activa, el índice ni los archivos versionados del checkout principal. Dentro de `.git` solo modifica los metadatos propios de git: el registro de worktrees, las ramas locales (`refs/heads/<rama>`), la sección `branch.<rama>` en `.git/config` y las refs remotas `refs/remotes/origin/<rama>` al hacer fetch.

### Cómo se deriva `<owner>/<repo>` de `origin`

`th-wt` lee `remote.origin.url` con `git config --get remote.origin.url`. Solo acepta los formatos `git@<host>:<ruta>` y `https://<host>/<ruta>` (o `http://`), y extrae `<owner>/<repo>` quitando el prefijo del host y el sufijo opcional `.git`:

| Formato de `remote.origin.url` | `<owner>/<repo>` resultante |
|---|---|
| `git@github.com:acme/demo.git` | `acme/demo` |
| `git@github-work:acme/demo` (alias SSH) | `acme/demo` |
| `https://github.com/acme/demo.git` | `acme/demo` |
| `https://github.com/acme/demo` | `acme/demo` |
| `git@gitlab.com:group/sub/repo.git` (subgrupos) | `group/sub/repo` |

Si no se está en un repositorio git, si no existe el remote `origin` o si la URL tiene cualquier otro formato (`ssh://...`, puerto explícito, barra final `https://host/acme/demo/`, rutas locales, segmentos `.` o `..`, o menos de dos segmentos), el comando aborta con código `4`. En el mensaje `unsupported origin URL: <url>`, la userinfo de las URLs con esquema se muestra enmascarada como `***@` (p. ej. `https://***@host/acme/demo/`) para no imprimir tokens; la forma `git@host:ruta` se muestra tal cual.

### Ejecución desde el checkout principal o desde un worktree

`th-wt` se puede ejecutar indistintamente desde el checkout principal o desde dentro de cualquier worktree existente del repositorio: `remote.origin.url` y el registro de worktrees son compartidos por git. La única excepción es `close --yes`, que rechaza cerrar el worktree desde el que se está ejecutando (código `4`).

### Límites conocidos

Los siguientes casos están documentados en [`ideas.md`](ideas.md) y aún no se tratan en el código:

- **Colisión de nombres normalizados:** dos ramas distintas con el mismo nombre al reemplazar `/` por `-` (por ejemplo, `feature/a-b` y `feature-a/b` → `feature-a-b`) apuntan al mismo directorio. La segunda falla con código `4` (`destination already exists`) sin indicar qué rama ocupa esa ruta.
- **Rama local `review`:** una rama llamada `review` impide crear `review/pr-<n>` (git no admite las dos); `pr` sale con `1` y el error de git.
- **Cambio de raíz:** al cambiar `TH_WORKTREES_ROOT`, `list` y `close` solo ven los worktrees de la raíz nueva; los creados bajo la anterior no se mueven ni se encuentran.
- **Capitalización en la raíz:** `list` y `close` comparan el prefijo de la raíz literalmente con las rutas de `git worktree list --porcelain`. Si cambia la capitalización de la URL de `origin` en un sistema de archivos insensible a mayúsculas (como APFS), `list` devuelve la lista vacía y `close` sale con `4` (`no worktree for branch`). Los symlinks en la raíz o en `$HOME` sí se resuelven.

---

### Configuración

`th-wt` lee `${XDG_CONFIG_HOME:-$HOME/.config}/th-worktools/config` (ejemplo en [`examples/config/config`](../examples/config/config)): una línea `CLAVE=valor`, sin `source`; `#` y las líneas vacías se ignoran, se tolera CRLF y, si una clave se repite, gana la última. **Precedencia:** variable de entorno no vacía > archivo > valor por defecto (una variable vacía cuenta como no definida).

| Clave | Por defecto | Efecto |
|---|---|---|
| `TH_WORKTREES_ROOT` | `~/.worktrees` | Raíz de los worktrees. Ruta absoluta o con `~/` al inicio (se expande a `$HOME`); sin segmentos `.`, `..` ni vacíos; una barra final se ignora; no se expanden `$VAR`. Se resuelven los symlinks de la parte que existe |
| `TH_INSTALL_DEPS` | `1` | `0` o `1`. Con `0`, `new` y `checkout` no instalan dependencias (`deps: "skipped"`); `pr` no cambia: nunca instala |
| `TH_CODEGRAPH` | `auto` | `auto` (indexar con `codegraph` si está instalado) u `off`. Afecta a la creación (`new`, `checkout` y `pr`) y a la actualización (`pr --yes`), no a `close` |
| `TH_PR_LIMIT` | `500` | Límite de PRs consultados en `list --remote` (mínimo `100`) |

La configuración se carga al empezar cualquier subcomando, después de parsear sus argumentos (`--help` y los errores de uso, código `2`, no dependen de ella). Si el archivo o el entorno son inválidos, no se crea ni se borra nada y sale con código `4`:

```text
th-wt: <ruta del config>:<línea>: <motivo>
th-wt: <VAR> (environment): <motivo>
```

Motivos: `unknown key: <CLAVE>` (una clave que no está en mayúsculas sale como `invalid key (not shown)`), `expected KEY=value`, `TH_WORKTREES_ROOT must be an absolute path or start with ~/, without '.', '..' or empty segments: <valor>` `TH_INSTALL_DEPS must be 0 or 1: <valor>`, `TH_CODEGRAPH must be auto or off: <valor>`, `TH_PR_LIMIT must be an integer >= 100: <valor>`, `TH_WORKTREES_ROOT must not contain control characters`, `cannot resolve the worktrees root: <ruta>` (p. ej. un symlink roto o un ancestro sin permiso) y `worktrees root <raíz>/<owner>/<repo> overlaps the main checkout <ruta>` (la raíz del repo y el checkout principal no pueden contenerse uno a otro). Todos salen con `4` sin crear ni borrar nada. No hay subcomando para ver la configuración efectiva.

---

## 2. Subcomandos disponibles

Sintaxis exacta según `th-wt --help`:

```text
Usage: th-wt new <branch> [--base <branch>] [--json]
       th-wt checkout <branch> [--remote] [--json]
       th-wt list [--remote] [--json]
       th-wt pr <n> [--yes] [--json]
       th-wt close <branch|path> [--remote] [--yes] [--force] [--json]
       th-wt link <branch> [--json]
       th-wt [new|checkout|list|pr|close|link] -h | --help
```

- `-h` y `--help` (en `th-wt` o en cualquier subcomando) imprimen la ayuda en stdout y salen con `0`.

### `new`

```text
th-wt new <branch> [--base <branch>] [--json]
```

Crea un worktree en `~/.worktrees/<owner>/<repo>/<rama-normalizada>` con una rama nueva `<branch>` creada a partir de `origin/<base>` (por defecto, la rama por defecto de `origin`). `<branch>` debe ir como primer argumento, antes de las opciones.

La rama nueva se crea con `--no-track` para que no siga a `origin/<base>` como upstream.

**Progreso:** siempre (con o sin `--json`), `new` escribe en stderr una línea justo antes de cada fase, para que se vea qué está haciendo mientras tarda:

| Línea | Cuándo sale |
|---|---|
| `th-wt: fetching origin/<rama>` | antes del fetch de la base (en `checkout`, solo con `--remote`; en `pr`, el de la base) |
| `th-wt: creating worktree <ruta> (branch <rama>)` | antes de `git worktree add` |
| `th-wt: applying repo config <ruta del .conf>` | una vez por cada `.conf` que exista, primero el de la organización y luego el del repo; le siguen las líneas `th-wt: linked <ruta>` |
| `th-wt: installing dependencies (<comando>)` | solo si de verdad se ejecuta el gestor (hay lockfile soportado, `TH_INSTALL_DEPS` no es `0` y el gestor está en `PATH`); `<comando>` es el comando completo y, con `deps-prefix`, lleva el prefijo (`with-token pnpm install --frozen-lockfile`) |
| `th-wt: indexing with codegraph (may take a few minutes)` | solo si de verdad se ejecuta `codegraph init` |

Ninguna línea imprime el contenido del `.conf` ni de los `.env*`. `list --remote` y `close --remote` no escriben líneas de progreso.

**Resumen:** sin `--json`, al terminar bien `new` escribe en stderr un resumen con las etiquetas alineadas, y stdout queda vacío. `linked` lista las rutas enlazadas separadas por `, ` (o `none`), `deps` es el valor de `deps` del JSON y `codegraph` es `indexed` o `not indexed`. El gestor de paquetes y `codegraph` también escriben en stderr (ver «Instalación de dependencias» e «Integración con codegraph»). Con `--json` no hay resumen: el objeto va a stdout y las líneas de progreso siguen en stderr.

```text
$ th-wt new feature/login
th-wt: fetching origin/main
th-wt: creating worktree ~/.worktrees/acme/demo/feature-login (branch feature/login)
th-wt: applying repo config ~/.config/th-worktools/repos/acme/demo.conf
th-wt: linked .wiki
th-wt: linked docs/local
th-wt: installing dependencies (pnpm install --frozen-lockfile)
…salida de pnpm…
th-wt: indexing with codegraph (may take a few minutes)
…salida de codegraph…
  path:      ~/.worktrees/acme/demo/feature-login
  branch:    feature/login
  linked:    .wiki, docs/local
  deps:      pnpm
  codegraph: indexed
```

(En la salida real las rutas van completas, sin `~`.)

**Flags:**

| Flag | Efecto |
|---|---|
| `--base <branch>` | Crea la rama desde `origin/<branch>` en lugar de la rama por defecto de `origin`. Debe ser un nombre de rama válido en `origin` (sin el prefijo `origin/`, tags, SHAs ni expresiones como `main~1`). |
| `--json` | Escribe en stdout un objeto JSON con `path`, `branch`, `repo`, `linked`, `deps` y `codegraph`. |

**Ejemplos:**

```bash
# Crear feature/login desde la rama por defecto de origin
th-wt new feature/login

# Crear fix/token desde origin/release/1.2 con salida JSON
th-wt new fix/token --base release/1.2 --json
```

**Errores relevantes:**

- Falta `<branch>`, una opción aparece antes de `<branch>`, `--base` no recibe valor, hay opciones o argumentos desconocidos, `<branch>` es `HEAD`, o `<branch>` / `--base` no son nombres de rama válidos (`git check-ref-format`) → código `2` (sin tocar la red).
- La ruta destino ya existe en disco, aunque sea un symlink roto → código `4` (`destination already exists: <ruta>`, se comprueba antes de usar la red).
- La rama ya existe en local (se comprueba antes de usar la red) o en `origin` → código `4` (`branch already exists: <branch>`).
- `origin` es inaccesible → código `4` (`cannot read origin (unreachable or no access)`).
- `origin` no tiene `HEAD` simbólico y no se indicó `--base` → código `4` (`cannot determine origin's default branch (pass --base)`).
- La rama `--base` no existe en `origin` o falla el `git fetch` → código `4` (`base branch not found on origin (or fetch failed): <base>`).
- Falla `git worktree add` (por ejemplo, conflicto de jerarquía de refs como crear `conf` cuando ya existe `conf/x`, o falta de permisos en disco) → código `1` (`git worktree add failed`).

---

### `checkout`

```text
th-wt checkout <branch> [--remote] [--json]
```

Crea un worktree en `~/.worktrees/<owner>/<repo>/<rama-normalizada>` para una rama existente. `<branch>` debe ir como primer argumento.

- **Si `<branch>` ya existe como rama local (`refs/heads/<branch>`):** abre el worktree directamente en ese commit local, sin consultar `origin` y sin mover la rama (aunque se pase `--remote` y `origin/<branch>` haya avanzado).
- **Si `<branch>` no existe en local:** busca `refs/remotes/origin/<branch>` (con `--remote`, antes hace fetch de esa rama; si el fetch falla, consulta `origin` para decir si la rama no existe o si `origin` es inaccesible). Crea la rama local en ese commit y configura su upstream a `origin/<branch>` (`branch.<branch>.remote = origin` y `branch.<branch>.merge = refs/heads/<branch>`).

Después aplica los `.conf` de la organización y del repo (ver «Enlaces por repo») e instala las dependencias si hay lockfile (ver «Instalación de dependencias»), salvo en una rama `review/pr-*` (copia local de un PR, p. ej. conservada por `close review/pr-<n> --force`): se trata como `pr` y no enlaza ni instala (`linked: []`, `deps: "skipped"`, con el aviso del comando a mano); sí indexa con `codegraph`. `checkout` escribe en stderr las mismas líneas de progreso que `new` (`fetching origin/<rama>` solo con `--remote` y una rama que no es local; `applying repo config` e `installing dependencies` nunca en `review/pr-*`), lo que escriban el gestor de paquetes y `codegraph` y los avisos. Sin `--json`, al terminar bien escribe en stderr el mismo resumen de cinco líneas que `new` (`path`, `branch`, `linked`, `deps`, `codegraph`); en stdout no imprime nada.

**Flags:**

| Flag | Efecto |
|---|---|
| `--remote` | Si la rama no existe en local, la consulta y descarga de `origin` antes de crear el worktree. Si la rama ya existe en local, no tiene efecto. |
| `--json` | Escribe en stdout un objeto JSON con `path`, `branch`, `repo`, `linked`, `deps` y `codegraph`. |

**Ejemplos:**

```bash
# Abrir una rama que ya existe en local (o cuya ref origin/<rama> ya fue traída)
th-wt checkout feature/login

# Traer de origin una rama remota que aún no existe en local
th-wt checkout feature/remote-work --remote --json
```

**Errores relevantes:**

- Falta `<branch>`, una opción va antes de `<branch>`, hay opciones o argumentos desconocidos, o `<branch>` es `HEAD` / inválido → código `2`.
- La ruta destino ya existe, aunque sea un symlink roto → código `4` (`destination already exists: <ruta>`, se comprueba antes de usar la red).
- La rama ya está abierta en el checkout principal o en otro worktree → código `4` (`branch <branch> is already checked out in <ruta>`).
- No se encuentra el directorio del worktree de la rama (borrado a mano, movido o en un disco sin montar) → código `4` (`worktree directory of <rama> not found: <ruta> (it may have been moved or be on a drive that is not mounted; if it is really gone: git worktree remove <ruta>)`). Si está bloqueado con `git worktree lock`, el comando sugerido es `git worktree unlock <ruta> && git worktree remove <ruta>`. Si el worktree solo se movió, `git worktree repair <ruta nueva>` lo recupera; tras `remove` ya no se puede. Si la rama también está abierta en un worktree que existe, da esa ruta (`branch <rama> is already checked out in <ruta>`).
- La rama está en rebase o en bisect en el checkout principal o en otro worktree (git lo lista con `HEAD` desacoplado) → código `4` (`branch <branch> is being rebased in <ruta>` / `is being bisected in <ruta>`).
- Sin `--remote`, la rama no existe ni en `refs/heads/<branch>` ni en `refs/remotes/origin/<branch>` → código `4` (`branch not found: <branch> (try --remote)`).
- Con `--remote` (cuando la rama no es local): `origin` inaccesible (`cannot read origin`), la rama no existe en `origin` (`branch not found on origin: <branch>`) o falla el fetch (`fetch of origin/<branch> failed`) → código `4`.
- Falla `git worktree add` → código `1` (`git worktree add failed`). Si se había creado la rama local a partir de `origin/<branch>`, se revierte (`git branch -D`) para no dejar una rama local sin upstream.

---

### `pr`

```text
th-wt pr <n> [--yes] [--json]
```

Abre el PR `<n>` de GitHub del repo (también uno abierto desde un fork) en `~/.worktrees/<owner>/<repo>/pr-reviews/pr-<n>/code`, en una rama local `review/pr-<n>` con el último commit del PR y sin upstream. Actualiza `origin/<base>` para poder ver el diff. No toca el checkout principal ni tus ramas.

**Modo actualización:** si `pr-reviews/pr-<n>/code` ya es un worktree registrado en la rama `review/pr-<n>` (misma `<n>`), `pr <n>` actualiza el worktree en su sitio para conservar `node_modules`, `dist`, `.nx` y los archivos de `pr-reviews/pr-<n>/` (p. ej. `report.md`):

- **Sin `--yes` (dry-run):** comprueba el head remoto y muestra el plan (`<old7>` a `<new7>` y si hubo force push), sin modificar nada y saliendo con `0`.
- **Con `--yes`:** actualiza `code/` al head nuevo y sincroniza el índice de `codegraph`.
- **Head sin cambios (con o sin `--yes`):** sale con `0` sin tocar la rama ni el reflog.
- **Otro estado:** si solo existe la ruta o solo la rama (o el worktree está en otro directorio), sale con `4` como al crear (`destination already exists` / `branch already exists`); con `HEAD` desacoplado u otra rama en esa ruta, ver «Errores relevantes». Al crear por primera vez, `--yes` se acepta y no cambia nada.

**Orden de las comprobaciones:** primero las locales (sin red ni `gh`):

1. `<n>` entero positivo sin ceros a la izquierda (código `2`).
2. Si existe `pr-reviews/pr-<n>/code` o `review/pr-<n>`: en modo actualización comprueba que no tenga `HEAD` desacoplado ni otra rama, cambios en archivos versionados (`git status --porcelain --untracked-files=no`, ignorando `.codegraph/` como `list`), ni commits propios posteriores al PR (`after_pr` distinto de `0` o desconocido en el reflog) → código `4` (si hay cambios, sugiere `th-review restore`). Si no forma el worktree de `review/pr-<n>`, código `4`.
3. `gh` instalado (código `3`).

Luego la red (también en dry-run de actualización, porque hace falta conocer el head nuevo): `gh pr view`, `git fetch origin refs/pull/<n>/head` (solo `FETCH_HEAD`, no escribe refs) y el fetch de `origin/<base>`. El commit traído debe coincidir con el `headRefOid` que informa `gh` (`FETCH_HEAD` es estado compartido y el PR puede recibir un push entre las dos llamadas); si no, sale con `4` y conviene repetir. En actualización, `forced` es `true` cuando el head viejo no es ancestro del nuevo (`git merge-base --is-ancestor`).

**Cómo se recrea la rama (`--yes`):** para actualizar cuando el head cambia, `th-wt` no usa `git reset --keep`: `th-wt close` y `th-review restore` leen la entrada `branch: Created` más antigua del reflog para contar `after_pr`, y un reset la mantendría en el commit inicial. En su lugar recrea `review/pr-<n>` en tres pasos: `git checkout -q --detach <nuevo>`, `git update-ref -d refs/heads/review/pr-<n> <viejo>` y `git checkout -q -b review/pr-<n>` (sin upstream, conservando archivos ignorados y un reflog que empieza en el commit nuevo). Si el primer `checkout` falla (p. ej. un archivo sin seguimiento que se sobrescribiría), sale con `4` sin cambiar nada; si falla un paso posterior, intenta volver a `review/pr-<n>` si aún existe y sale con `1`.

Si `pr-reviews/pr-<n>/` ya existe con otros archivos (por ejemplo `report.md`) pero sin `code`, se abre igual.

**Dependencias:** `pr` **no instala dependencias** (`deps: "skipped"`): el PR puede ser código de un tercero y la instalación lo ejecutaría (el `.npmrc` y el `packageManager` del PR controlan el gestor, y además hay scripts de ciclo de vida y `.pnpmfile.cjs`; `--ignore-scripts` no basta). Si hay un lockfile soportado (salvo en dry-run), avisa por stderr con el comando a ejecutar a mano en el worktree si confías en el PR (`pnpm install --frozen-lockfile` / `npm ci`).

**Hooks de git:** `pr` ejecuta todas sus llamadas a `git` con `-c core.hooksPath=/dev/null`, así que no corre ningún hook (p. ej. `post-checkout`) al crear ni al actualizar. Con un `core.hooksPath` relativo, como el `.husky/_` de husky, los hooks se buscan dentro del worktree, donde los controla el autor del PR.

**codegraph:** al crear, indexa con `codegraph init -y`; al actualizar con `--yes` sincroniza con `codegraph sync` si ya había índice (o ejecuta `init` si no lo había); en dry-run o sin cambios no se ejecuta (ver «Integración con codegraph»). Es análisis estático y no ejecuta el código del PR.

**Flags:**

| Flag | Efecto |
|---|---|
| `--yes` | Ejecuta la actualización si el worktree del PR ya está abierto. Al crear por primera vez se acepta sin cambios. |
| `--json` | Escribe en stdout el objeto JSON de `pr` (ver §5). |

**Progreso:** siempre (con o sin `--json`), `pr` escribe en stderr `th-wt: fetching origin refs/pull/<n>/head`, `th-wt: fetching origin/<base>` y, según el caso, `creating worktree` e `indexing with codegraph` (al crear) o `syncing codegraph index` / `indexing with codegraph` (al actualizar con `--yes`; nunca `applying repo config` ni `installing dependencies`). La base viene del PR: sus caracteres de control se sustituyen por espacios, como en el resumen.

**Salida:** con `--json`, el objeto de §5 (`pr --json`). Sin `--json`, por stderr:

- Dry-run de actualización (sin `--yes`): `th-wt: dry-run: would update review/pr-<n> from <old7> to <new7>[ (force push)]; pass --yes to update`
- Head sin cambios: `th-wt: review/pr-<n> is already at the PR head <sha7>`
- Al crear o actualizar (`--yes`, con cambio de head), el resumen con los caracteres de control del título y de las ramas sustituidos por espacios (al actualizar añade la línea `updated`):

```text
  path:      ~/.worktrees/acme/demo/pr-reviews/pr-7/code
  PR:        #7 Arreglar el login
  branch:    fix/login
  base:      main
  deps:      skipped
  codegraph: indexed
  updated:   1a2b3c4 -> 5d6e7f8 (force push)
```

**Errores relevantes:**

- `<n>` ausente o que no es un entero positivo, u opción desconocida → código `2`.
- En modo actualización (sin llamar a `gh` ni usar la red): `HEAD` desacoplado o en otra rama, cambios en archivos versionados (sugiere `th-review restore`), o commits propios posteriores al PR / `after_pr` desconocido → código `4`.
- La ruta o la rama ya existen sin formar el worktree de `review/pr-<n>` → código `4` (`destination already exists` / `branch already exists`).
- Falta `gh` → código `3` (`missing dependency: gh`).
- `gh pr view` falla (PR inexistente, sin autenticar o sin acceso) o devuelve algo inesperado, `origin` inaccesible, el PR sin `refs/pull/<n>/head`, la base ausente de `origin` o un commit traído distinto del `headRefOid` de `gh` → código `4`.
- En actualización con `--yes`: `checkout --detach` inicial falla (p. ej. archivo sin seguimiento que se sobrescribiría) → código `4` sin cambiar nada; fallo posterior al recrear la rama → código `1`.

---

### `list`

```text
th-wt list [--remote] [--json]
```

Lista los worktrees del repositorio actual ubicados bajo `~/.worktrees/<owner>/<repo>/` (omite el checkout principal y cualquier worktree fuera de esa raíz).

Para cada worktree informa la rama (o `(detached)`), si el directorio falta (`missing`), si tiene cambios locales (`dirty`, comprobado con `git --no-optional-locks status --porcelain --untracked-files=normal` para no bloquear ni modificar el índice; lo que genera codegraph no cuenta, así que un worktree indexado sale limpio; los cambios en archivos que git versiona bajo `.codegraph/` sí), si está bloqueado con `git worktree lock` (`locked`; en texto añade `, locked` tras el estado: `clean, locked`, `dirty, locked`, `missing, locked`) y si está contenida en la rama por defecto de `origin` (`merged`, calculado contra `refs/remotes/origin/<default>` para que una rama o tag local llamado `origin/<default>` no influya; la salida muestra `origin/<default>`). Sin `--json`, las filas (una por worktree) van a **stdout**, así que se pueden filtrar (`th-wt list | grep login`); los avisos (como el del límite de PRs) y `no worktrees under ~/.worktrees/<owner>/<repo>/` van a **stderr**.

**Flags:**

| Flag | Efecto |
|---|---|
| `--remote` | Consulta en `origin` cuál es la rama por defecto, hace fetch de `refs/remotes/origin/<default>` (sin tocar `origin/HEAD`) y consulta los PRs más recientes en GitHub con `gh pr list` (hasta `TH_PR_LIMIT`, 500 por defecto). Añade a cada worktree la información de su PR (`pr`). Si no hay worktrees bajo la raíz, no usa la red ni `gh` y sale con `0` con la misma salida que `list`. |
| `--json` | Escribe en stdout un único objeto `{repo, worktrees}`. |

Con `--remote`, si `gh` devuelve el total del límite consultado (`TH_PR_LIMIT`, 500 por defecto) y queda alguna rama no contenida sin PR asociado, `list` emite un aviso en stderr:
`th-wt: only the <N> most recent PRs were checked; branches without a PR here may have an older one`.

**Ejemplos:**

```bash
# Listar worktrees con datos locales (offline)
th-wt list

# Listar worktrees actualizando origin/<default> y cruzando con PRs de GitHub en JSON
th-wt list --remote --json
```

**Errores relevantes:**

- Opción o argumento desconocido → código `2`.
- Con `--remote` y sin `gh` en `PATH` (si hay worktrees bajo la raíz) → código `3` (`missing dependency: gh`).
- Falla `git worktree list` → código `1` (`git worktree list failed`, tras el `fatal:` de git).
- Con `--remote`: `origin` inaccesible (`cannot read origin`), `origin` sin rama por defecto (`cannot determine origin's default branch`), fallo del fetch (`fetch of origin/<base> failed`), fallo de `gh pr list` (`gh pr list failed ...`) o respuesta de `gh` que no sea un array JSON de objetos (`unexpected output from gh pr list`) → código `4` (no hay fallback a lista local).

---

### `close`

```text
th-wt close <branch|path> [--remote] [--yes] [--force] [--json]
```

Muestra el plan de cierre (dry-run por defecto) o cierra (con `--yes`) el worktree de `<branch>` o el situado en `<path>` bajo `~/.worktrees/<owner>/<repo>/`, y borra la rama local si tiene rama y su trabajo ya está integrado.

**Reglas de bloqueo y borrado de rama:**

1. **Bloqueo del worktree (`delete.worktree = false`):** un worktree bloqueado con `git worktree lock` (`locked: true`) bloquea siempre el cierre, **también con `--force`** (el plan muestra `delete:    nothing (blocked: worktree is locked)` y `--yes` sale con `4` antes de tocar nada, sugiriendo `git worktree unlock <path>`). Además, sin `--force`, el cierre se bloquea si el worktree tiene cambios sin commitear (`dirty: true`), si `git status` falla existiendo el directorio (`dirty: null` con `missing: false`), o si la rama tiene commits que no están en ninguna ref `refs/remotes/origin/*` (`unpushed > 0`) y no están cubiertos por un PR mergeado.
2. **Borrado de la rama (`delete.branch = true`):** cuando el worktree se puede borrar, la rama también se borra si está contenida en la rama por defecto (`merged: true`) o cubierta por un PR mergeado (`--remote` con `pr.state == "MERGED"` y `pr.ahead == false`), siempre que no sea la rama por defecto de `origin`, no coincida con un `keep <patrón>` del `.conf` de la organización o del repo (ver «Enlaces por repo (`.conf`)») y no esté abierta, en rebase o en bisect en otro worktree (incluido el checkout principal; motivo: `still checked out in another worktree`, `it is being rebased in <ruta>` o `it is being bisected in <ruta>`). En cualquier otro caso, se elimina el directorio del worktree pero se conserva la rama local e informa el motivo (`kept`). Con `keep` (`--force` tampoco la borra; no aplica a worktrees de PR en `pr-reviews/pr-<n>/code` ni a `HEAD` desacoplado): el plan en dry-run muestra `delete:    worktree only (branch kept: it is a long-lived branch (keep <pattern>))`, con `--yes` stderr escribe `th-wt: branch <branch> kept: it is a long-lived branch (keep <pattern>)` y el JSON mantiene `delete.branch: false`. `close` lee siempre ambos `.conf` (también con `--remote`, antes de cualquier acceso a la red): si alguna línea es inválida (incluida una entrada `link`, no `link?`, cuya ruta ya no existe en el checkout principal, o cualquier `link`/`link?` cuyo origen en el checkout principal es inválido), sale con código `4` (`th-wt: <conf>:<línea>: <motivo>`) y no borra nada.
3. **Borrado seguro del ref:** `close --yes` lee el OID de `refs/heads/<branch>` al empezar y borra la rama con `git update-ref -d refs/heads/<branch> <oid>` (limpiando también la sección `branch.<branch>` en git config). Si la rama recibió un commit nuevo mientras corría `close`, `update-ref` falla, la rama se conserva con el commit intacto y el comando termina con `0` avisando `kept: it moved while closing`. Justo antes de borrar, `close --yes` vuelve a leer `git worktree list`: si el worktree ya no está en `<branch>` (alguien cambió de rama mientras corría `close`), sale con `4` (`<ruta> is no longer on branch <branch> (it changed while closing); nothing deleted`) sin borrar nada.
4. **Archivos ignorados (`ignored`):** el plan lista los nombres de archivos y directorios ignorados por git en el worktree (con directorios colapsados como `build/`, sin mostrar nunca su contenido; no lista los symlinks creados por `link`, ni un directorio que solo contiene symlinks, porque borrarlos no pierde datos; tampoco lista lo que genera codegraph en `.codegraph/`, que `close --yes` borra a propósito, ni lo cuenta como `dirty`; si el repo versiona archivos bajo `.codegraph/`, los cambios en ellos sí cuentan como `dirty` y bloquean el cierre sin `--force`). Se eliminan con el directorio del worktree y nunca bloquean el cierre.
5. **`.codegraph/` (con `--yes`):** si es un directorio real (no un symlink) y git no versiona nada dentro, `th-wt` borra `.codegraph/` él mismo justo antes de `git worktree remove`, sin ejecutar `codegraph` (no hace falta que esté instalado). No usa `codegraph uninit`: además de borrar la carpeta, quita los hooks de sincronización de git del `.git/hooks`, que comparten el checkout principal y todos los worktrees, y el kit no escribe en tu repo. Si git versiona algo bajo `.codegraph/`, `th-wt` no lo toca: `git worktree remove` se lleva el índice ignorado. `TH_CODEGRAPH=off` no afecta a `close`. El dry-run no toca nada.

   Limitación conocida: `.codegraph/` se borra justo antes de `git worktree remove`; si ese `remove` falla (p. ej. un worktree con submódulos), el worktree se queda sin su índice. Regéneralo con `codegraph init -y` dentro de él.

**Worktrees de PR (`pr-reviews/pr-<n>/code`):** `close review/pr-<n>` aplica reglas propias. Un worktree es de PR si su rama es `review/pr-<n>` y está en `pr-reviews/pr-<n>/code` con la misma `<n>`; cualquier otra combinación (una rama `review/…` creada con `new`, o otra rama activada dentro de `pr-reviews/pr-<n>/code`) se cierra con las reglas normales.

- La rama `review/pr-<n>` se borra (es solo una copia local del PR): no se mira `merged` ni `unpushed`. El plan lo dice. Excepción: con `--force` y `after_pr` distinto de `0` (o `null`) se cierra el worktree pero se conserva la rama, porque puede tener commits tuyos que nada más contiene (`kept: it may have commits of yours after the PR`). Bórrala tú con `git branch -D review/pr-<n>`; mientras exista, `pr <n>` sale con `4`. También se conserva si está abierta, en rebase o en bisect en otro worktree.
- Bloquean sin `--force`: cambios sin commitear (`dirty`) y commits tuyos posteriores al PR (`after_pr > 0`). Se cuentan desde la creación de la rama (primera entrada de su reflog), sin los que ya están en alguna rama de `origin` (un merge de la base dentro del worktree solo cuenta tu commit de merge; lo que pusheaste deja de contar). Los commits que traigas a mano (por ejemplo las novedades de un PR de fork con `git pull origin pull/<n>/head`) nunca llegan a `origin/*` y cuentan como tuyos: el cierre se bloquea y hace falta `--force`, que en ese caso conserva la rama; sin reflog, o si la primera entrada ya no es la de creación, `after_pr` es `null` y también bloquea. En vez de `unpushed`, el plan muestra esos commits (hasta 10).
- Tras `git worktree remove` se borra `pr-reviews/pr-<n>/` solo si quedó vacío (`rmdir`, nunca `rm -r`). El plan y el `--json` listan en `kept` los nombres que se conservan.

**Cierre por ruta y `HEAD` desacoplado (`<path>`):**

- Un argumento que empieza por `/` o `.` se interpreta como ruta (una rama válida nunca empieza así). La ruta se hace absoluta (relativa al directorio actual), se quita una `/` final y se resuelven los symlinks del ancestro existente más profundo (como la raíz de worktrees), así que un worktree cuyo directorio ya no existe también se encuentra por ruta relativa o a través de un symlink.
- Si el worktree en esa ruta tiene rama, cierra el worktree de esa ruta con el mismo plan, JSON y flujo que `close <esa rama>` (incluidas las reglas de `pr-reviews/pr-<n>/code`), aunque la rama esté abierta en otro worktree con `git worktree add -f`.
- Si el worktree tiene el `HEAD` desacoplado (p. ej. a mitad de un `git rebase` o `git bisect`), bloquean sin `--force` los cambios sin commitear (`dirty`), el estado ilegible (`dirty: null`) y los commits alcanzables solo desde ese `HEAD` (`git rev-list --count <oid HEAD> --not --branches --remotes=origin`, informados en `unpushed`; con `--force` se pierden, mientras la rama original sigue intacta en su commit). No hay rama que borrar (`delete.branch: false`; con `--yes` no se imprime ninguna línea `th-wt: branch … kept`, salvo en un worktree de PR (`pr-reviews/pr-<n>/code`): ahí se quita `pr-reviews/pr-<n>/` si quedó vacío, la rama `review/pr-<n>` se conserva y stderr dice `th-wt: branch review/pr-<n> kept (detached HEAD); to reopen PR <n> with th-wt pr, delete it first: git branch -D review/pr-<n>`).
- `--remote` no aplica con `HEAD` desacoplado: sale con código `2` (`th-wt: --remote needs a branch: <ruta> has a detached HEAD`).
- Salida en texto (stderr) para un worktree desacoplado: `  branch:    (detached)`, `  unpushed:  <n> commits only in this HEAD` y `  delete:    worktree only (detached HEAD, no branch)` o `nothing (blocked: …)`. Con `--yes` y sin `--force`, el error usa `<n> commit(s) only in its detached HEAD` (combinado con `uncommitted changes` e `in <ruta>`, terminado en ` (use --force to close anyway)`).

**Flags:**

| Flag | Efecto |
|---|---|
| `--remote` | Actualiza `origin/<default>` y consulta con `gh` los PRs de `<branch>` (hasta 1000). Si el PR más reciente del mismo repo está `MERGED` y `ahead: false`, los commits sin push cuentan como integrados en el PR (no bloquean) y la rama se borra al cerrar (salvo que sea la rama por defecto de `origin`, coincida con un `keep` del `.conf` o esté abierta, en rebase o en bisect en otro worktree). |
| `--yes` | Ejecuta el cierre. Sin `--yes`, `close` actúa en modo dry-run: no modifica nada y sale con `0`. |
| `--force` | Permite cerrar aunque haya cambios sin commitear, commits sin push o estado de git ilegible, y pasa `--force` a `git worktree remove` (no desbloquea un worktree con `git worktree lock`). La rama no integrada se sigue conservando; los cambios sin commitear y archivos ignorados del directorio se pierden. |
| `--json` | Escribe en stdout un objeto JSON con el estado y lo que se borra (o se borraría). |

**Ejemplos:**

```bash
# Ver el plan de cierre sin borrar nada (dry-run)
th-wt close feature/login

# Ejecutar el cierre tras revisar el plan
th-wt close feature/login --yes

# Cerrar una rama integrada mediante squash merge en GitHub
th-wt close feature/squash --remote --yes

# Forzar el cierre descartando cambios sin commitear o commits sin push
th-wt close feature/wip --yes --force

# Cerrar por ruta un worktree con HEAD desacoplado (p. ej. rebase a medias)
th-wt close ~/.worktrees/acme/demo/feature-wip
```

**Errores relevantes:**

- Falta `<branch|path>`, se pasa más de un argumento, opción desconocida, nombre de rama inválido o `--remote` con un worktree bajo la raíz con `HEAD` desacoplado (`th-wt: --remote needs a branch: <ruta> has a detached HEAD`) → código `2`.
- Con `--remote`, si la rama o ruta tiene worktree bajo la raíz, y sin `gh` en `PATH` → código `3` (`missing dependency: gh`).
- La rama no existe, es huérfana sin commits o su worktree no está bajo `~/.worktrees/<owner>/<repo>/` (también si esa rama está en `HEAD` desacoplado en otro worktree, donde hay que cerrarlo por ruta) → código `4` (`no worktree for branch <branch> under <root>`). Con `--remote`, este caso y el siguiente se comprueban antes de usar la red o `gh`.
- La ruta no corresponde a ningún worktree de git o está fuera de `~/.worktrees/<owner>/<repo>/` (tenga o no rama) → código `4` (`no worktree at <ruta resuelta> under <root>`).
- Con `--remote`: errores de acceso a `origin` o a `gh` (mismas causas que `list --remote`) → código `4` (sin borrar nada).
- Con `--yes` ejecutado desde dentro del directorio del worktree a cerrar (o un subdirectorio suyo), también si la ruta del shell está escrita con otras mayúsculas en un sistema de archivos que no las distingue → código `4` (`cannot close <path> from inside it: run close from another directory`).
- Con `--yes` cuando el worktree está bloqueado con `git worktree lock` (`locked: true`, incluso con `--force`) → código `4` (`... worktree is locked ... (unlock it first: git worktree unlock <path>)`).
- Con `--yes` y sin `--force` cuando el cierre está bloqueado por otro motivo (`dirty: true`, `unpushed > 0` no cubiertos, commits solo en el `HEAD` desacoplado, o `git status` ilegible) → código `4` (`<motivo> (use --force to close anyway)`).
- Con `--yes` cuando `git worktree remove` falla (por ejemplo, un worktree con submódulos) → código `4` (`git could not remove <path> (see git's message above)`).

---

### `link`

```text
th-wt link <branch> [--json]
```

Re-aplica el `.conf` de la organización y el del repo (ver «Enlaces por repo») al worktree ya abierto de `<branch>` bajo `~/.worktrees/<owner>/<repo>/`: crea los enlaces que faltan tras agregar una línea, sin recrear el worktree. `<branch>` debe ir como primer argumento. Solo agrega symlinks, como `new`, así que no hay dry-run ni `--yes`; nunca borra ni modifica nada existente.

- Aplica las mismas validaciones que `new` (ver «Enlaces por repo»): el formato de la ruta, los globs, los duplicados, `node_modules` y la existencia y el origen permitido en el checkout principal se comprueban antes de tocar nada; el padre existente en el worktree y el gitignore de la rama de ese worktree, contra el worktree. Se validan todas las entradas antes de crear ningún enlace.
- Una entrada que ya es un symlink a `<checkout principal>/<ruta>` se omite sin avisar y no aparece en `linked`, pero se comprueba que git lo siga ignorando en el worktree; si no (p. ej. el `.gitignore` de la rama ahora dice `.wiki/`, que no ignora un symlink), sale con `4` y deja el enlace como está. Cualquier otra cosa en esa ruta del worktree (un archivo, un directorio, otro symlink) sale con `4` antes de enlazar nada, con `already exists in the worktree` aunque además no esté ignorada (se comprueba antes que el gitignore).
- Si la validación falla, el worktree **no** se elimina (a diferencia de `new` y `checkout`, que deshacen la creación). Si un `ln` falla a mitad, sale con `1` y los enlaces ya creados se quedan.
- Sin `.conf` de organización ni de repo: sale con `0`, `linked: []` y el aviso `th-wt: no repo config (<conf del repo>); nothing to link`.
- Es offline: no usa la red, no instala dependencias y no ejecuta `codegraph`.
- Con una rama `review/pr-*`, o cuyo worktree está bajo `<raíz>/pr-reviews/` (p. ej. una rama creada con `git switch -c` dentro de `pr-reviews/pr-<n>/code`), sale con `4`: el `.conf` nunca se aplica al código de un PR.
- Si la rama está abierta en varios worktrees bajo la raíz (`git worktree add -f`), solo se aplica al primero que lista `git worktree list`.
- Escribe en stderr `th-wt: applying repo config <conf>` y un `th-wt: linked <ruta>` por cada enlace creado. Sin `--json`, al terminar bien escribe en stderr un resumen y en stdout no imprime nada:

```text
  path:      <ruta>
  branch:    <rama>
  linked:    .wiki, docs/local
```

(`linked`: rutas separadas por `, `, o `none`.)

**Flags:**

| Flag | Efecto |
|---|---|
| `--json` | Escribe en stdout un objeto JSON con `path`, `branch`, `repo` y `linked`. |

**Ejemplos:**

```bash
# Tras agregar `link docs/local` al .conf, enlazarlo en un worktree ya abierto
th-wt link feature/login

# Lo mismo con salida JSON
th-wt link feature/login --json
```

**Errores relevantes:**

- Falta `<branch>`, una opción va antes de `<branch>`, hay opciones o argumentos desconocidos, o `<branch>` es `HEAD` / inválido → código `2`.
- `<branch>` es una copia de un PR → código `4` (`<branch> is a PR copy (review/pr-*): the repo .conf is never applied to PR code`).
- El worktree de `<branch>` está bajo `pr-reviews/` → código `4` (`<ruta> is a PR worktree (pr-reviews/): the repo .conf is never applied to PR code`).
- La rama no tiene worktree bajo la raíz (no está abierta, o solo está abierta en el checkout principal) → código `4` (`no worktree for branch <branch> under <root>`).
- El directorio del worktree ya no existe → código `4` (`worktree directory of <branch> no longer exists: <ruta>`).
- Una línea inválida del `.conf` (de la organización o del repo) → código `4` (`<conf>:<línea>: <motivo>`, mismos motivos que en `new`).
- Una ruta ya ocupada en el worktree → código `4` (`<conf>:<línea>: <ruta> already exists in the worktree (not a link to <principal>/<ruta>)`).
- Falla un `ln` → código `1` (`cannot link <ruta> in <destino>`).

---

## 3. Red

El acceso a la red es explícito:

| Subcomando | ¿Cuándo usa la red? | Operaciones de red | ¿Requiere `gh`? |
|---|---|---|---|
| `new` | **Siempre** (tras superar las comprobaciones locales) | `git ls-remote --symref origin HEAD`, `git ls-remote --heads origin refs/heads/<branch>` y `git fetch -q --no-tags origin +refs/heads/<base>:refs/remotes/origin/<base>` | No |
| `checkout` | **Con `--remote`** y solo si la rama no existe en local (`refs/heads/<branch>`) para consultar `origin`; **además, siempre que haya lockfile**, para instalar dependencias (acceso al registro de paquetes) | `git ls-remote --heads origin refs/heads/<branch>` y `git fetch -q --no-tags origin +refs/heads/<branch>:refs/remotes/origin/<branch>`; instalación con `pnpm` / `npm` | No |
| `list` | **Solo con `--remote`** y si hay algún worktree bajo la raíz | `git ls-remote --symref origin HEAD`, `git fetch -q --no-tags origin +refs/heads/<default>:refs/remotes/origin/<default>` y `gh pr list -R <owner>/<repo> --state all --limit <pr_limit> ...` | Sí (con `--remote`) |
| `pr` | **Siempre** (también en dry-run de actualización, tras superar las comprobaciones locales) | `gh pr view <n> -R <owner>/<repo> --json number,title,headRefName,baseRefName,headRefOid`, `git fetch -q --no-tags origin refs/pull/<n>/head` y `git fetch -q --no-tags origin +refs/heads/<base>:refs/remotes/origin/<base>` | Sí |
| `close` | **Solo con `--remote`** y si la rama o ruta tiene worktree bajo la raíz | Igual que `list --remote`, pero filtrando en `gh pr list` con `--limit 1000 --head <branch>` | Sí (con `--remote`) |
| `link` | **Nunca** | Ninguna: no usa la red, no instala dependencias y no ejecuta `codegraph` | No |

### Instalación de dependencias

`new` y `checkout` instalan las dependencias del worktree con `pnpm` o `npm`, que usan la red (registro de paquetes) aunque el subcomando no la use por otra vía. Es la única red que usa `checkout` sin `--remote`. Estas llamadas no escriben ninguna ref de git. `pr` no instala dependencias.

### Refs que escribe

- Todos los `fetch` usan `--no-tags` y, salvo el del PR, el refspec explícito `+refs/heads/<rama>:refs/remotes/origin/<rama>`. El fetch de `pr` a `refs/pull/<n>/head` solo escribe `FETCH_HEAD`.
- Aparte de `FETCH_HEAD` (contabilidad propia de git), la única ref escrita fuera del worktree es `refs/remotes/origin/<rama>` de la rama consultada (`<base>` en `new` y en `pr`, `<branch>` en `checkout --remote`, o la rama por defecto de `origin` en `list --remote` y `close --remote`).
- No descarga tags del remoto al repositorio local.
- **Nunca crea ni modifica `refs/remotes/origin/HEAD`**, ni siquiera cuando no existe en local o apunta a otra rama.

### Sin prompts: terminal, askpass y SSH

Al iniciar, antes de ejecutar cualquier comando `git`, `th-wt` desactiva los prompts de terminal, de askpass y de SSH que pueden dejar esperando al agente (los credential helpers no se tocan; ver «Límites conocidos»). Si `origin` no se puede alcanzar sin interacción, `git` falla de inmediato y `th-wt` sale con código `4` (igual que con un `origin` inaccesible).

- **Terminal:** exporta `GIT_TERMINAL_PROMPT=0`, así `git` no pide usuario y contraseña por la terminal.
- **Askpass:** exporta `GIT_ASKPASS=` (vacío). Con ese valor `git` omite todos los askpass: `GIT_ASKPASS`, `core.askPass` y `SSH_ASKPASS`.
- **SSH:** exporta `GIT_SSH_COMMAND="<base> -o BatchMode=yes"`. `<base>` es el comando que `git` usaría de todos modos, con su precedencia: `GIT_SSH_COMMAND` del entorno, si no `core.sshCommand`, si no `ssh`. Se conserva el comando del usuario y solo se añade `BatchMode=yes`: `ssh` falla de inmediato en lugar de pedir la passphrase de una clave, una contraseña o confirmar una clave de host desconocida, y no ejecuta su askpass.
- **Askpass de SSH:** exporta `SSH_ASKPASS_REQUIRE=never`, así `ssh` nunca ejecuta su askpass (OpenSSH 8.4 o posterior).

Si el comando del usuario ya incluye `-o BatchMode=no`, prevalece el suyo (`ssh` conserva el primer valor de cada opción).

Estas variables las heredan también los procesos `git` que lanzan `pnpm` / `npm` al instalar dependencias.

Límites conocidos:

- **`GIT_SSH`:** si el usuario solo usa `GIT_SSH` (un programa, no un comando) y no define `GIT_SSH_COMMAND` ni `core.sshCommand`, `th-wt` no lo toca y ese caso no recibe `BatchMode`. `SSH_ASKPASS_REQUIRE=never` sí sigue bloqueando el askpass de `ssh`, pero `ssh` aún puede preguntar por la terminal si hay una.
- **Credential helpers:** no se desactivan. Uno interactivo (p. ej. Git Credential Manager, que puede abrir el navegador) puede dejar esperando al agente aunque `GIT_TERMINAL_PROMPT=0`.
- **`core.sshCommand` del repo en la instalación de dependencias:** como `GIT_SSH_COMMAND` se exporta con el `core.sshCommand` del repo, los procesos `git` de `pnpm` / `npm` (p. ej. al clonar dependencias de git) también lo usan; antes solo veían la configuración global, sin un `core.sshCommand` local ni el de un `includeIf`. Con dependencias de git de otra cuenta, la instalación puede fallar.
- **Comandos no compatibles con OpenSSH:** un `core.sshCommand` que no acepta `-o` (p. ej. `plink`) fallará, porque `th-wt` le añade `-o BatchMode=yes`.

### Requisitos de `gh` en `pr`, `list --remote` y `close --remote`

- `gh` debe estar instalado (si falta, código `3`) y autenticado con acceso de lectura a `<owner>/<repo>` (si falla la autenticación o la red, código `4`).
- `th-wt` pasa siempre `-R <owner>/<repo>` sin host: `gh` consulta `github.com` por defecto, o el servidor definido en la variable de entorno `GH_HOST` (GitHub Enterprise).
- Solo se consideran PRs del mismo repositorio (`isCrossRepository: false`); los PRs abiertos desde forks con el mismo nombre de rama se ignoran.

---

## 4. Códigos de salida

| Código | Significado | Causas típicas por subcomando |
|---|---|---|
| `0` | OK | **Todos:** `-h` / `--help`.<br>**`new` / `checkout`:** worktree creado.<br>**`pr`:** worktree creado, actualizado (`--yes`), plan de actualización en dry-run (sin `--yes`) o worktree ya al día.<br>**`link`:** enlaces creados, o nada que enlazar (también sin `.conf`).<br>**`list`:** listado completado (haya o no worktrees).<br>**`close`:** plan mostrado (sin `--yes`, incluso si está bloqueado) o worktree eliminado (con `--yes`, se haya borrado o conservado la rama). |
| `1` | Error de ejecución | **Todos:** falla `git worktree list` (`git worktree list failed`), al comprobar la raíz de worktrees o en cualquier lectura posterior; no se borra ni se crea nada.<br>**`new` / `checkout`:** falla `git worktree add` tras superar las validaciones previas (conflicto de refs como `conf` con `conf/x` o permisos de escritura en `~/.worktrees`), o falla el enlace de una entrada ya validada del `.conf` (se deshace la creación).<br>**`pr --yes`:** falla un paso posterior al `checkout --detach` inicial al recrear `review/pr-<n>`.<br>**`link`:** falla un `ln` tras validar (`cannot link <ruta> in <destino>`; los enlaces ya creados se quedan). |
| `2` | Uso incorrecto | **Todos:** sin subcomando, subcomando desconocido, opción desconocida o argumento posicional inesperado.<br>**`new`:** falta `<branch>`, opción antes de `<branch>`, `--base` vacío o sin argumento, `<branch>` es `HEAD` o formato inválido de `<branch>` / `--base` (p. ej. `main~1`, `bad..name`).<br>**`checkout`:** falta `<branch>`, opción antes de `<branch>`, `<branch>` es `HEAD` o formato de rama inválido.<br>**`new` / `checkout`:** además, una rama cuyo nombre normalizado es `pr-reviews`.<br>**`pr`:** `<n>` ausente o que no es un entero positivo sin ceros a la izquierda.<br>**`close`:** falta `<branch\|path>`, más de un argumento posicional, formato de rama inválido o `--remote` con un worktree bajo la raíz con `HEAD` desacoplado.<br>**`link`:** falta `<branch>`, opción antes de `<branch>`, `<branch>` es `HEAD` o formato de rama inválido. |
| `3` | Dependencia faltante | **Todos:** falta `git` o `jq` en `PATH`.<br>**`pr` / `list --remote` / `close --remote`:** falta `gh` en `PATH` (en `list --remote` y `close --remote`, solo si hay un worktree que consultar). |
| `4` | Precondición no cumplida | **Todos:** fuera de un repositorio git, sin remote `origin` o URL de `origin` con formato no soportado, o configuración inválida (archivo `config` o variables de entorno; ver «Configuración»).<br>**`new`:** destino ya existente, la rama ya existe en local o en `origin`, `origin` inaccesible, `origin` sin rama por defecto (sin `--base`), o `--base` no existe en `origin` / falla el fetch.<br>**`checkout`:** destino ya existente, rama ya abierta (o en un worktree cuyo directorio no se encuentra), en rebase o en bisect en el checkout principal o en otro worktree, rama inexistente en local y en `refs/remotes/origin/<branch>` (sin `--remote`), o con `--remote` `origin` inaccesible / rama inexistente en `origin` / fallo de fetch.<br>**`new` / `checkout`:** además, una entrada inválida del `.conf` de la organización o del repo (`th-wt: <conf>:<línea>: <motivo>`; se deshace la creación).<br>**`pr`:** la ruta `pr-reviews/pr-<n>/code` o la rama `review/pr-<n>` ya existen sin formar el worktree del PR, o en modo actualización por `HEAD` desacoplado / otra rama, cambios en archivos versionados, commits propios posteriores al PR (o `after_pr` desconocido en el reflog) o fallo en el `checkout --detach` inicial; `gh pr view` falla o devuelve algo inesperado, falla un fetch de `origin` (PR sin `refs/pull/<n>/head`, `origin` inaccesible, base ausente), o el commit traído no es el `headRefOid` de `gh`.<br>**`list --remote`:** si hay worktrees bajo la raíz: `origin` inaccesible, `origin` sin rama por defecto, fallo del fetch, fallo de `gh pr list` (sin autenticar o sin acceso) o salida JSON inesperada de `gh`.<br>**`close`:** `.conf` de la organización o del repo inválido (`th-wt: <conf>:<línea>: <motivo>`, incluida una entrada `link` (no `link?`) cuya ruta ya no existe en el checkout principal, o una entrada `link`/`link?` cuyo origen en el checkout principal es inválido; también con `--remote`, antes de usar la red, sin borrar nada), la rama no tiene worktree bajo `~/.worktrees/<owner>/<repo>/` (o no existe / es huérfana), o la ruta no tiene worktree bajo esa raíz (`no worktree at <ruta> under <root>`), errores de `--remote` (igual que `list --remote`), o con `--yes`: ejecutado desde dentro del worktree a cerrar, bloqueado por `git worktree lock` (incluso con `--force`), o sin `--force` por cambios sin commitear / commits sin push (o commits solo en el `HEAD` desacoplado; en un worktree de PR, commits propios posteriores al PR o desconocidos) / `git status` ilegible, o fallo de `git worktree remove` (p. ej. worktree con submódulos).<br>**`link`:** `<branch>` es `review/pr-*` o su worktree está bajo `pr-reviews/`, la rama no tiene worktree bajo `~/.worktrees/<owner>/<repo>/` (o solo está abierta en el checkout principal), el directorio del worktree ya no existe, una entrada inválida del `.conf` (`th-wt: <conf>:<línea>: <motivo>`; no se crea ningún enlace y el worktree se conserva) o una ruta ya ocupada en el worktree (`already exists in the worktree`). |

---

## 5. Salida `--json`

Con `--json`, todos los subcomandos escriben un único objeto JSON en **stdout** (generado con `jq`). Los avisos y errores siguen saliendo por **stderr**. Sin `--json`, los mensajes para personas también van a stderr, salvo la ayuda de `--help`/`-h` y las filas de `list`, que van a stdout.

### `new --json` y `checkout --json`

Devuelven el mismo esquema:

| Campo | Tipo | Descripción |
|---|---|---|
| `path` | `string` | Ruta absoluta del worktree creado (`~/.worktrees/<owner>/<repo>/<rama-normalizada>`). |
| `branch` | `string` | Nombre real de la rama en git. |
| `repo` | `string` | `<owner>/<repo>` derivado de `origin`. |
| `linked` | `string[]` | Rutas enlazadas desde los `.conf` (primero las de la organización, luego las del repo, en el orden de cada archivo; sin las `link?` omitidas: ausentes o versionadas); `[]` si no hay `.conf` (ver «Enlaces por repo»). |
| `deps` | `string` | Resultado de la instalación de dependencias: `"pnpm"`, `"npm"` (instaladas), `"skipped"` (sin lockfile soportado, el gestor o el `deps-prefix` no están en `PATH`, `TH_INSTALL_DEPS=0`, o es `pr`) o `"failed"` (el gestor salió con error). |
| `codegraph` | `boolean` | `true` si `codegraph init` indexó el worktree; `false` si `codegraph` no está instalado, `TH_CODEGRAPH=off`, el worktree ya traía un `.codegraph` o el `init` falló (ver «Integración con codegraph»). |

```json
{
  "path": "/Users/alice/.worktrees/acme/demo/feature-login",
  "branch": "feature/login",
  "repo": "acme/demo",
  "linked": [".wiki", ".env"],
  "deps": "pnpm",
  "codegraph": true
}
```

#### Enlaces por repo (`.conf`)

`new` y `checkout` validan `${XDG_CONFIG_HOME:-$HOME/.config}/th-worktools/repos/<owner>/<repo>.conf` (y el de la organización, ver «Configuración de organización») antes de crear nada (y, tras crear el worktree y antes de instalar las dependencias, enlazan sus `link`); `close` lo lee siempre (también con `--remote`, antes de cualquier acceso a la red) para aplicar `keep`. Sin ese archivo no se enlaza nada ni se protegen ramas extra, y no hay aviso (`link` sí avisa por stderr). `pr` nunca lee el `.conf`, y `checkout` de una rama `review/pr-*` tampoco lo aplica: el código del PR podría leer los `.env` enlazados. Para un worktree ya abierto, `th-wt link <rama>` re-aplica el `.conf` y crea solo los enlaces que faltan (ver `link`); tampoco lo aplica a `review/pr-*`. Ejemplos ficticios: `examples/config/repos/mi-org/mi-repo.conf` y `examples/config/repos/mi-org.conf`.

```text
# una entrada por línea; # y las líneas vacías se ignoran
link .wiki
link .env
link docs/local
deps-prefix with-token
keep develop
keep release/*
```

El archivo se lee línea a línea, nunca con `source`. Las acciones son `link <ruta>` (no hay `copy`), `link? <ruta>` (como `link`, pero si la ruta no existe en el checkout principal, o está versionada en el checkout principal o en la rama del worktree, se omite sin error ni aviso y no aparece en `linked`; un symlink roto en el checkout principal no cuenta como ausente y sale con `4`, igual que el resto de validaciones), `deps-prefix <comando>` (ver «Instalación de dependencias») y `keep <rama>` (declara ramas de larga vida que `close` conserva como la rama por defecto de `origin`, incluso con `--force`; es el nombre de la rama local y los prefijos `origin/`, `refs/` y `remotes/origin/` se rechazan sin distinguir mayúsculas —una rama local que se llame de verdad `origin/…` no se puede proteger por nombre exacto, solo con un comodín como `keep origin*/release/1`—; se permiten varias líneas `keep` y admite opcionalmente un único `*`, validado con `git check-ref-format --refspec-pattern refs/heads/<p>`, que hace match con cualquier cadena incluyendo `/`, de modo que `release/*` también cubre `release/1.0/fix`; `new` y `checkout` la validan antes de crear nada y por lo demás la ignoran). Cada enlace es un symlink con destino absoluto `<checkout principal>/<ruta>` (el checkout principal es la primera entrada de `git worktree list`); los directorios intermedios se crean en el worktree. Sin `--json`, informa `th-wt: linked <ruta>` por stderr, una línea por enlace.

**Validación:** se validan todas las líneas del `.conf`. Cada `<ruta>` de `link` debe cumplir:

- Relativa, sin `/` inicial, sin segmentos `.`, `..` ni vacíos y sin barra final.
- Sin globs (`*`, `?`, `[`).
- Sin duplicados ni solapamientos con otra entrada (`docs` y `docs/local`).
- Existir en el checkout principal y tener un origen válido (aplica a `link` y `link?`; un symlink roto no cuenta como ausente): no ser un symlink roto ni irresoluble; su ruta canónica `t` (siguiendo la cadena de symlinks; todas las comparaciones de ruta se hacen por identidad de archivo con `-ef`, así que la grafía de mayúsculas o la normalización Unicode del symlink no cambian el resultado) nunca puede ser el directorio git común del repo (`git rev-parse --git-common-dir`, resuelto de forma canónica) ni estar dentro de él. Si resuelve a un archivo, solo se rechaza si está dentro de ese directorio git común (p. ej. `.envrc -> .git/config`); el resto de archivos se acepta sin más comprobaciones. El resto de reglas aplican solo si resuelve a un directorio: si `t` está estrictamente dentro del checkout principal (se comprueba antes que `$HOME`; p. ej. una `.wiki` que es un clon con su propio `.git`), se acepta salvo que solape la carpeta de worktrees de este repo (`<raíz>/<owner>/<repo>`: ella, un ancestro suyo como la raíz global o algo dentro como un worktree hermano; así un repo puede vivir dentro de `TH_WORKTREES_ROOT`, p. ej. `~/projects/demo` bajo `~/projects`); si no, `t` debe estar estrictamente dentro de `$HOME` (con `$HOME` resoluble y distinto de `/`, nunca el propio `$HOME`), sin ser el repo ni un ancestro suyo y sin solapar la raíz global de worktrees (ella, un ancestro suyo o algo dentro).
- Si algún padre de la ruta ya existe en el worktree, ser un directorio real (no un archivo versionado ni un symlink).
- Estar ignorada por git **en el worktree nuevo** (`git check-ignore`, con el `.gitignore` de la rama abierta). Git ve un symlink como un archivo, así que `.wiki/` con barra final no lo cubre: la entrada debe ir sin barra (`.wiki`) en el `.gitignore` o en el `.git/info/exclude` del repo, que es local y se comparte entre todos los worktrees. `th-wt` no escribe nunca en `.git/info/exclude`: lo añade el usuario. Una ruta versionada también se rechaza.

**Entrada inválida (en el `.conf` de la organización o en el del repo):** sale con código `4`, no deja nada creado en `new`/`checkout` (si falló después de crear el worktree, se elimina el worktree y, si la creó este comando y sigue en su commit de inicio, la rama; una rama local existente abierta con `checkout` se conserva) y no borra nada en `close` (también falla si la ruta de un `link` ya no existe en el checkout principal o si el origen de un `link`/`link?` en el checkout principal es inválido), ni en `link`, que nunca elimina el worktree; escribe `th-wt: <ruta del .conf que contiene la línea>:<línea>: <motivo>` en stderr. Motivos:

| Motivo | Causa |
|---|---|
| `unknown action '<a>' (only 'link', 'link?', 'deps-prefix' and 'keep' are supported)` | Acción distinta de `link`, `link?`, `deps-prefix` y `keep` (incluida `copy`). |
| `expected 'link <path>'` | Falta la ruta o hay más de una (las rutas con espacios no se admiten). |
| `expected 'link? <path>'` | Lo mismo, para `link?`. |
| `path must be relative, without '.', '..' or empty segments and without a trailing slash: <p>` | Ruta absoluta, con `.`, `..`, segmentos vacíos o barra final. |
| `globs are not supported: <p>` | La ruta contiene `*`, `?` o `[`. |
| `<p> overlaps <q> (line <n>)` | Duplicada o contenida en otra entrada del mismo archivo. |
| `<p> overlaps <q> (<otro conf>:<n>)` | Contenida en (o que contiene a) una entrada del otro `.conf` (organización o repo) que no es la misma ruta. |
| `<p> does not exist in the main checkout (<main>)` | No existe en el checkout principal (solo `link`; `link?` la omite, salvo que sea un symlink roto, que falla con `4` en ambos). |
| `<p> in the main checkout is a broken symlink or cannot be resolved` | El origen en el checkout principal es un symlink roto o no se puede resolver (`link` y `link?`; un symlink roto no cuenta como ausente). |
| `<p> resolves to <t>: a linked path must not be the repo's git directory or be inside it` | El origen (directorio o archivo, siguiendo la cadena de symlinks) es el directorio git común del repo (`git rev-parse --git-common-dir`) o está dentro de él (p. ej. `.wiki -> .git`, algo dentro de `.git`, `.envrc -> .git/config`, y con un git dir separado de `git init --separate-git-dir`, donde git toma el propio git dir como checkout principal, se rechaza cualquier entrada como `link hooks` o `link config`; `link` y `link?`, los caracteres de control de `<t>` salen como espacios). |
| `<p> resolves to <t>: a linked directory must be inside the main checkout or strictly inside $HOME, and must not contain the repo or overlap the worktrees root` | El origen es un directorio fuera del checkout principal y fuera de `$HOME`, es el propio `$HOME`, es el repo o un ancestro suyo, solapa la raíz de worktrees (dentro del checkout principal, `<raíz>/<owner>/<repo>`; fuera, la raíz global; comparaciones por `-ef`, sin depender de mayúsculas ni de normalización Unicode), o `$HOME` no se puede resolver o es `/` (`link` y `link?`; los caracteres de control de `<t>` salen como espacios). |
| `<p>: parent <dir> in the worktree is not a directory` | Un padre existente en el worktree es un archivo o un symlink. |
| `expected 'deps-prefix <command>'` | Falta el valor o hay más de una palabra. |
| `deps-prefix must be a command name in PATH, without '/': <v>` | El valor contiene `/` (una ruta relativa ejecutaría un archivo de la rama). |
| `duplicate deps-prefix (line <n>)` | Segunda línea `deps-prefix` (`<n>` = la primera). |
| `expected 'keep <branch>'` | Falta la rama/patrón o hay más de una palabra. |
| `keep must be a branch name or a pattern with a single '*': <p>` | El valor no pasa `git check-ref-format --refspec-pattern refs/heads/<p>` (admite a lo sumo un `*`). |
| `keep takes a local branch name, without 'origin/', 'refs/' or 'remotes/origin/' (use 'keep <branch>'): <p>` | Empieza por `origin/`, `refs/` o `remotes/origin/` (sin distinguir mayúsculas; solo el prefijo literal, también con `*`). |
| `<p> is ignored only as a directory ('<p>/'); git sees a symlink as a file, so ignore '<p>' without the trailing slash` | Ignorada con barra final. |
| `<p> is not ignored by git in the worktree (versioned, or missing from .gitignore)` | Versionada (solo `link`; `link?` la omite) o ausente del `.gitignore` de la rama. |
| `<p> is linked but not ignored by git in the worktree (a symlink needs '<p>' in .gitignore, without a trailing slash)` | Solo `link`: el enlace ya existe, pero el `.gitignore` de la rama ya no lo ignora. No se toca el enlace ni se enlaza nada. |

Si el enlace falla después de validar (por ejemplo, por permisos), también se deshace la creación, pero sale con código `1`. Si `git worktree remove` no puede quitar el worktree al deshacer, la rama no se borra (evita dejar un worktree sobre una rama borrada) y stderr avisa `th-wt: warning: could not remove the worktree <ruta>; branch <rama> kept`; el comando sale igualmente con su código (`4` o `1`).

#### Configuración de organización

`${XDG_CONFIG_HOME:-$HOME/.config}/th-worktools/repos/<owner>.conf` lleva las reglas comunes a todos los repos de una organización, p. ej. `link? .wiki` o `link? .openspec` (ejemplo ficticio: `examples/config/repos/mi-org.conf`). `<owner>` es todo menos el último segmento de `<owner>/<repo>`: un origin anidado `grupo/sub/demo` usa `repos/grupo/sub.conf`. Mismo formato, acciones y validaciones que el del repo; se lee primero y después el del repo, y pueden existir ambos, uno o ninguno. Lo leen `new`, `checkout`, `close` y `link`; `pr` y `checkout` de `review/pr-*` nunca lo aplican. Un `th-wt: applying repo config <ruta>` por cada archivo que exista, el de la organización primero. Al combinarlos:

- **Misma ruta en ambos** (sin distinguir mayúsculas): la entrada del repo reemplaza a la de la organización y conserva su posición en `linked`, también entre tipos (`link .wiki` en la organización y `link? .wiki` en el repo da una entrada opcional).
- **Solapamiento no idéntico entre archivos** (`link docs` y `link docs/local`): sale con `4` y `<p> overlaps <q> (<otro conf>:<n>)`.
- **Existencia:** se comprueba tras combinar ambos archivos, así que el repo puede relajar un `link` de la organización a `link?`. Una `link?` omitida (ausente —no un symlink roto, que sale con `4`— o versionada en el checkout principal) se descarta al leer el `.conf`, antes del solapamiento, así que no cuenta para este (`link? .openspec` en la organización y `link .openspec/local` en un repo que versiona `.openspec/` funciona).
- **`deps-prefix`:** el del repo reemplaza al de la organización; dos en el mismo archivo siguen siendo `duplicate deps-prefix (line <n>)`.
- **`keep`:** unión de ambos.
- **Orden de `linked`:** primero las entradas de la organización y luego las del repo, en el orden de cada archivo.

Un repo no puede quitar una regla heredada (idea en [`ideas.md`](ideas.md)). Un `repos/<owner>.conf` inválido hace fallar con `4` a `new`, `checkout`, `close` y `link` en todos los repos de esa organización.

#### Instalación de dependencias

Tras crear el worktree, `th-wt` busca un lockfile en su raíz (si hay `pnpm-lock.yaml` y `package-lock.json`, gana pnpm):

| Lockfile | Comando (en `new` y `checkout`) | En `pr` |
|---|---|---|
| `pnpm-lock.yaml` | `pnpm install --frozen-lockfile` | no se ejecuta; el aviso lo sugiere para hacerlo a mano |
| `package-lock.json` | `npm ci` | no se ejecuta; el aviso lo sugiere para hacerlo a mano |
| `yarn.lock`, `bun.lock`, `bun.lockb`, `Cargo.lock`, `uv.lock`, `poetry.lock` | no se instala; avisa por stderr con el nombre del archivo (`deps: "skipped"`) | igual |
| ninguno | no se instala (`deps: "skipped"`) | igual |
| cualquiera, con `TH_INSTALL_DEPS=0` | no se instala (`deps: "skipped"`); stderr: `th-wt: dependency install disabled (TH_INSTALL_DEPS=0); dependencies not installed in <ruta>` | igual (nunca instala) |

En `checkout`, una rama `review/pr-*` sigue la columna «En `pr`».

**Prefijo (`deps-prefix <comando>` en el `.conf`):** para gestores que necesitan un wrapper (p. ej. uno que carga un token privado), el comando de la tabla se ejecuta precedido por el prefijo: `deps-prefix with-token` + `pnpm-lock.yaml` → `with-token pnpm install --frozen-lockfile`; con `package-lock.json` → `with-token npm ci`. Se ejecuta como argv, nunca con `eval`. El valor es una sola palabra, sin `/` y sin argumentos extra, y solo puede haber una línea `deps-prefix`. Se resuelve en el `PATH` con `type -P`: tiene que ser un ejecutable, no una función ni un alias de `.zshrc` (`th-wt` corre en bash no interactivo y no los ve). Se ejecuta la ruta absoluta que devuelve `type -P`, así que una función, alias o builtin homónimo nunca se usa; si el nombre solo aparece por una entrada relativa del `PATH` (`.` o vacía) no cuenta, porque el comando corre dentro del worktree y ejecutaría un archivo de la rama. Solo se aplica cuando se instala: con lockfile soportado, `TH_INSTALL_DEPS=1` y el gestor en `PATH`; con `TH_INSTALL_DEPS=0` o sin lockfile no se ejecuta nada. `pr` y `checkout` de `review/pr-*` no aplican el `.conf`, así que tampoco el prefijo.

- El gestor se ejecuta con el worktree como directorio de trabajo, con su salida redirigida a **stderr** (stdout queda para el objeto `--json`) y con stdin cerrado (`/dev/null`), así que nunca espera una respuesta.
- Si el gestor sale con error, `th-wt` conserva el worktree, avisa por stderr y sale con `0`; `deps` vale `"failed"`. El aviso es `th-wt: warning: <gestor> install failed in <ruta>; run '<comando>' there manually`, con el comando completo (con `deps-prefix`, incluye el prefijo), para repetir la instalación a mano en el worktree.
- Si hay lockfile pero `pnpm` / `npm` no está en `PATH`, avisa por stderr, no instala y sale con `0`; `deps` vale `"skipped"`.
- Si el `deps-prefix` no es un ejecutable del `PATH` (una entrada relativa como `.` o vacía no cuenta), no instala, `deps` vale `"skipped"`, sale con `0` y stderr dice `th-wt: warning: deps-prefix <p> is not an executable in PATH (shell functions and aliases do not count); dependencies not installed in <ruta>`. Si el gestor falla a través del prefijo, es igual que arriba (`"failed"`), y el comando del aviso lleva el prefijo (`run 'with-token pnpm install --frozen-lockfile' there manually`).
- Sin `--json`, el gestor escribe igualmente en stderr.
- El `prepare` del proyecto corre con la instalación. Si configura hooks (p. ej. husky escribe `core.hooksPath = .husky/_`), lo escribe en la config compartida del repo; es una ruta relativa, así que cada worktree usa sus propios hooks, y suele ser el mismo valor que ya dejó la instalación en el checkout principal.
- La instalación puede tardar minutos; quien invoque `new` o `checkout` debe usar un timeout largo. Si se corta, el worktree ya existe: instala a mano dentro de él en vez de repetir el comando.

#### Integración con codegraph

Después de las dependencias, con `TH_CODEGRAPH=auto` y `codegraph` en `PATH`, `new`, `checkout` y `pr` (y `checkout` de `review/pr-*`) ejecutan `codegraph init -y <ruta del worktree>`: `-y` lo hace no interactivo (verificado con codegraph 1.6.2). La salida va a **stderr** y stdin es `/dev/null`. Se ejecuta con `CODEGRAPH_TELEMETRY=0 CODEGRAPH_NO_UPDATE_CHECK=1` (sin telemetría ni comprobación de actualizaciones) para que el subcomando no use la red, y con `CODEGRAPH_NO_WATCH=` y `CODEGRAPH_DIR=` vacías: con `CODEGRAPH_NO_WATCH=1` en tu entorno, `init -y` instalaría hooks de sincronización de git en el `.git/hooks` compartido por el checkout principal y todos los worktrees, que el kit no debe escribir; y `CODEGRAPH_DIR` movería el índice a una carpeta que el kit no comprueba. Indexar un PR es análisis estático: no ejecuta su código.

- Éxito: `codegraph: true`.
- `codegraph` no instalado o `TH_CODEGRAPH=off`: `codegraph: false`, sin mensaje.
- `.codegraph` ya existe en el worktree como symlink (p. ej. `link .codegraph` del `.conf`) o con algo más que un `.gitignore` que sea un archivo regular (p. ej. un PR que versiona su propio `.codegraph/codegraph.db`, o un `.gitignore` que es un symlink): no se ejecuta `init`, `codegraph: false`, sale con `0` y stderr avisa `th-wt: warning: .codegraph already exists in <ruta>; not indexed`. Un índice aportado por un PR nunca se usa. Un `.codegraph/` con solo un `.gitignore` regular versionado se indexa con normalidad.
- `init` falla: se conserva el worktree, sale con `0`, `codegraph: false` y stderr avisa `th-wt: warning: codegraph init failed in <ruta>; run 'codegraph init -y' there manually`.
- En un repo grande `init` puede tardar minutos: quien invoque `new`, `checkout` o `pr` debe usar un timeout largo. Si se corta, el worktree ya existe: ejecuta `codegraph init -y` a mano dentro de él.
- `list` y `close` ignoran lo que genera codegraph (el directorio `.codegraph/` sin seguimiento y sus archivos ignorados) al calcular `dirty` y `ignored`, así que un worktree indexado sale limpio. Si el repo versiona archivos bajo `.codegraph/`, los cambios en ellos sí cuentan como `dirty`. `th-wt` no toca el `.gitignore` propio de codegraph (`.codegraph/.gitignore`): un `git status` manual muestra `?? .codegraph/` salvo que agregues `.codegraph/` a tu gitignore global (`git config --global core.excludesFile`).
- `close --yes` borra el índice (ver `close`, punto 5). `new`, `checkout` y `link` no reindexan worktrees existentes; solo `pr --yes` al actualizar un worktree de PR ejecuta `codegraph sync <ruta del worktree>` (con las mismas variables de entorno, stdin y salida a stderr que `init`, progreso `th-wt: syncing codegraph index`; si falla, solo avisa y sale `0` con `codegraph: false`), siempre que `.codegraph` sea un directorio real (no symlink) con un `codegraph.db` y git versione dentro, como mucho, un `.gitignore` regular. En cualquier otro caso aplica las reglas de la creación: `init` si no hay `.codegraph` o solo tiene un `.gitignore` regular, y si no, el aviso `already exists; not indexed`. En dry-run o sin cambios de head no se ejecuta `codegraph`.

### `pr --json`

El objeto de `new --json` más `pr`, `updated` y `dry_run`:

| Campo | Tipo | Descripción |
|---|---|---|
| `path` | `string` | `~/.worktrees/<owner>/<repo>/pr-reviews/pr-<n>/code`. |
| `branch` | `string` | `review/pr-<n>`. |
| `repo` | `string` | `<owner>/<repo>` derivado de `origin`. |
| `linked` | `string[]` | Siempre `[]`: `pr` no aplica el `.conf`. |
| `deps` | `string` | Igual que en `new --json` (en `pr`, siempre `"skipped"`). |
| `codegraph` | `boolean` | `true` si indexó (`init`) o sincronizó (`sync`); `false` en dry-run, si el head no cambió, o si no aplicó/falló. |
| `pr` | `object` | `{number, title, head, base}`: número, título, rama del PR (`head`) y su base. |
| `updated` | `object \| null` | `{from, to, forced}` en modo actualización (SHAs completos de `from` y `to`, `forced: true` si hubo force push; con el head sin cambios, `from == to` y `forced: false`). `null` al crear el worktree. |
| `dry_run` | `boolean` | `true` en dry-run de actualización (sin `--yes`); `false` al crear o con `--yes`. |

### `list --json` y `list --remote --json`

Devuelven un objeto con `repo` (`string`) y `worktrees` (`array` de objetos; `[]` si no hay worktrees bajo la raíz).

| Campo en `worktrees[]` | Tipo | Descripción |
|---|---|---|
| `path` | `string` | Ruta absoluta del worktree. |
| `branch` | `string \| null` | Nombre de la rama local, o `null` si el `HEAD` está desacoplado. |
| `dirty` | `boolean \| null` | `true` si hay cambios en archivos seguidos o archivos sin seguimiento; `false` si está limpio (los ignorados no cuentan); `null` si no se pudo leer. |
| `merged` | `boolean \| null` | `true` si la rama (o `HEAD`) es ancestro de `refs/remotes/origin/<default>` (una rama o tag local `origin/<default>` no influye); `false` si no lo es; `null` si no se pudo determinar. |
| `missing` | `boolean` | `true` si el directorio del worktree ya no existe en disco; `false` si existe. |
| `locked` | `boolean` | `true` si el worktree está bloqueado con `git worktree lock`; `false` si no. |
| `pr` | `object \| null` | **Solo presente con `--remote`.** Objeto `{number, state, base, ahead}` del PR más reciente del mismo repo para esa rama, o `null`. |

Campos dentro de `pr` (cuando no es `null`):

| Campo en `pr` | Tipo | Descripción |
|---|---|---|
| `number` | `number` | Número del PR en GitHub. |
| `state` | `string` | Estado del PR: `"OPEN"`, `"CLOSED"` o `"MERGED"`. |
| `base` | `string` | Rama base del PR (`baseRefName`, p. ej. `"main"` o `"release/1.0"`). |
| `ahead` | `boolean \| null` | `false` si el commit local es ancestro del último commit del PR (`headRefOid`); `true` si hay commits locales posteriores al PR; `null` si el commit del PR no está en local o no vino en la respuesta. |

**Ejemplo de `list --json` (sin `--remote`):**

```json
{
  "repo": "acme/demo",
  "worktrees": [
    {
      "path": "/Users/alice/.worktrees/acme/demo/feature-login",
      "branch": "feature/login",
      "dirty": false,
      "merged": false,
      "missing": false,
      "locked": false
    }
  ]
}
```

**Ejemplo de `list --remote --json`:**

```json
{
  "repo": "acme/demo",
  "worktrees": [
    {
      "path": "/Users/alice/.worktrees/acme/demo/feature-login",
      "branch": "feature/login",
      "dirty": false,
      "merged": false,
      "missing": false,
      "locked": false,
      "pr": {
        "number": 42,
        "state": "MERGED",
        "base": "main",
        "ahead": false
      }
    }
  ]
}
```

### `close --json` y `close --remote --json`

Devuelven el mismo esquema en dry-run (sin `--yes`) y al ejecutar (con `--yes`):

| Campo | Tipo | Descripción |
|---|---|---|
| `path` | `string` | Ruta absoluta del worktree. |
| `branch` | `string \| null` | Nombre de la rama, o `null` si el `HEAD` está desacoplado. |
| `merged` | `boolean \| null` | Igual que en `list`. |
| `dirty` | `boolean \| null` | Igual que en `list`. |
| `missing` | `boolean` | Igual que en `list`. |
| `locked` | `boolean` | Igual que en `list` (si es `true`, `delete.worktree` es `false` incluso con `--force`). |
| `ignored` | `string[] \| null` | Nombres de archivos y directorios ignorados por git en el worktree (directorios colapsados con `/` final; sin symlinks ni directorios que solo los contienen); `[]` si no hay ninguno o si `missing` es `true`; `null` si falló `git status`. |
| `unpushed` | `number` | Cantidad de commits de la rama que no están en ninguna ref `refs/remotes/origin/*`; con `HEAD` desacoplado, commits alcanzables solo desde ese `HEAD` (ni en ramas locales ni en `origin/*`). |
| `delete.worktree` | `boolean` | `true` si el worktree se borra (o se puede borrar); `false` si está bloqueado en el dry-run. |
| `delete.branch` | `boolean` | `true` si la rama se borra (o se borraría); `false` si se conserva o si el `HEAD` está desacoplado. |
| `pr` | `object \| null` | **Solo presente con `--remote`** (y con rama; `--remote` no aplica si el `HEAD` está desacoplado). Mismo formato `{number, state, base, ahead}` que en `list --remote`, o `null`. |

**Ejemplo de `close --json` (sin `--remote`):**

```json
{
  "path": "/Users/alice/.worktrees/acme/demo/feature-login",
  "branch": "feature/login",
  "merged": true,
  "dirty": false,
  "missing": false,
  "locked": false,
  "ignored": [
    ".env",
    "build/"
  ],
  "unpushed": 0,
  "delete": {
    "worktree": true,
    "branch": true
  }
}
```

**Ejemplo de `close --remote --json`:**

```json
{
  "path": "/Users/alice/.worktrees/acme/demo/feature-login",
  "branch": "feature/login",
  "merged": false,
  "dirty": false,
  "missing": false,
  "locked": false,
  "ignored": [],
  "unpushed": 2,
  "delete": {
    "worktree": true,
    "branch": true
  },
  "pr": {
    "number": 42,
    "state": "MERGED",
    "base": "main",
    "ahead": false
  }
}
```

**Ejemplo con `HEAD` desacoplado** (sin `pr`; `branch: null`, `delete.branch: false`, `unpushed` = commits solo en ese `HEAD`):

```json
{
  "path": "/Users/alice/.worktrees/acme/demo/feature-login",
  "branch": null,
  "merged": false,
  "dirty": false,
  "missing": false,
  "locked": false,
  "ignored": [],
  "unpushed": 0,
  "delete": {
    "worktree": true,
    "branch": false
  }
}
```

**En un worktree de PR** (`pr-reviews/pr-<n>/code`), `unpushed` no aparece y se añaden:

| Campo | Tipo | Descripción |
|---|---|---|
| `after_pr` | `integer \| null` | Commits tuyos posteriores al PR (desde la creación de la rama) que no están en ninguna rama de `origin`. `null` = no se pudo saber (sin reflog, o expiró la entrada de creación); bloquea sin `--force`. |
| `kept` | `string[]` | Nombres de los archivos de `pr-reviews/pr-<n>/` que se conservan (por ejemplo `["report.md"]`). |

`delete.branch` es `true` si el worktree se puede borrar y `after_pr` es `0`; con `--force` y `after_pr` distinto de `0` (o `null`) es `false`.

### `link --json`

Un subconjunto de `new --json`:

| Campo | Tipo | Descripción |
|---|---|---|
| `path` | `string` | Ruta absoluta del worktree de `<branch>`. |
| `branch` | `string` | Nombre real de la rama en git. |
| `repo` | `string` | `<owner>/<repo>` derivado de `origin`. |
| `linked` | `string[]` | Solo los enlaces que creó esta ejecución, en el orden de los `.conf` (organización primero); `[]` si no faltaba ninguno o si no hay `.conf`. Los ya enlazados no aparecen. |

```json
{
  "path": "/Users/alice/.worktrees/acme/demo/feature-login",
  "branch": "feature/login",
  "repo": "acme/demo",
  "linked": ["docs/local"]
}
```

### Significado de cada `null` y de `missing`

- **`branch: null`** (en `list` y en `close` por ruta): el worktree tiene el `HEAD` desacoplado (`detached`), por ejemplo tras hacer checkout de un commit o durante un `git rebase` / `git bisect`. En `close`, no hay rama que borrar (`delete.branch: false`) y `unpushed` cuenta los commits alcanzables solo desde ese `HEAD`.
- **`dirty: null`**: no se pudo determinar si el árbol de trabajo está limpio, ya sea porque el directorio no existe (`missing: true`) o porque `git status` falló en ese directorio (por ejemplo, un archivo `.git` dañado). No equivale a limpio: si `missing` es `false`, `dirty: null` bloquea `close --yes` salvo que se use `--force`.
- **`merged: null`**: no se pudo comprobar la contención contra la rama por defecto de `origin`. Ocurre cuando sin `--remote` falta `refs/remotes/origin/HEAD` o apunta a una ref remota inexistente (se corrige con `git remote set-head origin -a`), o cuando la rama es huérfana y no tiene commits. Con `merged: null` (y sin PR mergeado que cubra la rama vía `--remote`), `close` conserva la rama (`delete.branch: false`).
- **`pr: null`** (con `--remote`):
  - Si `merged` es `true` (o `branch` es `null` en `list`): **no se consultó el PR** para esa fila porque la rama ya está contenida en `origin/<default>` (en la salida de texto de `close --remote` se muestra `not checked (already contained in <default>)`).
  - Si `merged` es `false` o `null`: la rama no tiene PR en el mismo repositorio (los PRs desde forks se ignoran), o su PR quedó fuera del límite consultado (`TH_PR_LIMIT` más recientes del repo en `list --remote`, 500 por defecto, `1000` de esa rama en `close --remote`).
- **`pr.ahead: null`** (con `--remote`): existe un PR para la rama, pero no se pudo comprobar si `HEAD` es ancestro de `headRefOid` porque ese commit no está descargado en el repositorio local (por ejemplo, si se actualizó la rama desde GitHub antes del merge) o porque `gh` no devolvió `headRefOid`. Con `ahead: null`, un PR `MERGED` no desbloquea commits sin push ni autoriza borrar la rama en `close --remote`.
- **`after_pr: null`** (en `close` de un worktree de PR): no se pudo contar los commits propios porque la rama no tiene reflog o su primera entrada ya no es la de creación. Bloquea `close --yes` salvo con `--force`.
- **`ignored: null`** (en `close`): el directorio del worktree existe (`missing: false`), pero `git status --ignored` falló y no se pudo obtener la lista de archivos ignorados. Cuando `missing` es `true`, `ignored` vale `[]`, no `null`.
- **`missing`** (`true` / `false`): vale `true` cuando el directorio del worktree bajo `~/.worktrees/<owner>/<repo>/` fue eliminado del disco pero sigue registrado en git. Cuando `missing` es `true`, `dirty` vale `null` e `ignored` vale `[]`; `close --yes` no bloquea por `dirty: null` y limpia el registro del worktree en git (y borra la rama si corresponde).
