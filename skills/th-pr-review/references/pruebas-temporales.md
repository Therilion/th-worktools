# Prueba temporal

Un solo test, que no se guarda en el PR, para comprobar hallazgos que solo están «deducidos». Es opcional: si algo de lo que sigue no se cumple, no lo ejecutes, deja el hallazgo como «deducido» y anota el motivo en el informe.

## 1. Antes de pedir el OK

1. Comprueba que se puede: PR del propio repo (`isCrossRepository: false`; en un fork, o si no lo sabes, nunca) y dependencias al día sin instalar nada: con lockfile, `test` ya corrió en esta revisión o su plan (sin `--yes`) trae `install: null`; sin lockfile, compruébalo a mano. Si el código que vas a probar se importa desde salidas compiladas que git ignora (`dist/`), pueden ser de otro commit o de una mutación: incluye en el OK recompilarlas o no ejecutes.
2. Elige los casos: uno por cada hallazgo crítico o mayor, o duda de pérdida de datos, que siga «deducido». Los de seguridad van en la viñeta «Pruebas de seguridad» del paso 6 del `SKILL.md`, no aquí. En una re-revisión, no repitas los ya reproducidos si su código no cambió.
3. Lista todos los destinos de red del código que vas a probar: base de datos, cola, caché, API de terceros, telemetría. Lee qué configuración carga (variables, archivos, valores por defecto) y qué corre antes del test (`globalSetup`, `setupFiles`, módulos que conectan al importarse). Cada destino tiene que poder apuntar a un servicio temporal o simularse. De los `.env*` mira solo los nombres, nunca el contenido. Si no puedes saber a dónde apunta un destino, no ejecutes.
4. Elige los servicios: los que los tests del repo ya levantan en memoria o, si no hay, un contenedor por servicio con la imagen pública que usa el repo. No uses su `docker compose`: puede montar carpetas de tu máquina y, desde `code/`, todos los PRs comparten proyecto y volúmenes. Si los tests usan Testcontainers, conecta el tuyo a los contenedores de esta prueba; si no se puede, no ejecutes. `docker info` tiene que funcionar y `docker context inspect --format '{{.Endpoints.docker.Host}}'` empezar por `unix://` (Docker local).
5. Pide un único OK con los casos, el comando, las imágenes que hay que descargar y el nombre de los contenedores, y avisa de que ejecuta código del autor del PR. Si después cambian los casos o los servicios, vuelve a preguntar.

## 2. Aislamiento

- El test vive en `code/`, porque necesita los módulos y la configuración del repo; el entorno se vacía entero con `env -i`; además de `HOME` y `XDG_CONFIG_HOME`, las demás variables de configuración que use el código apuntan a la carpeta temporal; y `restore` se usa como dice el apartado 4 de aquí (deja `code/` limpio porque `draft` lo exige).
- Desde `code/` no cambies la configuración de git, los refs ni el stash, porque se comparten con el repo principal; si la prueba los necesita, crea un repo aparte en la carpeta temporal.
- **Nunca un servicio que ya estuviera en marcha**, aunque esté en `localhost`: puede ser un túnel a uno compartido o la base de datos del usuario. Solo los que arranca esta prueba, en un puerto libre de `127.0.0.1`.
- **Comprueba el destino antes de conectar**, porque un archivo puede pisar las variables. Antes de cada migración, carga de datos o arranque del ejecutor, un comando con el mismo entorno carga solo su configuración y termina con error si el host o el puerto de algún destino no son los de esta prueba. Muestra solo host y puerto, nunca la URL entera. Si una configuración no se puede comprobar así, no ejecutes.
- El test repite la comprobación, porque el ejecutor puede cargar otros archivos, y solo después importa el resto del código (con `import()` dinámico: los `import` normales se ejecutan antes).
- Datos ficticios, nunca secretos reales. Los archivos que escriba la prueba van a la carpeta temporal, fuera de `code/`.

## 3. El test

1. `code/` tiene que estar limpio antes de empezar: `"$HOME/.local/share/th-worktools/skills/th-pr-review/scripts/th-review" restore --json` devuelve `to_restore: []`. Si no, sigue «Restaurar `code/`» del `SKILL.md`. Guarda en la carpeta temporal la lista de archivos ignorados: `git ls-files -oi --exclude-standard -- ':(exclude,glob)**/node_modules/**'`.
2. Crea un solo archivo en una carpeta de tests que ya exista, con `th-review-tmp` en el nombre y la forma que espera el ejecutor (`th-review-tmp.test.ts`, `test_th_review_tmp.py`). No edites ningún otro archivo de `code/`. `git status --porcelain` tiene que listarlo: si git lo ignora, `restore` no lo borraría; cambia el nombre o la carpeta.
3. El primer caso es el **control positivo**: el caso normal, con los mismos servicios, se acepta, se guarda y se registra bien. Los demás, independientes entre sí, provocan un hallazgo cada uno.
4. En cada caso mide y muestra tres cosas: qué se aceptó (la respuesta o el acuse de recibo), qué se guardó (leído directamente del servicio, no con el código del PR) y qué se registró en los logs. Si alguna no existe en ese caso, dilo.
5. Puedes acortar las esperas desde el test (configuración o reloj simulado), nunca el número de intentos. Anota cuáles acortaste.

