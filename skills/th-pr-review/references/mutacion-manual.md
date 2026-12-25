# Mutación manual

Se usa en el paso 5 del `SKILL.md` cuando el PR es del propio repo (nunca en un fork) y `mutate` sale con `stryker is not configured in this repo` o con `no supported lockfile`.

## Condición de entrada

Aplica mutación manual solo si:

- `test` en el paso 4 del `SKILL.md` terminó en verde (real o reutilizado: `timed_out: false` y `exit: 0`; en un monorepo Nx también vale `exit` distinto de `0` si `Failed tasks:` solo lista tareas `typecheck` o `lint`; aquí y al anotar cada mutación, un fallo solo de `typecheck` o `lint` no cuenta como test fallido);
- `code/` está limpio.

## 1. Confirmación previa

Dile al usuario:

- qué vas a mutar (de 1 a 5 cambios en la lógica del diff: una condición, un límite, un valor de retorno);
- cuántas mutaciones son;
- que cada una vuelve a ejecutar los tests del PR (y, si vas a borrar `node_modules`, que reinstala y que, si hay un `deps-prefix` configurado, la instalación recibe las credenciales del registro, aunque el plan no lo muestre);
- cuánto tardó la corrida en verde (`seconds`; si es reutilizada y el informe no lo dice, omítelo), sin estimar un tiempo total.

## 2. Por cada mutación

Con una confirmación, para cada mutación:

1. Edita `code/` (si los tests usan código que genera la instalación, p. ej. un `dist/` que compila `prepare`, borra antes `code/node_modules`: al saltar la instalación correrían con el código sin mutar).
2. Ejecuta los tests con el mismo timeout de la herramienta que `test` en el paso 4 del `SKILL.md` (sale con `mutated: true` en `tests.mutant.log`):
   - Si el archivo mutado es de un proyecto Nx (`nx.json`): `"$HOME/.local/share/th-worktools/skills/th-pr-review/scripts/th-review" test --projects <proyectos> --yes --json`, donde `<proyectos>` es el proyecto dueño del archivo mutado: el proyecto Nx más cercano hacia arriba al archivo (`name` de su `project.json` o, si no lo tiene, de su `package.json`); si `test` sale con `2` por `unknown Nx project(s)`, corrige el nombre.
   - Fuera de Nx, o si el archivo se probó con `--script <nombre>` en el paso 4 del `SKILL.md` o si `test` usa el comando de `review.conf` (sin lockfile en `code/`; aunque haya `nx.json`, sin `--projects` ni `--script`): `"$HOME/.local/share/th-worktools/skills/th-pr-review/scripts/th-review" test [--base <base>] [--script <nombre>] --yes --json`.
3. Anota si algún test falló (un fallo solo de `typecheck` o `lint` no cuenta como test fallido; con `timed_out: true` anota «cortada por tiempo, sin resultado»: no cuenta como test fallido ni como mutación superviviente).
4. Ejecuta `"$HOME/.local/share/th-worktools/skills/th-pr-review/scripts/th-review" restore --json` (sin `--yes`) y, si `to_restore` solo lista los archivos que mutaste, restaura con `"$HOME/.local/share/th-worktools/skills/th-pr-review/scripts/th-review" restore --yes --json`; si lista archivos que no mutaste, muéstralos al usuario y pregunta antes de restaurar.

## 3. Reglas y resultados

- Nunca hagas commit en `code/`.
- Una mutación que termina sin hacer fallar ningún test es un hallazgo de «tests efectivos» (en Nx con `--projects`, si una mutación sobrevive anota en el informe que solo se probaron los proyectos dueños, los dependientes no).
