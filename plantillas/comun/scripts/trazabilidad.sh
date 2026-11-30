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

if ! git rev-parse --verify -q "$base^{commit}" >/dev/null || ! git merge-base "$base" HEAD >/dev/null 2>&1; then
  echo "Trazabilidad: la base $base no existe o no comparte historia con la rama (en la CI, descarga la historia completa: fetch-depth: 0)." >&2
  exit 2
fi

# Rutas de los cambios de la rama, sin entrecomillar ni escapar (tildes, espacios…). Se
# escriben en un archivo para que un fallo de git no se confunda con «no hay cambios».
lista=$(mktemp)
trap 'rm -f "$lista"' EXIT
cambios() { git -c core.quotePath=false diff -z --name-only --diff-filter="$1" "$base...HEAD" > "$lista"; }

especificaciones=()
cambios A
while IFS= read -r -d '' ruta; do
  [[ $ruta == docs/specs/*/spec.md ]] && especificaciones+=("$ruta")
done < "$lista"
if [ "${#especificaciones[@]}" -eq 0 ]; then
  echo "Trazabilidad: ninguna especificación nueva en la rama."
  exit 0
fi

tests=()
cambios AMR
while IFS= read -r -d '' ruta; do
  [[ $ruta =~ $patron_tests ]] && tests+=("$ruta")
done < "$lista"

# Código del test sin comentarios: bloques /* … */, y desde //, # o -- precedidos de espacio
# o al principio de la línea (así `http://…` dentro de un string no se toma por comentario).
sin_comentarios() {
  awk '{
    linea = $0; salida = ""
    while (length(linea) > 0) {
      if (en_bloque) {
        i = index(linea, "*/"); if (i == 0) { linea = "" } else { linea = substr(linea, i + 2); en_bloque = 0 }
      } else {
        i = index(linea, "/*"); if (i == 0) { salida = salida linea; linea = "" }
        else { salida = salida substr(linea, 1, i - 1); linea = substr(linea, i + 2); en_bloque = 1 }
      }
    }
    print salida
  }' "$1" | sed -E 's/(^|[[:space:]])(\/\/|#|--).*$//'
}

tiene_test() {
  local id="$1" archivo
  for archivo in "${tests[@]+"${tests[@]}"}"; do
    sin_comentarios "$archivo" | grep -w -- "$id" >/dev/null && return 0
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
  echo "Trazabilidad: $faltan criterio(s) sin test. Añade el identificador al test que demuestra cada criterio, por convención en su nombre (CA-3 …)."
  exit 1
fi
echo "Trazabilidad: todos los criterios de las especificaciones nuevas tienen test."
