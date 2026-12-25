#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd -P "$(dirname "$0")/.." && pwd)"
status=0
err() { echo "lint: $1" >&2; status=1; }

check_script_paths() {
  local label="$1" path="$2" item
  # Cada aparición de scripts/ debe usar la ruta fija de un skill th-* entre comillas dobles y sin ${…}
  # (Claude Code no auto-aprueba comandos con llaves de variable).
  while IFS= read -r item; do
    if [ "$item" = "BAD" ]; then
      err "$label: ruta scripts/ sin la forma fija \"\$HOME/.local/share/th-worktools/skills/<skill>/scripts/…\" (sin \${…})"
    else
      [ -f "$ROOT/skills/$item" ] || err "$label: ruta scripts/ referencia script inexistente '$item'"
    fi
  done < <(LC_ALL=C awk '
    index($0, "scripts/") {
      if (index($0, "${") && !bad++) print "BAD"
      s = $0
      while ((idx = index(s, "scripts/")) > 0) {
        prefix = substr(s, 1, idx - 1)
        if (match(prefix, /"\$HOME\/\.local\/share\/th-worktools\/skills\/th-[a-z-]+\/$/)) {
          m = substr(prefix, RSTART)
          sub(/^.*\/skills\//, "", m)
          rest = substr(s, idx + 8)
          match(rest, /^[A-Za-z0-9._-]*/)
          m = m "scripts/" substr(rest, 1, RLENGTH)
          if (!seen[m]++) print m
        } else if (!bad++) {
          print "BAD"
        }
        s = substr(s, idx + 8)
      }
    }
  ' "$path")
}

for dir in "$ROOT"/skills/th-*/; do
  folder="$(basename "$dir")"
  file="$dir/SKILL.md"
  [ -f "$file" ] || { err "$folder: falta SKILL.md"; continue; }

  name="$(awk '/^---$/ { n++; next } n == 1 && /^name:/ { sub(/^name:[ ]*/, ""); print; exit }' "$file")"
  [ "$name" = "$folder" ] || err "$folder: name='$name' no coincide con la carpeta"

  check_script_paths "$folder/SKILL.md" "$file"
  for ref in "$dir"/references/*.md; do
    [ -f "$ref" ] || continue
    check_script_paths "$folder/references/$(basename "$ref")" "$ref"
  done
done

exit "$status"
