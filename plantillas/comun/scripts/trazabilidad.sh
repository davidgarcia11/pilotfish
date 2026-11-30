#!/usr/bin/env bash
# Trazabilidad de los criterios de aceptación: cada `CA-n` de una especificación nueva en la
# rama (docs/specs/*/spec.md añadida respecto a la base) aparece en al menos un test que
# también cambia en la rama. Solo cuentan los tests de la rama porque `CA-1` existe en todas
# las especificaciones; y solo las especificaciones nuevas, para que retocar una antigua no
# exija tests.
#
# Uso: scripts/trazabilidad.sh [base]   (base: $BASE_REF o, si no, origin/main)
# Los archivos de test se reconocen por PATRON_TESTS (expresión regular extendida).
set -euo pipefail

base="${1:-${BASE_REF:-origin/main}}"
patron_tests="${PATRON_TESTS:-(^|/)(tests?|__tests__)/|[._-](test|spec)\.[^/]+$|_test\.go$|(^|/)test_[^/]+\.py$}"

especificaciones=$(git diff --name-only --diff-filter=A "$base...HEAD" -- 'docs/specs/*/spec.md')
if [ -z "$especificaciones" ]; then
  echo "Trazabilidad: ninguna especificación nueva en la rama."
  exit 0
fi
tests=$(git diff --name-only --diff-filter=AM "$base...HEAD" | grep -E "$patron_tests" || true)

tiene_test() {
  local id="$1" archivo
  while IFS= read -r archivo; do
    [ -n "$archivo" ] && grep -qw -- "$id" "$archivo" && return 0
  done <<<"$tests"
  return 1
}

faltan=0
while IFS= read -r especificacion; do
  while IFS= read -r id; do
    [ -n "$id" ] || continue
    if ! tiene_test "$id"; then
      echo "Falta test para $id ($especificacion)"
      faltan=$((faltan + 1))
    fi
  done < <(grep -oE '\*\*CA-[0-9]+\*\*' "$especificacion" | tr -d '*' | sort -u -V)
done <<<"$especificaciones"

if [ "$faltan" -gt 0 ]; then
  echo "Trazabilidad: $faltan criterio(s) sin test. El test que demuestra un criterio lleva su identificador en el nombre (CA-3 …)."
  exit 1
fi
echo "Trazabilidad: todos los criterios de las especificaciones nuevas tienen test."
