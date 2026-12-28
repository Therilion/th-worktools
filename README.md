# th-worktools

Kit personal de skills y scripts para agentes de código, compatible con **Claude Code** y **Antigravity CLI**. Sigue el estándar Agent Skills (`SKILL.md`) y funciona en macOS y Linux.

## Principios

- **No escribe en tus repos.** Todo vive en el kit, en `~/.config/th-worktools/` o en `~/.worktrees/`.
- **Dry-run por defecto.** Las acciones con efectos secundarios solo muestran el plan; `--yes` las ejecuta.
- **Herramientas externas opcionales.** Se usan si están instaladas y se omiten si no.
- **Secretos protegidos.** Los archivos `.env*` solo se tocan si lo configuras, y los scripts nunca imprimen su contenido.

## Instalación en tres pasos

1. Instala las dependencias de [Requisitos](#requisitos): `git`, `jq` y bash 3.2 o superior; `gh` solo para las funciones de GitHub.
2. Clona el repo y ejecuta `install.sh` desde la raíz del clon:

   ```sh
   git clone https://github.com/Therilion/th-worktools.git
   cd th-worktools
   ./install.sh --link-here --yes
   ```

3. Ejecuta `./verify.sh`. Sale con `0` si todo está bien. Después, en Claude Code o Antigravity CLI, escribe `/th-worktree list` desde un repo git con remote `origin` (fuera de un repo o sin `origin`, `th-wt` sale con `4`): funciona sin más configuración. Sin los [permisos sugeridos](#permisos-sugeridos), que son opcionales, el agente te pide confirmación antes de ejecutarlo.

Detalle del paso 2 (`install.sh`):

- Ejecútalo desde la raíz del clon principal, no desde un worktree (al cerrarlo, el enlace quedaría colgando).
- Sin `--yes` solo muestra el plan; con `--yes` lo aplica:

  ```sh
  ./install.sh --link-here        # muestra el plan, no cambia nada
  ./install.sh --link-here --yes  # lo aplica
  ```

- Enlaza `~/.local/share/th-worktools` (la ruta fija que usa el `SKILL.md`) al clon, cada `skills/th-*/` en los agentes y `th-wt`, `th-ctx` y `th-review` en `~/.local/bin/`.
- Por defecto instala en los agentes cuyo binario está en el `PATH`: `claude` (`~/.claude/skills/`) y `agy` (`~/.gemini/config/skills/`). `--agents claude` (o `claude,agy`) elige cuáles.
- Nunca toca una ruta que no sea del kit: la deja, instala el resto y sale con `4`. Repetirlo es seguro: lo que ya está bien sale como `ok`.
- Usar `th-wt`, `th-ctx` o `th-review` desde la terminal exige que `~/.local/bin` esté en el `PATH`.

Detalle del paso 3 (`verify.sh`):

- Úsalo con el mismo `--agents`, si lo usaste en `install.sh`, para comprobar que cada agente ve los skills.
- Solo lee. Sale con `0` si todo está bien, con `2` si el uso es incorrecto o el agente no está soportado, con `3` si falta en el `PATH` `git`, `jq` o un agente de `--agents`, y con `4` si algo está roto.

## Desinstalar

1. **Antes de desinstalar**, cierra los worktrees que no quieras conservar mientras `th-wt` sigue enlazado:

   ```sh
   th-wt close <rama|ruta> --yes
   ```

2. Desde la raíz del clon (o de cualquier otro clon si borraste o moviste el original), simula primero y confirma después:

   ```sh
   ./uninstall.sh        # muestra qué enlaces quitaría, no cambia nada
   ./uninstall.sh --yes  # los quita
   ```

   Quita los enlaces del kit de `~/.claude/skills/`, `~/.gemini/config/skills/`, `~/.local/bin/` y `~/.local/share/th-worktools` (solo si es un enlace), aunque el agente ya no esté en el `PATH`. No toca archivos, carpetas ni enlaces ajenos, ni carpetas vacías. Si ya no queda nada que quitar, dice `nothing to remove` y sale con `0`.

3. `uninstall.sh` deja intacto el resto; bórralo a mano solo si no lo necesitas:

   - **Clon:** la carpeta del repo donde clonaste `th-worktools` (si `~/.local/share/th-worktools` era una carpeta real, se conserva).
   - **Configuración:** `${XDG_CONFIG_HOME:-$HOME/.config}/th-worktools`.
   - **Worktrees:** `${TH_WORKTREES_ROOT:-$HOME/.worktrees}` (o la raíz definida en `config`). **Revisa antes que no quede trabajo sin commitear o sin subir**; puede contener cambios locales y revisiones de PR.
   - **Permisos sugeridos (si los copiaste):** quita sus entradas de `~/.claude/settings.json` y `~/.gemini/antigravity-cli/settings.json`.

## Versiones

Cada versión tiene su tag, su release en [GitHub](https://github.com/Therilion/th-worktools/releases) y su entrada en [`CHANGELOG.md`](CHANGELOG.md), generados con release-please a partir de los commits. Para instalar una versión concreta, en el paso 2 añade `--branch vX.Y.Z` al `git clone` (con la versión de la lista de releases) y sigue igual el resto de los pasos 2 y 3:

```sh
git clone --branch vX.Y.Z https://github.com/Therilion/th-worktools.git
```

SemVer 0.x con un solo versionado para todo el kit. Antes de 1.0, `feat` y `fix` suben el patch y un breaking change sube el minor.

## Requisitos

Versiones probadas en macOS (Darwin 25); CI corre en macOS y Ubuntu. Instálalas con el gestor de paquetes de tu sistema.

| Grupo                                        | Herramienta | Versión probada         |
| -------------------------------------------- | ----------- | ----------------------- |
| Requerida                                    | `git`       | 2.50.1                  |
| Requerida                                    | `jq`        | 1.7.1                   |
| Requerida                                    | bash        | 3.2.57 (3.2 o superior) |
| Para las funciones de GitHub                 | `gh`        | 2.103.3                 |
| Opcional (indexa los worktrees nuevos)       | `codegraph` | 1.6.2                   |
| Opcional para `th-pr-review` (el agente lee el ticket) | `jira` (jira-cli) | —            |

Agentes (al menos uno): Claude Code 2.1.311 y Antigravity CLI (`agy`) 1.5.3.

## Permisos sugeridos

Opcionales. `install.sh` no los escribe: cópialos tú en la configuración de cada agente, **fusionados** con lo que el archivo ya tenga (no lo reemplaces). Hacen que `list` corra sin pedir permiso, que `close … --yes` lo pida siempre (en agy, mientras no añadas un `allow` que cubra `th-wt` por el PATH; ver las notas) y, en Claude Code, que leer un `.env*` quede bloqueado.

**Claude Code** (`~/.claude/settings.json`):

```json
{
  "permissions": {
    "allow": ["Bash(*/.local/share/th-worktools/skills/th-worktree/scripts/th-wt list*)"],
    "ask": ["Bash(*th-wt close*--yes*)"],
    "deny": ["Read(**/.env*)"]
  }
}
```

**Antigravity CLI** (`~/.gemini/antigravity-cli/settings.json`):

```json
{
  "permissions": {
    "allow": ["command(regex:\"\\$HOME/\\.local/share/th-worktools/skills/th-worktree/scripts/th-wt\" list( --(json|remote))*)"],
    "ask": ["command(regex:.*th-wt\"? close .*--yes.*)"]
  }
}
```

- Claude Code: el `allow` lleva un `*` inicial, así que un comando que contenga la ruta del kit como argumento (p. ej. `rm -rf ~ …/.local/share/th-worktools/skills/th-worktree/scripts/th-wt list`) coincide con el `allow` y podría pasar sin pedir permiso. Si no aceptas ese riesgo, no añadas el `allow` de Claude Code.
- agy: un `allow` que cubra `th-wt` por el PATH (p. ej. `command(regex:.*th-wt.*)`) gana al `ask` en `th-wt close … --yes`: no añadas uno.
- El `deny` de Claude Code solo cubre la herramienta de lectura de archivos, no un `cat .env` por la shell.
- Detalle y pruebas en [`docs/plan-v0.1.md`](docs/plan-v0.1.md) §13.

## `th-worktree`

Crea, abre, lista y cierra git worktrees en `~/.worktrees/<owner>/<repo>/<rama>`, para trabajar en paralelo sin tocar el checkout principal.

| Subcomando | Qué hace |
| --- | --- |
| `new <branch> [--base <branch>] [--json]` | Worktree con una rama nueva |
| `checkout <branch> [--remote] [--json]` | Worktree de una rama existente, local o de `origin` (`--remote` la trae) |
| `pr <n> [--yes] [--json]` | Worktree de un PR de GitHub (también de un fork) en `pr-reviews/pr-<n>/code`, en la rama `review/pr-<n>`; si ya está abierto, muestra o aplica (`--yes`) su actualización al head nuevo |
| `list [--remote] [--json]` | Worktrees del repo actual, con su estado (`--remote` consulta `origin` y los PRs de GitHub) |
| `close <branch\|path> [--remote] [--yes] [--force] [--json]` | Cierra el worktree por rama o por ruta (también con `HEAD` desacoplado); requiere `--yes`. Para un PR: `close review/pr-<n>` |
| `link <branch> [--json]` | Re-aplica el `.conf` a un worktree ya abierto: crea los enlaces que faltan |

`new` y `checkout` enlazan los archivos ignorados que declares en `~/.config/th-worktools/repos/<owner>.conf` (toda la organización) y `repos/<owner>/<repo>.conf` (p. ej. `link .wiki`, `link .env` o `keep develop`; ver [`examples/config/repos/`](examples/config/repos/)) e instalan las dependencias según el lockfile (pnpm o npm). `pr` nunca enlaza ni instala: el código del PR es de un tercero. Si `codegraph` está instalado, los tres indexan el worktree y `close --yes` borra el índice; agrega `.codegraph/` a tu gitignore global para que no salga en `git status`.

La raíz de worktrees y otros ajustes se configuran con variables de entorno o con `~/.config/th-worktools/config` (ver [`examples/config/config`](examples/config/config)).

Se usa desde Claude Code o Antigravity CLI con `/th-worktree` (el skill no se activa solo) o desde la terminal con `th-wt <subcomando>` (`th-wt --help` muestra el uso).

La referencia completa (formato del `.conf`, configuración, codegraph, red, códigos de salida y `--json`) está en [`docs/th-worktree.md`](docs/th-worktree.md).

## `th-repo-context`

Genera al vuelo un índice de la documentación Markdown del repo (`*.md` y `*.mdx`, incluida la `.wiki` enlazada por `th-worktree`) con título, resumen, líneas y tamaño aproximado en tokens, para que el agente abra solo lo relevante al empezar una tarea.

| Subcomando | Qué hace |
| --- | --- |
| `index [--path <dir>] [--budget <tokens>] [--changed [--base <rama>] [--ticket <clave>]] [--json]` | Lista la documentación del repo o de un subdirectorio, ordenada por ruta; si supera el presupuesto, agrupa por directorio (sin `--changed`) |

Con `--changed` (y `--base <rama>` y `--ticket <clave>` opcionales), lista solo los documentos modificados en la rama, asociados al ticket (en el historial git de la documentación o en su contenido) o que mencionan archivos cambiados frente a la base local, ordenados por relevancia.

Es de solo lectura y no usa la red: no escribe nada en el repo ni en caché, poda directorios como `.git`, `node_modules`, `dist` o `.cursor` y nunca indexa archivos `.env*`. Puedes excluir más carpetas en todos tus repos con líneas `exclude <dir>` en `~/.config/th-worktools/ctx.conf` y declarar documentación que vive fuera del repo (p. ej. una wiki clonada aparte) con líneas `docs <owner>/<repo> <dir>`, que se indexan también en un worktree de PR (ejemplo en [`examples/config/ctx.conf`](examples/config/ctx.conf)). Se usa desde Claude Code o Antigravity CLI (`/th-repo-context`, sin `disable-model-invocation` para que el modelo pueda invocarlo solo) o desde la terminal con `th-ctx index`.

La referencia completa (extracción, salida `--json` y códigos de salida) está en [`docs/th-repo-context.md`](docs/th-repo-context.md).

## `th-pr-review`

Revisa un PR de GitHub abierto con `th-wt pr`: genera un informe local (`report.md`) y una review editable con comentarios en línea (`comments.md`), valida que las líneas pertenezcan al diff y publica una sola review en GitHub tras revisar tus ediciones.

| Subcomando | Qué hace |
| --- | --- |
| `start [--base <rama>] [--json]` | Abre la revisión actual o versiona la anterior (`report.v<K>.md`, `comments.v<K>.md`) en `state.json` cuando cambia el PR, la base o ya se publicó (sin red) |
| `draft [--base <rama>] [--json]` | Valida `comments.md` contra el diff local, avisa por longitud, actualiza `state.json` y guarda `comments.draft.md` (sin red) |
| `publish [--pending] [--yes] [--json]` | Compara `comments.md` con `comments.draft.md`, consulta el PR y muestra el plan o publica la review (`--pending` la deja como borrador en GitHub) |
| `test [--base <rama>] [--script <nombre> \| --projects <p,…>] [--timeout <s>] [--yes] [--json]` | Instala dependencias si cambiaron y ejecuta los tests de un PR del propio repo (rechaza forks; en monorepos Nx, `nx affected -t typecheck,lint,test`), con la salida en `tests.log` y un resumen corto |
| `mutate [--base <rama>] [--timeout <s>] [--yes] [--json]` | Instala dependencias si cambiaron y ejecuta StrykerJS solo sobre las líneas cambiadas de un PR del propio repo (rechaza forks), con el informe en `mutation.json` y el score y los supervivientes como resumen |
| `restore [--yes] [--json]` | Lista los cambios locales en `code/` o restaura el worktree al commit del PR (conservando lo ignorado y `.codegraph/`), pensado tras mutaciones manuales |

Todo vive junto al worktree del PR en `~/.worktrees/<owner>/<repo>/pr-reviews/pr-<n>/`, sin escribir nada en el repositorio: `report.md` es solo para ti y nunca se publica. `publish`, `test`, `mutate` y `restore` son dry-run por defecto (`--yes` para ejecutar) y `state.json` evita publicar dos veces la misma revisión. `test` y `mutate` cortan la instalación y la ejecución a los 540 s (`--timeout <s>`; `0` = sin límite), y pueden anteponer un comando a la instalación por organización (p. ej. para inyectar el token de un registro privado) con `~/.config/th-worktools/review.conf`. En ese mismo archivo, una línea `test <owner>/<repo> <comando>` declara el comando de tests de un repo sin `pnpm-lock.yaml` ni `package-lock.json` (ver [`examples/config/review.conf`](examples/config/review.conf)). Se usa desde Claude Code o Antigravity CLI (`/th-pr-review`, con `disable-model-invocation: true`) o desde la terminal con `th-review`.

La referencia completa (formato de `comments.md`, `state.json`, salida `--json` y códigos de salida) está en [`docs/th-pr-review.md`](docs/th-pr-review.md).

## Hoja de ruta

| Versión | Contenido                                                                 |
| ------- | ------------------------------------------------------------------------- |
| v0.1    | `th-worktree`, instalación y CI                                           |
| v0.2    | `th-repo-context`: índice de la documentación del repo, generado al vuelo |
| v0.3    | `th-pr-review`: revisión de PRs con mutation testing limitado al diff     |

Los principios y convenciones del proyecto están en [`docs/constitucion.md`](docs/constitucion.md). El detalle de las decisiones de cada versión está en [`docs/plan-v0.1.md`](docs/plan-v0.1.md), [`docs/plan-v0.2.md`](docs/plan-v0.2.md), [`docs/plan-v0.3.md`](docs/plan-v0.3.md), [`docs/plan-v0.3.1.md`](docs/plan-v0.3.1.md), [`docs/plan-v0.3.2.md`](docs/plan-v0.3.2.md), [`docs/plan-v0.3.3.md`](docs/plan-v0.3.3.md), [`docs/plan-v0.3.4.md`](docs/plan-v0.3.4.md) y [`docs/plan-v0.3.5.md`](docs/plan-v0.3.5.md); la guía de desarrollo y tests en [`docs/desarrollo.md`](docs/desarrollo.md). Las ideas que quedan fuera de cada versión están en [`docs/ideas.md`](docs/ideas.md).
