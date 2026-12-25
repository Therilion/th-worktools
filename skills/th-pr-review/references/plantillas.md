# Plantillas

## `report.md`

Informe local para el usuario (`../report.md`, junto a `code/`). No se publica en GitHub y su formato es libre.

```markdown
# Revisión PR #<n>: <título>

- **Repo:** <owner/repo> · **Rama:** `<head>` → `<base>` · **Head:** `<sha corto>` · **Base:** `<sha corto>`
- **Revisión:** #<K> · **Fecha:** <AAAA-MM-DD>
- **CI:** <verde | roja: <checks fallidos> | pendiente | sin checks>
- **Ticket:** <#<n> <título> (issues de GitHub) y/o clave y resumen de Jira (o «sin ticket» si hay clave y jira falta o falla) | «sin clave» (sin clave ni issues)>
- **Documentación consultada:** <rutas de th-ctx | «sin documentación relacionada»> (con clave y sin `ticket: true`, añade «sin documentos asociados al ticket»)
- **Independencia:** <«sin memorias sobre este PR» | memorias que se cargaron solas: <cuáles>> · comentarios del PR: <leídos tras fijar los hallazgos | no leídos: <rutas> (falló `gh`)>

## Veredicto
<2 a 4 líneas: qué hace el PR, estado general y el event sugerido (APPROVE / REQUEST_CHANGES / COMMENT).>

## Cambios respecto a la revisión anterior
<Solo desde la revisión 2: qué cambió en el PR y en la base, hallazgos resueltos y críticos o mayores pendientes («pendiente de la revisión anterior»). Si se revisó el PR completo porque faltaba un sha, dilo aquí.>

## Pruebas realizadas
| Prueba | Comando | Resultado |
|---|---|---|
| <nombre de la comprobación> | `<comando>` | <resultado; en `test` y `mutate`, con `exit <n>` y si hubo corte de tiempo; si es reutilizado, «de la revisión #<K>: <resultado>»> |

- **Suites que no corrieron:** <suite y motivo de cada una | «ninguna»>
- **Tests del diff que ningún check ejecuta:** <archivos | «ninguno» | «no comprobado»>
- **Prueba temporal:** <solo aquí, no en la tabla: «no hizo falta» | «no ejecutada»: <motivo> | control positivo: <resultado>; por caso: aceptado, guardado, registrado → reproducido, no se reproduce o sin resultado; esperas acortadas: <cuáles>>

## Hallazgos
<Añade «ya comentado: <url>» a los que ya estén en el PR.>
### Críticos / mayores
- **[archivo:línea]** (<reproducido | deducido | qué parte es cada una>) <descripción y por qué importa> <si falla en ejecución: «Frecuencia: … (medida | estimada)»>

### Medios
- **[archivo:línea]** (<reproducido | deducido | qué parte es cada una>) <descripción y por qué importa> <si falla en ejecución: «Frecuencia: … (medida | estimada)»>

### Menores / nitpicks / dudas
- <todos, también los que no van al `## Summary`>

## Cumplimiento de especificación
<Punto por punto contra el ticket y la documentación consultada (o contra el comportamiento actual de la base), indicando si el diff cubre lo que pide el ticket: cumple (con un test que pasó, un comando o el código en archivo:línea, y el caso de fallo revisado; en documentación basta archivo:línea, salvo si describe un esquema o contrato: comparado campo por campo) / no cumple / no cubierto (el diff no lo aborda) / no comprobado (sin evidencia).>

## Convenciones
<Qué se respeta y qué no, con referencia al código existente que sirve de patrón.>

## Efectividad de los tests
<Qué cubren, qué no, tests que repiten la implementación, mocks que ocultan la lógica o errores simulados que ni el código ni la dependencia real lanzan.>

## Seguridad
<Siempre. Si el PR no toca secretos, validación de entradas ni permisos: «no aplica» y el motivo, sin tabla. No repetir en «Pruebas realizadas». Si no se ejecutó (fork, `gh` fallido o sin OK —tampoco aislado—; o, si falta la herramienta o una dependencia, qué parte no se pudo aislar) o la lista salió del código sin fuentes, indícalo aquí con el motivo. Si solo se lo saltan formatos cuyo soporte quedó «no comprobado», es una duda, no un crítico o mayor.>
| Formato | Fuente | Cómo se probó | Resultado |
|---|---|---|---|
| <formato o forma de acceso> | <doc del repo / ayuda local / URL de la página abierta o «no se pudo abrir: <url>» (con «soporte no comprobado» si nada más lo confirma) / código> | <comando ejecutado / «aislado: <comando>; deducido: <parte>» / «razonado sobre el código»> | <bloqueado / se salta el arreglo / sin resultado> |
```

---

## `comments.md`

Archivo que edita el usuario y publica `th-review publish` (`../comments.md`, junto a `code/`). `th-review draft` valida su estructura y las líneas contra el diff.

`````markdown
---
event: REQUEST_CHANGES   # APPROVE | REQUEST_CHANGES | COMMENT
---

## Inline

### src/auth.ts:42

Este `if` deja pasar tokens vencidos.

```suggestion
if (token.expiresAt <= now) return false;
```

### src/auth.ts:50-58

Comentario sobre un rango de líneas.

## Summary

Cuerpo de la review: resumen breve, los hallazgos que no van en línea y, como mucho, cinco menores, nitpicks o dudas.
`````

Reglas del formato (`th-review draft` y `th-review publish`):

- **Front-matter:** entre dos `---` al inicio del archivo, con una única clave `event` (`COMMENT`, `APPROVE` o `REQUEST_CHANGES`). Lo que va tras `#` es un comentario. Cualquier otra clave es un error.
- **`## Inline` (opcional):** cada `### <ruta>:<línea>` o `### <ruta>:<inicio>-<fin>` abre un comentario sobre el lado nuevo del diff (`RIGHT`), tomando el último `:` para separar la línea. El cuerpo llega hasta el siguiente `###` o `##` y no puede quedar vacío. Tanto la línea como el rango completo deben caer dentro de un mismo hunk del diff `merge-base(<base>, HEAD)..HEAD`.
- **Ubicación única:** no puede haber dos comentarios con la misma ubicación exacta (`<ruta>:<línea>` o `<ruta>:<inicio>-<fin>`); dos rangos distintos que se solapan sí se admiten. Si se repite, `draft` y `publish` salen con `4` (`duplicate comment for <ubicación>; merge them`). Si dos o más hallazgos en línea caen en la misma ubicación, se funden en un solo comentario que nombre todas las causas, con la severidad más alta y 80 palabras en total (recorta la explicación, nunca una causa, y omite la `suggestion` que no las arregle todas); en `report.md` siguen siendo hallazgos distintos.
- **`## Summary`:** cuerpo de la review que se publica arriba de los comentarios. Obligatorio cuando `event` es `COMMENT` o `REQUEST_CHANGES`.
- **Bloques de código:** un `##` o `###` dentro de bloques con ```` ``` ```` (incluido ```` ```suggestion ````) forma parte del cuerpo del comentario y no abre otra sección ni otro comentario.
- **Encabezados inválidos:** cualquier otro `##`, o un `###` fuera de `## Inline`, es un error.
- **Límites de longitud (avisan sin bloquear):** hasta 80 palabras por comentario en línea y hasta 350 palabras en `## Summary`.
