# Publicación

Se usa en el paso 8 del `SKILL.md`, solo cuando el usuario pide publicar.

Si `publish` sale con código `3` o `4`, lee `"$HOME/.local/share/th-worktools/skills/th-pr-review/references/codigos-error.md"`.

1. Ejecuta `"$HOME/.local/share/th-worktools/skills/th-pr-review/scripts/th-review" publish --json` (añade `--pending` si el usuario quiere dejar la review como borrador en GitHub para terminarla en la web).
2. Antes de `--yes`, mira si la cuenta ya tiene una review en ese commit: `gh api --paginate repos/<repo>/pulls/<n>/reviews --jq '.[] | select(.user.login == "<login>" and .commit_id == "<head>") | [.state, .html_url, (.body | length)]'`, con `<login>` de `gh api user --jq .login` y `<repo>`, `<n>` y `<head>` de `repo`, `pr` y `current.head_sha` en `../state.json`. Si hay alguna, muestra su estado y enlace (una `COMMENTED` con cuerpo de longitud 0 puede ser solo una respuesta en un hilo); si no pudiste comprobarlo, dilo. En los dos casos pregunta antes de publicar, junto con lo demás que tengas que preguntar.
3. Salvo con `--pending`, que no envía el `event`, lee también `../comments.md` entero: si el `event` y el texto se contradicen (ver «Redacción» del `SKILL.md`), pregunta cuál cambiar (en un PR propio, solo el texto).
4. Con `confirm: true`, muestra los cambios, `head_changed` y espera su confirmación.
5. Con `confirm: false`, juzga cada `edited` y `removed` de `changes`: si alguno cambió de sentido, contradice el informe, quedó técnicamente incorrecto o quita un hallazgo crítico o mayor, pregunta una sola vez con todos juntos (original, editado y qué te preocupa en una frase); si no hay nada que preguntar, repite `"$HOME/.local/share/th-worktools/skills/th-pr-review/scripts/th-review" publish --yes --json` (con `--pending` si aplica).

Nunca corrijas en silencio una edición del usuario.
