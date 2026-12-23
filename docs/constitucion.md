# th-worktools — Constitución

> Reglas permanentes del proyecto: principios, convenciones de skills y scripts, compatibilidad, configuración, seguridad y cómo se versiona. Si algo cambia, se actualiza aquí primero.
> Los planes de cada versión (`docs/plan-v*.md`) guardan las decisiones de esa versión y por qué se tomaron; `docs/<skill>.md` es la referencia del comportamiento actual.

**Versión en curso:** v0.3.4, plan en [`plan-v0.3.4.md`](plan-v0.3.4.md).

---

## 1. Qué es

Kit personal y **público** de skills y scripts para agentes de código, compatible con **Claude Code** y **Antigravity CLI**, usado tanto en repos personales como del trabajo. También funciona como pieza de portafolio.

**Principios**

- **Estándar Agent Skills** (`SKILL.md`). Las extensiones propias de un agente se usan solo si el skill sigue funcionando cuando el otro agente las ignora.
- **Nada se escribe en los repos donde se usa el kit.** Todo vive en el kit, en `~/.config/th-worktools/` o en `~/.worktrees/`.
- **Herramientas externas opcionales:** se usan si están instaladas y se omiten si no.
- **Efectos secundarios:** dry-run por defecto; `--yes` para ejecutar.
- **Alcance chico:** cada versión cierra con un DoD. Las ideas nuevas se anotan; no se implementan fuera de su versión.

---

## 2. Decisiones generales

| Tema | Decisión |
|---|---|
| Nombre | `th-worktools`; todos los skills usan el prefijo `th-` |
| Agentes | Claude Code y Antigravity CLI. Codex y Pi quedan fuera de alcance |
| Ubicación del kit | `~/.local/share/th-worktools` (ruta fija; puede ser un symlink al clon de desarrollo) |
| Raíz de worktrees | `~/.worktrees` (configurable con `TH_WORKTREES_ROOT`) |
| Layout de worktrees | `<root>/<owner>/<repo>/<rama-normalizada>` y PRs en `<root>/<owner>/<repo>/pr-reviews/pr-<n>/code` |
| Lenguaje de scripts | bash compatible con 3.2. TypeScript solo si un script se vuelve inmanejable |
| Dependencias requeridas | `git`, `jq`; `gh` solo para funciones de GitHub |
| Dependencias opcionales | `codegraph` |
| Plataforma de código | GitHub (`gh`). GitLab queda fuera de la v0.1 |
| Indexador de código | codegraph (opcional). Serena y graphify descartados por ahora |
| Distribución | `install.sh` propio con symlinks (no `npx skills`) |
| Visibilidad | Repo público: ningún dato del trabajo entra al repo |

### Por qué la ubicación del kit es fija

Tres cosas dependen de esa ruta. Si se mueve, se rompen todas:

1. Los symlinks desde `~/.claude/skills/` y la ruta global de Antigravity.
2. La ruta fija en cada `SKILL.md`: `"$HOME/.local/share/th-worktools/skills/<skill>/scripts/…"`. En los dos agentes, esa ruta es la única forma de encontrar los scripts.
3. Los enlaces en `~/.local/bin/` para usar los scripts desde la terminal.

El clon de desarrollo puede vivir donde sea; la ruta fija apunta a él:

```bash
ln -s ~/dev/th-worktools ~/.local/share/th-worktools
```

---

## 3. Convenciones de skills

**Los skills no comparten archivos entre sí**, porque el estándar no lo contempla. Si dos skills necesitan la misma lógica, se duplica (si es poca) o se compone por instrucciones: "usa el skill th-…".

