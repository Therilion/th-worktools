# Códigos de error

Se usa cuando un script sale con código `3` o `4`, o `test` o `mutate` con `1` (el código de salida del script, no el campo `exit` de su JSON), y el paso del `SKILL.md` no dice ya qué hacer.

## `test`

- Un código `3` o `4` (fork, sin lockfile ni comando en `review.conf`, sin script `test`, falta `gh`/gestor/`deps-prefix`, `review.conf` inválido) o `1` (instalación fallida; muestra el final del log) no detiene la revisión: informa al usuario, sigue sin tests ni mutantes (en la repetición del paso 4 del `SKILL.md` vale la primera corrida) y anótalo en «Pruebas realizadas» de `report.md`.
- Si la instalación falla por un `401`/`404` de un registro privado, es un problema de credenciales de la máquina, no del PR: díselo al usuario y no lo anotes como hallazgo.

## `mutate`

- Un código `1` (instalación o Stryker fallido; muestra el final de `mutation.log`) tampoco detiene la revisión: informa al usuario, sigue sin mutantes y anótalo en «Pruebas realizadas» de `report.md` (con la misma regla de `401`/`404` si falló la instalación).
- Código `4`: muestra el motivo. Con fork, sin Stryker o sin lockfile sigue sin mutantes (o aplica mutación manual en el paso 5 del `SKILL.md` si corresponde). Si sale por `code/ has uncommitted changes`, aplica la regla de abajo.
- Código `3`: se resuelve en «Código `3`, y código `4` en otros scripts».

## `draft` y `publish`

- Si sale por `code/ has uncommitted changes`, aplica la regla de abajo.
- Si sale con código `4` y `review already published`, muéstraselo al usuario; no ejecutes `start` por tu cuenta fuera del paso 1 del `SKILL.md`.
- Otros códigos `4`: muestra el motivo. En el paso 6 del `SKILL.md` (`draft`), por otros errores corrige `comments.md` y repite. En el paso 8 del `SKILL.md` (`publish`), el archivo es del usuario: muéstrale el error y no lo cambies sin su OK.

## `code/ has uncommitted changes`

Si `draft`, `publish` o `mutate` salen por `code/ has uncommitted changes`, sigue «Restaurar `code/`» del `SKILL.md` con una excepción: si `to_restore` solo lista los archivos que tú mutaste o creaste, restaura con `"$HOME/.local/share/th-worktools/skills/th-pr-review/scripts/th-review" restore --yes --json` sin preguntar; si lista otros archivos, muéstralos al usuario y pregunta antes de restaurar.

## Código `3`, y código `4` en otros scripts

- Código `4` en otros pasos: muestra el motivo.
- Código `3` en otros pasos (`git`, `jq`, `gh` en `publish`/`mutate`, gestor, `deps-prefix` o `node` en `mutate`): informa qué dependencia falta y detente.
