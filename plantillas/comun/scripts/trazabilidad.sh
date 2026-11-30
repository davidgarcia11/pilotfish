#!/usr/bin/env bash
# Trazabilidad de los criterios de aceptación: cada `CA-n` de una especificación nueva en la
# rama (docs/specs/*/spec.md añadida respecto a la base) aparece, fuera de comentarios, en el
# código de algún test que cambia en la rama (por convención, en el nombre del test: `CA-3 …`).
# Solo cuentan los tests de la rama porque `CA-1` existe en todas las especificaciones; y solo
# las especificaciones nuevas, para que retocar o mover una antigua no exija tests.
#
# Un criterio es un elemento de lista que empieza por su identificador, con o sin negrita y
# con o sin punto: `- **CA-1** …`, `- **CA-1.** …`, `- CA-1. …`.
#
# Uso: scripts/trazabilidad.sh [base]   (base: $BASE_REF o, si no, origin/main)
# Los archivos de test se reconocen por PATRON_TESTS (expresión regular extendida).
set -euo pipefail

base="${1:-${BASE_REF:-origin/main}}"
patron_tests="${PATRON_TESTS:-(^|/)(tests?|__tests__)/.*\.(ts|tsx|js|jsx|mjs|cjs|py|go|java|kt|rb|php|cs|rs)$|[._-](test|spec)\.(ts|tsx|js|jsx|mjs|cjs)$|_test\.(go|py)$|(^|/)test_[^/]+\.py$|Tests?\.(java|kt|cs)$}"

# Rutas de los cambios de la rama, sin entrecomillar ni escapar (tildes, espacios…).
cambios() { git -c core.quotePath=false diff -z --name-only --diff-filter="$1" "$base...HEAD" -- "${@:2}"; }

especificaciones=()
while IFS= read -r -d '' ruta; do
  [[ $ruta == docs/specs/*/spec.md ]] && especificaciones+=("$ruta")
done < <(cambios A)
if [ "${#especificaciones[@]}" -eq 0 ]; then
  echo "Trazabilidad: ninguna especificación nueva en la rama."
  exit 0
fi

tests=()
while IFS= read -r -d '' ruta; do
  [[ $ruta =~ $patron_tests ]] && tests+=("$ruta")
done < <(cambios AMR)

# El identificador aparece en una línea de código de algún test: se descartan las líneas que
# son solo comentario (//, #, /*, *, --, ;).
tiene_test() {
  local id="$1" archivo
  for archivo in "${tests[@]+"${tests[@]}"}"; do
    grep -vE '^[[:space:]]*(//|#|/\*|\*|--|;)' -- "$archivo" | grep -qw -- "$id" && return 0
  done
  return 1
}

faltan=0
for especificacion in "${especificaciones[@]}"; do
  ids=$(grep -oE '^[[:space:]]*[-*+][[:space:]]+\**CA-[0-9]+' -- "$especificacion" | grep -oE 'CA-[0-9]+' | sort -u -V) ||
    { echo "Trazabilidad: $especificacion no tiene criterios con identificador (CA-n)."; faltan=$((faltan + 1)); continue; }
  while IFS= read -r id; do
    if ! tiene_test "$id"; then
      echo "Falta test para $id ($especificacion)"
      faltan=$((faltan + 1))
    fi
  done <<<"$ids"
done

if [ "$faltan" -gt 0 ]; then
  echo "Trazabilidad: $faltan criterio(s) sin test. El test que demuestra un criterio lleva su identificador en el nombre (CA-3 …)."
  exit 1
fi
echo "Trazabilidad: todos los criterios de las especificaciones nuevas tienen test."