- `name` igual al nombre de la carpeta: prefijo `th-`, minúsculas y guiones.
- `description`: qué hace y cuándo usarlo. Si el skill tiene efectos secundarios, agregar: *"Úsalo solo cuando el usuario lo pida explícitamente."*
- `disable-model-invocation: true` en los skills con efectos secundarios. Claude Code y Antigravity (agy 1.5.3) lo respetan: el modelo no ve el skill y solo se invoca con `/<name>`. La descripción también es restrictiva, por si un agente lo ignora.
- `SKILL.md` de menos de 500 líneas; el detalle va a `references/`.
- El cuerpo no nombra herramientas de un agente específico: "lee el archivo", no "usa Read".
- **Rutas a scripts, siempre con la ruta fija, sin llaves:**
  ```
  "$HOME/.local/share/th-worktools/skills/th-worktree/scripts/th-wt"
  ```
  Nunca `scripts/th-wt` a secas: el agente ejecuta desde el repo del usuario, no desde la carpeta del skill (fue el bug de `ce-worktree` en compound-engineering). Nunca `${…}`: Claude Code pide permiso siempre ante un comando con variables entre llaves, sea cual sea la regla (#13), y eso rompe los permisos sugeridos (§13 de [`plan-v0.1.md`](plan-v0.1.md)). `tests/lint-skills.sh` lo verifica.
- Acciones de un mismo dominio = **subcomandos como argumentos**, no un skill por acción (ver §8).

---

## 4. Convenciones de scripts

- Shebang `#!/usr/bin/env bash` y `set -euo pipefail`.
- **Sin prompts interactivos** (`read`): los agentes ejecutan sin TTY y el script quedaría colgado.
- **Efectos secundarios:** sin `--yes` solo se muestra el plan (dry-run); con `--yes` se ejecuta.
- **Salida:** mensajes para personas a stderr (excepción: `--help`/`-h` y, sin `--json`, las filas de `list` van a stdout para poder filtrarlas con `grep`; sus avisos siguen en stderr). `new`, `checkout` y `pr` escriben siempre (con o sin `--json`) una línea de progreso `th-wt: …` por stderr antes de cada fase lenta (fetch, creación del worktree, `.conf`, instalación de dependencias, codegraph) y, sin `--json`, un resumen con etiquetas alineadas por stderr al terminar bien (§11 de [`plan-v0.1.md`](plan-v0.1.md), paso 9). Con `--json`, un único objeto JSON a stdout, generado con `jq` (`-n` o `-s`), nunca a mano.
- **Códigos de salida:** `0` OK · `1` error · `2` uso incorrecto · `3` dependencia faltante · `4` precondición no cumplida (cambios sin commitear, destino existente, `origin` o GitHub inaccesibles, etc.).
- `--help` en cada entrypoint.
- **Nunca imprimir el contenido** de archivos de entorno o configuración sensible; solo nombres de archivo.
- **Resolver la propia ubicación siguiendo symlinks**, porque el script puede invocarse desde `~/.local/bin`:

```bash
src="${BASH_SOURCE[0]}"
case "$src" in */*) ;; *) src="./$src" ;; esac
while [ -L "$src" ]; do
  dir="$(cd -P "${src%/*}" && pwd)"
  src="$(readlink "$src")"
  case "$src" in /*) ;; *) src="$dir/$src" ;; esac
done
SCRIPT_DIR="$(cd -P "${src%/*}" && pwd)"
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$SCRIPT_DIR/lib.sh"
```

---

## 5. Compatibilidad macOS + Linux

### Bash 3.2

El objetivo es el bash de macOS (`/bin/bash`, 3.2). No basta con exigir el de Homebrew: los agentes no siempre heredan tu `PATH` completo, y `#!/usr/bin/env bash` puede resolver al bash del sistema.

**No usar:**

- `declare -A` (arrays asociativos), `mapfile` / `readarray`
- `local -n`, `[[ -v var ]]`, `wait -n`, `coproc`, `|&`
- `${var,,}` / `${var^^}` (usar `tr '[:upper:]' '[:lower:]'`)

**Trampas:**

- Array vacío con `set -u` falla en bash < 4.4 → usar `${arr[@]+"${arr[@]}"}`.
- `local x=$(cmd)` oculta el código de salida de `cmd` → declararla y asignarla en dos líneas (`local x; x=$(cmd)`).
- `case … esac` dentro de `$( … )` falla en 3.2 (parsea mal el `)` de los patrones) → moverlo a una función.
- El entrypoint `th-wt` usa solo builtins antes de la comprobación de dependencias (`${src%/*}`, no `dirname`), porque los tests lo ejecutan con un `PATH` mínimo sin `dirname`.

### GNU (Linux) vs BSD (macOS)

| Evitar | Usar |
|---|---|
| `sed -i` (cambia la sintaxis) | escribir a un temporal y luego `mv` |
| `sed -r` | `sed -E` |
| `readlink -f`, `realpath` | `cd -P "$dir" && pwd` |
| `date -d` / `date -v` | evitar aritmética de fechas; `date +%s` está bien |
| `stat -c` / `stat -f` | evitar `stat` |
| `grep -P` | `grep -E` |
| `find -printf`, `xargs -r`, `sort -V` | bucles `while IFS= read -r` |
| `mktemp -t prefijo` | `mktemp -d "${TMPDIR:-/tmp}/th.XXXXXX"` |
| `wc -l` sin más | `wc -l \| tr -d ' '` (macOS agrega espacios) |

Funcionan igual en ambos: `find -L`, `find -maxdepth`, `cp -a`, `ln -sfn`, `sed -E`, `mktemp -d`.

### JSON

- `jq` es dependencia **requerida**: se declara en el README y se verifica al inicio (código de salida `3` si falta).
- Para la salida de `gh`, preferir `gh … --json campos --jq 'expr'`: menos procesos y sin pipes.
- `jq` para todo lo demás, incluida la construcción de la salida `--json` de los scripts.

### Verificación

- **ShellCheck** sobre todos los `.sh` y los entrypoints sin extensión (`th-wt`).
- **CI** con matriz `macos-latest` + `ubuntu-latest` (ver [`desarrollo.md`](desarrollo.md)).
- Probar Linux en local con Podman:
  ```bash
  podman run --rm -v "$PWD":/w -w /w ubuntu:24.04 \
    bash -c 'apt-get update -qq && apt-get install -y -qq git jq >/dev/null && tests/smoke.sh'
  ```

---

## 6. Configuración

### Ubicación y precedencia

- Directorio: `${XDG_CONFIG_HOME:-$HOME/.config}/th-worktools/`
- Precedencia: **variable de entorno > archivo `config` > valor por defecto**.

Las claves de `config` y el formato de los `.conf` de `th-worktree` están en §7 de [`plan-v0.1.md`](plan-v0.1.md) y en [`th-worktree.md`](th-worktree.md); los de `ctx.conf` y `review.conf`, en la referencia de cada skill.

### Derivación de `<owner>/<repo>`

| Remote | Resultado |
|---|---|
| `git@github.com:owner/repo.git` | `owner/repo` |
| `git@github-work:acme/demo` (alias SSH) | `owner/repo` |
| `https://github.com/owner/repo(.git)` | `owner/repo` |
| `GitLab con subgrupos group/sub/repo` | `group/sub/repo` (ruta completa, sin host) |
| Sin `origin` | `_local/<nombre-del-directorio>` |

- **Nombre del repo principal**, también cuando se ejecuta desde un worktree:
  `dirname "$(git rev-parse --path-format=absolute --git-common-dir)"`
- **Ramas normalizadas:** `/` → `-` en el nombre del directorio; la rama conserva su nombre real.
- **Nombre reservado:** `pr-reviews`.

---

## 7. Seguridad y privacidad

### Archivos de entorno (`.env*`)

**Riesgos:**

- Copias del mismo secreto multiplicadas en disco.
- Restos en worktrees abandonados.
- Lectura por el agente: el contenido entra al contexto del modelo y se envía al proveedor.
- Commit accidental.

**Decisiones:**

1. **Opt-in por repo.** Por defecto no se toca ningún `.env`.
2. **Solo `link`, nunca copias:** queda una sola copia del secreto en disco, y al borrar el worktree solo desaparece el enlace (`git worktree remove` no sigue el symlink). Un worktree no puede tener valores propios (otro puerto, otra base de datos); idea en [`ideas.md`](ideas.md).
3. **`pr` no aplica el `.conf`:** el código de un PR (de un fork, de un tercero) podría leer los secretos enlazados.
4. **Validación con `git check-ignore`** (§7 de [`plan-v0.1.md`](plan-v0.1.md)).
5. **Los scripts nunca imprimen contenido**; el dry-run lista solo nombres.
6. **Bloquear la lectura por parte de los agentes**, en la configuración de usuario (§13 de [`plan-v0.1.md`](plan-v0.1.md)). Es una mitigación, no una garantía: un comando que ejecuta la aplicación igual carga las variables.

### Gitignore y symlinks

Una entrada con barra final (`.wiki/`) **no ignora un symlink**, porque para git un symlink es un archivo. Para los directorios enlazados, la entrada va **sin barra** (en el `.gitignore` o en el `.git/info/exclude` del repo, que es local y se comparte entre todos los worktrees). Lo agrega el usuario: el script no lo escribe, solo rechaza la entrada (validación 7 del `.conf`, §7 de [`plan-v0.1.md`](plan-v0.1.md)) y el agente sugiere la línea (la `<ruta>` sin barra).

### Repo público

- Ningún nombre de organización, repo, ruta interna, clave de ticket ni URL del trabajo entra al repo. Todo eso va a `~/.config/th-worktools/`.
- `examples/config/` contiene solo valores ficticios.
- Revisar el diff antes de cada push. Más adelante: `gitleaks` en CI.

---

## 8. Subcomandos

**Un skill por dominio, con las acciones como argumentos.**

- **Claude Code y Antigravity:** `/th-worktree new feature/login`, `/th-worktree cierra feature/login`. Con `disable-model-invocation` el modelo no ve el skill, así que sin la `/` no se activa. El texto tras el nombre llega al modelo en los dos agentes; el `SKILL.md` no usa `$ARGUMENTS`, porque Antigravity no lo sustituye.
- El `SKILL.md` incluye una tabla que asocia cada subcomando con su invocación del script. Si las instrucciones de un subcomando crecen, se mueven a `references/<subcomando>.md`, que se lee solo cuando aplica.
- La sintaxis `th:worktree`, con dos puntos, requiere empaquetar el kit como **plugin** de Claude Code (namespace `plugin:skill`). Queda fuera de la v0.1 y se evalúa después.

---

## 9. Herramientas y skills de terceros

- **Preferir herramientas (CLI/MCP) a skills como dependencias:** su interfaz es estable y se detectan de forma determinista (`command -v codegraph`).
- **Skills de terceros:** con una instrucción condicional en el `SKILL.md`: *"Si tienes disponible el skill X, úsalo para Y; si no, haz Z."* El modelo conoce su propia lista de skills.
- **MCP** (por ejemplo, Jira): con el mismo patrón: *"Si tienes herramientas de Jira disponibles…"*.
- **Riesgos:** el texto de un skill ajeno cambia con cada actualización, y su nombre puede cambiar o colisionar con otro.
  **Mitigación:** instalarlos desde un tag o commit fijo, y listar en el README las dependencias opcionales con la versión probada.

---

## 10. Versiones y releases

- **Versionado:** semver `0.x` hasta la `1.0.0`. Una minor (`0.x.0`) trae un skill nuevo; las mejoras y correcciones de skills existentes salen como patch (`0.x.y`). Con `bump-patch-for-minor-pre-major`, `feat` y `fix` suben el patch, así que la última historia de una minor lleva `Release-As: 0.x.0`.
- **Plan por versión:** cada versión tiene su `docs/plan-v<versión>.md` con las decisiones (§1), las historias, lo que hay que verificar al empezar y el DoD. Al escribirlo, se actualiza la **versión en curso** al inicio de este documento.
- **Historias:** una rama por historia, mergeada en `main` con squash; el título del PR va en Conventional Commits. La documentación (`docs/<skill>.md`, `SKILL.md`) se actualiza en la misma historia.
- **release-please:** su PR no se mergea hasta la última historia de la versión en curso.
- **Ideas:** lo que queda fuera de la versión en curso va a [`ideas.md`](ideas.md), no al código. Al implementarla, se borra de allí.
- **Hoja de ruta:** en el [README](../README.md).
