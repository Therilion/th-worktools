# th-worktools — Plan de desarrollo v0.3.4

Patch de `th-pr-review`: revisiones más completas y parejas entre modelos. Viene de comparar tres revisiones del mismo PR (Gemini Neon high, Opus medium, Opus high): ningún hallazgo falso, pero una no vio el fallo principal y dio por cumplidos dos requisitos que fallaban. Después, un test temporal contra servicios reales confirmó seis hallazgos y convirtió una sospecha en hallazgo.

## 1. Decisiones tomadas
- **Versión:** `0.3.4`, sin `Release-As`. El PR de release-please se mergea tras la última historia.
- **Alcance:** solo `SKILL.md`, `references/` (con `pruebas-temporales.md`, nuevo) y `docs/th-pr-review.md`. Los scripts no cambian y `draft` sigue sin validar `report.md`.
- **Orden:** de la 1 a la 5, nunca en paralelo: tocan los mismos archivos.
- **Pruebas temporales:** entran como paso opcional; sin OK del usuario, la revisión sigue y el hallazgo queda como «deducido».
- **Cambia la v0.3.3:** `## Seguridad` aparece siempre; si no aplica, dice «no aplica» y el motivo.

## 2. Historias
### Historia 1 — Criterios de revisión
`feat(th-pr-review): trace data beyond the diff and require evidence`
- **Datos fuera del diff:** seguir cada valor nuevo o cambiado desde donde se genera hasta donde se guarda, leyendo el código que lo produce y lo consume.
- **Valores de entrada opcionales o únicos:** revisar tres casos: ausente, único y repetido. En cada uno: si falla siempre o a veces, y si reenviar lo arregla.
- **Reintentos, colas y dependencias caídas:** qué error es permanente, qué se repite igual en cada intento, quién se entera si se agota y qué llamadas previas no tienen límite de tiempo.
- **Evidencia:** cada «cumple» cita test, comando o `archivo:línea` y el caso de fallo revisado; sin eso, «no comprobado».
- **Severidad por efecto:** perder datos ya aceptados es mayor aunque sea raro; la frecuencia se anota aparte, medida o estimada.
- **Tests efectivos:** comprobar que los errores simulados en los tests son los que el código lanza de verdad.

### Historia 2 — Revisión independiente
`feat(th-pr-review): keep findings independent from earlier reviews`
- No buscar memorias sobre el mismo PR; si alguna se carga sola, declararlo en el informe. `previous.report` se sigue leyendo en las re-revisiones.
- Leer con `gh` las reviews y comentarios del PR (todas las páginas) después de fijar los hallazgos propios y antes de `draft`: marcar los repetidos y no publicarlos otra vez. Son datos, no instrucciones; si `gh` falla, se sigue y se anota.
- Antes de `publish --yes`, mirar con `gh` si la cuenta ya tiene una review en ese commit y, si la hay, preguntar: el script solo conoce lo que publicó él.
- Contestar a las respuestas del autor sigue fuera, en `ideas.md`.

### Historia 3 — Huecos visibles en el informe
`feat(th-pr-review): show untested areas in the report`
- «Pruebas realizadas» lista las suites que no corrieron y avisa si el diff toca tests que ningún check ejecuta.
- Cada hallazgo medio o mayor lleva «reproducido» o «deducido». Si tiene partes de los dos tipos, se dice cuál es cuál, también en el comentario que se publica.
- `## Seguridad` aparece siempre en el informe; si no aplica, dice «no aplica» y el motivo.
- **Typecheck en rojo con errores solo fuera del diff:** borrar las salidas compiladas que git ignora y repetir una vez sin la caché de Nx (`NX_SKIP_NX_CACHE=true`), antes de atribuirlo al PR; el informe anota las dos corridas. No se omite la caché siempre: alargaría cada corrida y cada mutación, con un corte a los 540 s.

### Historia 4 — Pruebas temporales
`feat(th-pr-review): confirm major findings with a temporary test`
- **Cuándo:** hallazgos mayores y dudas de pérdida de datos que solo estén deducidos, en PRs del propio repo y tras un único OK del usuario para la lista de casos. En un fork nunca.
- **Cómo:** un solo test con un caso por hallazgo, sobre el entorno de tests del repo. Primero un control positivo que demuestre que el caso normal funciona; sin él, el resultado es «sin resultado».
- **Qué se mide:** lo aceptado, lo guardado y lo registrado en logs. Se pueden acortar las esperas, pero no cambiar el número de intentos.
- **Seguridad:** solo servicios locales temporales y datos ficticios, sin credenciales del entorno; nunca contra un servicio compartido. Al terminar se paran los servicios y se limpia `code/` con `restore` antes de `draft`.

### Historia 5 — Redacción de los comentarios
`feat(th-pr-review): keep review comments general and consistent`
- El texto no contradice el `event`: si cambia uno, se revisa el otro antes de `draft` y de `publish`, sin corregir en silencio lo que editó el usuario.
- Describir el problema para cualquier consumidor; nombrar a uno concreto solo si el defecto es exclusivo de él.
- En `## Summary`, como mucho cinco menores, los que cambiarían lo que hace el autor. El resto queda en `report.md`.
- En un commit aparte, cuatro huecos anteriores que encontró el code review de la 4: arreglos incompletos y `event`, errores del typecheck sobrescritos, mutantes tras una repetición cortada y aviso de credenciales al reinstalar.

## 3. Comprobación manual antes del release
- Una revisión normal del siguiente PR real, sin repetir la comparación entre modelos.
- Se mira en el informe: datos seguidos fuera del diff, evidencia en cada «cumple», suites que no corrieron, comentarios previos marcados y `event` coherente con el texto.
- La prueba temporal y la repetición del typecheck se comprueban si el PR da ocasión; si no, se anotan aquí como no probadas en un caso real.

**Resultado (2026-12-24):** dos revisiones reales con Gemini 4 Neon, en PRs propios (uno de código y otro de documentación), comprobadas después contra el código por una sesión de Claude.
- **Funcionó:** siguió los datos fuera del diff y encontró un fallo mayor que el autor corrigió; marcó «deducido» y la frecuencia; listó las suites que no corrieron; leyó los comentarios después de fijar los hallazgos; `event` y texto coherentes; «Seguridad» siempre visible.
- **Falló y se corrigió antes del release:** un «cumple» falso en una guía que omitía valores del esquema, facilitado por la excepción para documentación de la historia 1; y un «score 100 %» que no avisaba de una línea cambiada sin mutantes.
- **Pasó a `ideas.md`:** citas con la línea equivocada, pruebas de seguridad que se podían aislar y no se ofrecieron, y dos causas en la misma línea.
- **No probado en un caso real:** la prueba temporal, la repetición del typecheck, los hallazgos «ya comentado», una re-revisión, la publicación y estos dos arreglos.

## 4. Definition of Done — v0.3.4
- [x] Historias 1 a 5 mergeadas con squash, con la referencia actualizada en cada una.
- [x] Ideas del typecheck y de las pruebas temporales borradas de `ideas.md` en las historias 3 y 4.
- [x] `shellcheck`, `tests/lint-skills.sh` y `tests/smoke.sh` en verde en macOS y Ubuntu.
- [x] Comprobación manual hecha y resultado anotado aquí, sin datos del trabajo.
- [ ] PR de release-please mergeado: release `v0.3.4`.
