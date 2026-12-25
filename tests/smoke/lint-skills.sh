#!/usr/bin/env bash
set -euo pipefail

# shellcheck source=../lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/../lib.sh"

# Crea un kit ficticio en $1 con una copia del lint y los skills mínimos que cada caso prepara.
new_kit() {
  local kit="$1"
  rm -rf "$kit"
  mkdir -p "$kit/tests" "$kit/skills/th-demo/scripts" "$kit/skills/th-demo/references" "$kit/skills/th-plain"
  cp "$ROOT/tests/lint-skills.sh" "$kit/tests/lint-skills.sh"
  chmod +x "$kit/tests/lint-skills.sh"
  : >"$kit/skills/th-demo/scripts/demo"
  cat >"$kit/skills/th-demo/SKILL.md" <<'EOF'
---
name: th-demo
description: Skill de prueba.
---

Ejecuta "$HOME/.local/share/th-worktools/skills/th-demo/scripts/demo".
EOF
  cat >"$kit/skills/th-plain/SKILL.md" <<'EOF'
---
name: th-plain
description: Skill sin referencias.
---

Sin scripts.
EOF
}

run_lint() {
  local kit="$1"
  rc=0
  out="$(bash "$kit/tests/lint-skills.sh" 2>"$TMP/lint.err")" || rc=$?
  err="$(cat "$TMP/lint.err")"
}

kit="$TMP/kit"

name="pasa sin stderr con references/ válido, otro sin rutas y un skill sin references/"
new_kit "$kit"
cat >"$kit/skills/th-demo/references/con-ruta.md" <<'EOF'
# Con ruta

Ejecuta "$HOME/.local/share/th-worktools/skills/th-demo/scripts/demo".
EOF
cat >"$kit/skills/th-demo/references/sin-ruta.md" <<'EOF'
# Sin ruta

Solo documentación.
EOF
run_lint "$kit"
[ "$rc" = 0 ] || fail "$name: exit=$rc, esperado 0: [$err]"
[ -z "$err" ] || fail "$name: stderr no vacío: [$err]"
[ -z "$out" ] || fail "$name: stdout no vacío: [$out]"
pass "$name"

name="falla con 1 y nombra el archivo ante ruta relativa en references/"
new_kit "$kit"
cat >"$kit/skills/th-demo/references/relativa.md" <<'EOF'
# Ruta relativa

Ejecuta scripts/x.
EOF
run_lint "$kit"
[ "$rc" = 1 ] || fail "$name: exit=$rc, esperado 1: [$err]"
grep -qF "th-demo/references/relativa.md" <<<"$err" || fail "$name: no nombra th-demo/references/relativa.md: [$err]"
pass "$name"

name="falla con 1 y nombra el archivo ante \${HOME} en references/"
new_kit "$kit"
cat >"$kit/skills/th-demo/references/llaves.md" <<'EOF'
# Ruta con llaves

Ejecuta "${HOME}/.local/share/th-worktools/skills/th-demo/scripts/demo".
EOF
run_lint "$kit"
[ "$rc" = 1 ] || fail "$name: exit=$rc, esperado 1: [$err]"
grep -qF "th-demo/references/llaves.md" <<<"$err" || fail "$name: no nombra th-demo/references/llaves.md: [$err]"
pass "$name"

name="falla con 1 y nombra el archivo ante script inexistente en references/"
new_kit "$kit"
cat >"$kit/skills/th-demo/references/fantasma.md" <<'EOF'
# Script inexistente

Ejecuta "$HOME/.local/share/th-worktools/skills/th-demo/scripts/no-existe".
EOF
run_lint "$kit"
[ "$rc" = 1 ] || fail "$name: exit=$rc, esperado 1: [$err]"
grep -qF "th-demo/references/fantasma.md" <<<"$err" || fail "$name: no nombra th-demo/references/fantasma.md: [$err]"
pass "$name"

name="falla con 1 y nombra SKILL.md ante ruta mala en SKILL.md"
new_kit "$kit"
cat >"$kit/skills/th-demo/SKILL.md" <<'EOF'
---
name: th-demo
description: Skill de prueba.
---

Ejecuta scripts/demo.
EOF
run_lint "$kit"
[ "$rc" = 1 ] || fail "$name: exit=$rc, esperado 1: [$err]"
grep -qF "th-demo/SKILL.md" <<<"$err" || fail "$name: no nombra th-demo/SKILL.md: [$err]"
pass "$name"
