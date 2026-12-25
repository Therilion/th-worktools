# Typecheck de Nx en rojo solo fuera del diff

Se usa en el paso 4 del `SKILL.md` cuando `Failed tasks:` trae algún `typecheck` y sus errores en `../tests.log` (bajo `> nx run <proyecto>:typecheck`; `tsc` da rutas relativas al proyecto) están todos en archivos que el PR no toca. Pueden venir de salidas compiladas viejas.

Antes de atribuirlos al PR:

- Ejecuta `git clean -ndX` y muestra al usuario qué borrarías: solo salidas compiladas (`dist/`, `build/`, `*.tsbuildinfo`…), si las hay; nunca `.env*` ni `.nx/`. Si alguna la genera la instalación (p. ej. un `prepare` que compila), añade `node_modules/` para que `test` reinstale; si `code/` no tiene `pnpm-lock.yaml` ni `package-lock.json`, `test` no instala: no borres ni esa salida ni `node_modules/`.
- Con un único OK para borrar y volver a ejecutar código del PR (avisa si va a reinstalar y de que, si hay un `deps-prefix` configurado, la instalación recibe las credenciales del registro, aunque el plan no lo muestre), borra esas rutas una a una, nunca con `git clean -f`, y repite una sola vez, con el mismo timeout de la herramienta que `test` en el paso 4 del `SKILL.md`: `NX_SKIP_NX_CACHE=true "$HOME/.local/share/th-worktools/skills/th-pr-review/scripts/th-review" test --base <base> --yes --json`.
- Anota las dos corridas. Vale la segunda; si se corta o falla la instalación, vale la primera, con el `typecheck` «sin resultado», y omite el paso 5 del `SKILL.md`: pueden faltar archivos compilados. Si el `typecheck` sigue en rojo, mira en el código si lo causa el PR (p. ej. un tipo que cambió) o ya estaba en la base.
