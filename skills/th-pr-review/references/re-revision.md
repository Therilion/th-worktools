# Re-revisión

Se usa cuando `start` en el paso 1 del `SKILL.md` devuelve `previous` distinto de `null` (también en un fork); vale para los pasos 4, 5 y 6 del `SKILL.md`.

## Reutilizar `test` y `mutate`

- Si `same_diff` es `true`, el `Head` de `previous.report` es el SHA corto de `previous.head_sha` (si no, probó otro código) y sus «Pruebas realizadas» muestran que `test` terminó en verde (`exit 0` y sin corte de tiempo), no repitas `test`; tampoco repitas `mutate` (ni la mutación manual) si esa revisión la completó sin error ni corte de tiempo.
- Copia esas filas al informe indicando la revisión de origen (la original, si ya eran reutilizadas) y dile al usuario que no se han repetido, que la base nueva aún podría romper el PR desde un archivo que el PR no toca y que puede pedir repetirlos.
- Un `test` reutilizado en verde cuenta como verde para la condición de mutación manual del paso 5 del `SKILL.md`.
- En cualquier otro caso (`false`, `null`, sin informe, otro `Head`, resultado en rojo, no ejecutado o cortado), ejecuta los pasos 4 y 5 del `SKILL.md` como siempre.

## Qué revisar

- Si `previous` no es `null` y la revisión anterior se publicó o quedó pendiente (`previous.published` es `true` o `previous.review_url` no es `null`), revisa dos mitades y las dos cuentan: lo que cambió el PR (`git diff <previous.head_sha>..HEAD`) y lo que avanzó la base (`git diff <previous.base_sha>..origin/<base>`), limitado a los archivos del PR, a lo que consumen y a quien usa lo que el PR cambió.
- Con `same_diff: true` y la revisión anterior publicada o pendiente, el PR no cambió: revisa solo la segunda mitad (tras un merge de la base, la primera mostraría los cambios de la base como si fueran del PR).
- Si algún SHA anterior ya no está en local (`git cat-file -e <sha>^{commit}` falla, p. ej. tras un force-push), revisa el PR completo (`git diff origin/<base>...HEAD`) y dilo en el informe.
- Si `previous` no es `null` pero la revisión anterior solo llegó a borrador, el autor nunca vio sus hallazgos: revisa el PR completo (`git diff origin/<base>...HEAD`) y mantén los hallazgos anteriores que sigan vigentes.
- Lee `previous.report` (si no es `null`) para conocer los hallazgos anteriores.
- En `report.md` incluye `## Cambios respecto a la revisión anterior` (desde la revisión 2): qué cambió, qué hallazgos se resolvieron y cuáles críticos o mayores siguen pendientes; si la revisión anterior se publicó o quedó pendiente, no repitas sus hallazgos salvo los críticos o mayores sin resolver, marcados como «pendiente de la revisión anterior», y si la base avanzó dilo aunque no haya hallazgos.