## 4. Ejecutar y limpiar

Con el OK, descarga antes las imágenes que falten (`docker pull`). Escribe este script en la carpeta temporal y ejecútalo desde `code/` con el mismo timeout de la herramienta que `test`. Lanza el ejecutor directamente (`./node_modules/.bin/…`) y solo con ese archivo, sin modo watch: ni `th-review test` (corre la suite entera) ni `pnpm`, `npx` o `nx`. En un monorepo Nx, pasa la configuración del proyecto y añade `NX_NO_CLOUD=true NX_DAEMON=false`. Si `node` es un shim (asdf, Volta), pon primero en el `PATH` la carpeta de `node -p process.execPath`: con otro `HOME` el shim falla.

```bash
#!/usr/bin/env bash
set -euo pipefail
set -m   # cada proceso en su propio grupo, para pararlo con sus hijos
tmp="<carpeta temporal>"
prefix="th-review-<owner>-<repo>-pr<n>_"
pid=""; limit=""
stop_services() {
  docker ps -aq --filter "name=^$prefix" | while read -r id; do docker rm -fv "$id" >/dev/null; done
}
cleanup() {
  trap - EXIT INT TERM HUP
  [ -z "$limit" ] || kill -- "-$limit" 2>/dev/null || true
  if [ -n "$pid" ] && kill -- "-$pid" 2>/dev/null; then
    sleep 2
    kill -KILL -- "-$pid" 2>/dev/null || true
  fi
  stop_services
}
# todo lo que ejecuta código del repo pasa por aquí: entorno vacío y dentro del límite
run() {
  env -i PATH="$PATH" HOME="$tmp" XDG_CONFIG_HOME="$tmp" TMPDIR="$tmp" \
    <VARIABLE>="<url con 127.0.0.1:$<servicio>_port>" \
    "$@" </dev/null >>"$tmp/salida.log" 2>&1 &
  pid=$!
  wait "$pid"
}
trap cleanup EXIT
trap 'exit 130' INT TERM HUP
stop_services   # restos de una prueba cortada
( sleep 480; kill -TERM "$$" ) &
limit=$!

# por cada servicio, con su propia variable de puerto:
docker run -d --pull never --name "$prefix"<servicio> -p 127.0.0.1::<puerto> -e <datos ficticios> <imagen> >/dev/null
<servicio>_port="$(docker port "$prefix"<servicio> <puerto>/tcp | head -n 1 | sed 's/.*://')"
for _ in $(seq 60); do <comprobar que acepta conexiones> && break; sleep 1; done

# cada paso comprueba su propia configuración justo antes; quita los que no hagan falta
run <comprobar host y puerto que usan las migraciones>
run <migraciones>
run <comprobar host y puerto que usan los datos iniciales>
run <datos iniciales>
run <comprobar host y puerto que usa el ejecutor>
run <ejecutor> <archivo del test>
```

Al terminar, también si falló, se cortó o el usuario lo canceló, y siempre antes de `draft`:

1. `docker ps -a --filter "name=^th-review-<owner>-<repo>-pr<n>_"` no lista nada. Un corte brusco puede dejar contenedores: bórralos con `docker rm -fv <nombre>`.
2. `"$HOME/.local/share/th-worktools/skills/th-pr-review/scripts/th-review" restore --json` (sin `--yes`): si `to_restore` solo lista el archivo del test, repite con `--yes`; si lista algo más, muéstralo al usuario y pregunta.
3. `restore` no toca lo que git ignora. Repite la lista de archivos ignorados y compárala con la que guardaste: si hay rutas nuevas, o si no tienes la anterior, muéstralas y borra solo las que el usuario confirme.

## 5. Resultado de cada caso

- **Reproducido:** lo medido muestra el fallo descrito (p. ej. aceptados 3, guardados 2, sin error en los logs). Que el test salga en rojo no basta. El hallazgo pasa a «reproducido»; una duda pasa a hallazgo, con la severidad de su efecto.
- **No se reproduce:** el caso llegó a la situación descrita y los datos quedaron bien. Vuelve a leer el código: corrige, rebaja o quita el hallazgo solo si el código lo confirma. Si depende de concurrencia o de tiempos que el test no forzó, es «sin resultado».
- **Sin resultado:** falló el control positivo (entonces, todos los casos), se cortó o no llegó a la situación descrita. El hallazgo sigue «deducido». Puedes corregir el test y repetirlo una vez con el mismo OK.

Anota el control, lo medido en cada caso y las esperas acortadas en la viñeta «Prueba temporal» de «Pruebas realizadas».
