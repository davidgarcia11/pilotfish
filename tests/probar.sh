#!/usr/bin/env bash
# Pruebas de Pilotfish: base del proyecto, hooks, comprobación de commits y elección de modelos.
set -euo pipefail

raiz="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

fallos=0
ok()    { printf '  \033[32m✓\033[0m %s\n' "$1"; }
falla() { printf '  \033[31m✗\033[0m %s\n' "$1"; fallos=$((fallos + 1)); }
comprueba() { if eval "$2"; then ok "$1"; else falla "$1"; fi; }

# mise falso: el hook pre-commit lo invoca para gitleaks.
mkdir -p "$tmp/bin"
printf '#!/bin/sh\nexit 0\n' > "$tmp/bin/mise"
chmod +x "$tmp/bin/mise"
export PATH="$tmp/bin:$PATH"

repo="$tmp/repo"
git init -q -b main "$repo"
cd "$repo"
git config user.email prueba@example.com
git config user.name Prueba

echo "pilotfish help"
ayuda="$("$raiz/bin/pilotfish")"
if grep -q "pilotfish scaffold" <<< "$ayuda"; then ok "la ayuda lista los comandos"; else falla "la ayuda lista los comandos"; fi
if grep -qE "set -|root=|usage" <<< "$ayuda"; then falla "la ayuda no muestra código"; else ok "la ayuda no muestra código"; fi

echo "pilotfish install"
casa_i="$tmp/casa-install"; mkdir -p "$casa_i/.claude"
printf '{\n  "model": "sonnet",\n  "hooks": {"Stop": []}\n}\n' > "$casa_i/.claude/settings.json"
HOME="$casa_i" "$raiz/bin/pilotfish" install > /dev/null
HOME="$casa_i" "$raiz/bin/pilotfish" install > /dev/null
ajustes="$casa_i/.claude/settings.json"
comprobar_ajustes() { python3 -c "import json,sys; d=json.load(open('$ajustes')); p=d['permissions']; sys.exit(0 if $1 else 1)"; }
if comprobar_ajustes "p['additionalDirectories'] == ['$raiz']"; then ok "Claude puede leer Pilotfish"; else falla "Claude puede leer Pilotfish"; fi
if comprobar_ajustes "p['deny'] == ['Edit(/$raiz/**)']"; then ok "Claude no puede editar Pilotfish"; else falla "Claude no puede editar Pilotfish"; fi
if comprobar_ajustes "d['model'] == 'sonnet' and 'Stop' in d['hooks']"; then ok "conserva los ajustes que había"; else falla "conserva los ajustes que había"; fi
if [ -L "$casa_i/.claude/skills/pilotfish" ] && [ -L "$casa_i/.local/bin/pilotfish" ]; then ok "enlaza la skill y el comando"; else falla "enlaza la skill y el comando"; fi

echo "prohibiciones de OpenCode"
casa_o="$tmp/casa-opencode"; mkdir -p "$casa_o/bin" "$casa_o/.config/opencode"
printf '#!/bin/sh\nexit 0\n' > "$casa_o/bin/opencode"; chmod +x "$casa_o/bin/opencode"
printf '{\n  "model": "deepseek/deepseek-flash",\n  "permission": {"bash": "ask"}\n}\n' > "$casa_o/.config/opencode/opencode.json"
HOME="$casa_o" PATH="$casa_o/bin:$PATH" "$raiz/bin/pilotfish" install > /dev/null
HOME="$casa_o" PATH="$casa_o/bin:$PATH" "$raiz/bin/pilotfish" install > /dev/null
oc="$casa_o/.config/opencode/opencode.json"
comprobar_oc() { python3 -c "import json,sys; d=json.load(open('$oc')); p=d['permission']; sys.exit(0 if $1 else 1)"; }
if comprobar_oc "p['bash'].get('git push origin main*') == 'deny' and p['bash'].get('mise run db:reset*') == 'deny' and p['bash'].get('gh pr merge *') == 'deny'"; then ok "OpenCode tiene las prohibiciones de Claude"; else falla "OpenCode tiene las prohibiciones de Claude"; fi
if comprobar_oc "p['read'].get('*.env') == 'deny' and p['read'].get('*.env.example') == 'allow'"; then ok "OpenCode no puede leer .env"; else falla "OpenCode no puede leer .env"; fi
if comprobar_oc "d['model'] == 'deepseek/deepseek-flash' and p['bash'].get('*') == 'ask'"; then ok "conserva la configuración de OpenCode que había"; else falla "conserva la configuración de OpenCode que había"; fi
cat > "$casa_o/bin/opencode" <<'FIN'
#!/bin/sh
[ "$1 $2" = "debug config" ] && exit 1
exit 0
FIN
rm "$oc"; printf '{"model": "x"}\n' > "$oc"
HOME="$casa_o" PATH="$casa_o/bin:$PATH" "$raiz/bin/pilotfish" install > "$tmp/oc-salida.txt"
if [ "$(cat "$oc")" = '{"model": "x"}' ] && grep -q "rejected" "$tmp/oc-salida.txt"; then ok "si OpenCode rechaza las reglas, deja su archivo como estaba"; else falla "si OpenCode rechaza las reglas, deja su archivo como estaba"; fi

echo "pilotfish scaffold"
"$raiz/bin/pilotfish" scaffold --forge github --services --runbook > "$tmp/salida.txt"
comprueba "crea los hooks de git" "[ -x .githooks/pre-commit ] && [ -x .githooks/commit-msg ]"
comprueba "configura core.hooksPath" "[ \"\$(git config core.hooksPath)\" = .githooks ]"
comprueba "crea CI, docs, compose, runbook y cliff.toml" "[ -f .github/workflows/ci.yml ] && [ -f docs/ARCHITECTURE.md ] && [ -f compose.yaml ] && [ -f docs/RUNBOOK.md ] && [ -f cliff.toml ]"
comprueba "crea los scripts de commits y de entorno por worktree" "[ -x scripts/comprobar-commits.sh ] && [ -x scripts/entorno-worktree.sh ]"
comprueba "el CI comprueba los commits de la PR" "grep -q comprobar-commits.sh .github/workflows/ci.yml"
comprueba "crea AGENTS.md y CLAUDE.md que lo importa" "[ -f AGENTS.md ] && grep -qx '@AGENTS.md' CLAUDE.md"
comprueba "excluye los archivos de los agentes" "git check-ignore -q AGENTS.md && git check-ignore -q CLAUDE.md && git check-ignore -q .claude/settings.json && git check-ignore -q .worktreeinclude"
comprueba "ignora .env.worktree" "git check-ignore -q .env.worktree && ! git check-ignore -q .env.example"
comprueba "copia lo local a los worktrees" "grep -qxF AGENTS.md .worktreeinclude && grep -qxF CLAUDE.md .worktreeinclude && grep -qxF .env .worktreeinclude"
comprueba "crea orca.yaml con los scripts de preparación y archivado" "grep -q '^scripts:' orca.yaml && grep -q '^  setup:' orca.yaml && grep -q '^  archive:' orca.yaml && grep -q 'mise run setup' orca.yaml && grep -q 'entorno-worktree.sh --borrar' orca.yaml"
comprueba "los agentes no pueden hacer merge" "python3 -c \"import json,sys; p=json.load(open('.claude/settings.json'))['permissions']; sys.exit(0 if 'Bash(gh pr merge *)' in p['deny'] and 'Bash(glab mr merge *)' in p['deny'] else 1)\""
comprueba "no muestra archivos de los agentes en git status" "! git status --porcelain | grep -qiE 'claude|agents|worktreeinclude'"
"$raiz/bin/pilotfish" scaffold --forge github > "$tmp/salida2.txt"
comprueba "es idempotente" "! grep -q Creados \"$tmp/salida2.txt\" && [ \"\$(grep -cxF AGENTS.md .git/info/exclude)\" = 1 ]"

echo "commit-msg"
git switch -q -c feat/mensajes
intenta() { git commit -q --allow-empty -m "$1" 2>/dev/null; }
comprueba "rechaza un mensaje sin formato" "! intenta 'mensaje sin formato'"
comprueba "rechaza un tipo en mayúscula" "! intenta 'Feat: algo'"
comprueba "acepta conventional commits" "intenta 'feat(api): añade endpoint'"
comprueba "acepta cambios incompatibles" "intenta 'fix(auth)!: corrige sesión'"
printf 'feat: con autoría\n\nCuerpo.\n\nCo-Authored-By: Asistente <a@example.com>\nAlgo-Session: https://example.com/x\n\nGenerated with [Herramienta](https://example.com)\n' |
  git commit -q --allow-empty -F -
comprueba "elimina trailers de autoría" "! git log -1 --format=%B | grep -qiE 'co-authored|session:|generated with'"

echo "comprobar-commits"
inicio=$(git rev-list --max-parents=0 HEAD)
comprueba "acepta un historial correcto" "bash scripts/comprobar-commits.sh $inicio..HEAD > /dev/null"
printf 'feat: saltándose el hook\n\nCo-authored-by: Claude <noreply@anthropic.com>\n' | git commit -q --allow-empty --no-verify -F -
comprueba "rechaza una firma de IA colada con --no-verify" "! bash scripts/comprobar-commits.sh $inicio..HEAD > /dev/null 2>&1"
git reset -q --hard HEAD~1
git commit -q --allow-empty --no-verify -m "cambios varios"
comprueba "rechaza un formato no válido colado con --no-verify" "! bash scripts/comprobar-commits.sh $inicio..HEAD > /dev/null 2>&1"
git reset -q --hard HEAD~1

echo "pre-commit: commits en main"
git switch -q -C main
intenta_commit() { git "$@" commit -q --allow-empty -m "chore: prueba" 2>/dev/null; }
comprueba "bloquea commits en main con historial" "! intenta_commit"
comprueba "bloquea un commit en main con opciones con espacios" "! intenta_commit -c 'user.name=Nombre Apellido'"
comprueba "bloquea un commit en main con git -C desde otra carpeta" "! (cd \"$tmp\" && intenta_commit -C \"$repo\")"
git init -q -b main "$tmp/nuevo"
comprueba "permite el commit inicial en main" "git -C \"$tmp/nuevo\" -c core.hooksPath=\"$repo/.githooks\" -c user.name=Prueba -c user.email=prueba@example.com commit -q --allow-empty -m 'chore: inicial'"
git switch -q -c feat/prueba
comprueba "permite commits en una rama" "intenta_commit"

echo "trazabilidad"
traz="$tmp/traz"; git init -q -b main "$traz"
tz() { git -C "$traz" -c user.name=Prueba -c user.email=prueba@example.com "$@"; }
trazar() { (cd "$traz" && bash "$raiz/plantillas/comun/scripts/trazabilidad.sh" "$@"); }
mkdir -p "$traz/docs/specs/001-vieja" "$traz/src"
printf -- '- **CA-1** (HU-1). Algo.\n' > "$traz/docs/specs/001-vieja/spec.md"
tz add -A; tz commit -q --no-verify -m "chore: inicio"
tz update-ref refs/remotes/origin/main HEAD
tz switch -q -c feat/011-nueva
mkdir -p "$traz/docs/specs/011-nueva"
printf -- '- **CA-1** (HU-1). Uno.\n- **CA-2** (HU-1). Dos.\n- **CA-10** (HU-2). Diez.\n' > "$traz/docs/specs/011-nueva/spec.md"
printf 'test("CA-10 hace diez", () => {});\n' > "$traz/src/nueva.test.ts"
tz add -A; tz commit -q --no-verify -m "feat: nueva"
comprueba "falla si un criterio de una especificación nueva no tiene test" "! trazar > \"$tmp/traz.txt\" 2>&1"
comprueba "dice qué criterios faltan" "grep -q 'para CA-1 ' \"$tmp/traz.txt\" && grep -q 'para CA-2 ' \"$tmp/traz.txt\""
comprueba "CA-10 no cuenta como test de CA-1" "! grep -q 'para CA-10 ' \"$tmp/traz.txt\""
printf 'test("CA-1 hace uno", () => {});\ntest("rechaza dos (CA-2)", () => {});\n' >> "$traz/src/nueva.test.ts"
tz commit -q --no-verify -am "test: uno y dos"
comprueba "pasa cuando todos los criterios tienen test" "trazar > /dev/null"
tz switch -q -c docs/vieja main
printf -- '- **CA-2** (HU-1). Otro.\n' >> "$traz/docs/specs/001-vieja/spec.md"
tz commit -q --no-verify -am "docs: retoca la vieja"
comprueba "no exige tests al retocar una especificación antigua" "trazar > /dev/null"

echo "trazabilidad: casos límite"
caso() {  # caso <nombre>: repositorio nuevo con base origin/main y rama feat/prueba
  local d="$tmp/caso-$1"; git init -q -b main "$d"
  git -C "$d" config user.name Prueba; git -C "$d" config user.email prueba@example.com
  printf '%s' "$d"
}
fija_base() { git -C "$1" add -A; git -C "$1" commit -q --no-verify --allow-empty -m "chore: base"; git -C "$1" update-ref refs/remotes/origin/main HEAD; git -C "$1" switch -q -c feat/prueba; }
guarda() { git -C "$1" add -A; git -C "$1" commit -q --no-verify -m "feat: prueba"; }
traza_en() { (cd "$1" && bash "$raiz/plantillas/comun/scripts/trazabilidad.sh" > /dev/null 2>&1); }
d=$(caso acento-spec); fija_base "$d"; mkdir -p "$d/docs/specs/001-acción"
printf -- '- **CA-1** Criterio\n' > "$d/docs/specs/001-acción/spec.md"; guarda "$d"
comprueba "rechaza un criterio sin test en una ruta con acento" "! traza_en \"$d\""
d=$(caso acento-test); fija_base "$d"; mkdir -p "$d/docs/specs/001" "$d/src"
printf -- '- **CA-1** Criterio\n' > "$d/docs/specs/001/spec.md"
printf 'test("CA-1 funciona", () => {});\n' > "$d/src/acción.test.ts"; guarda "$d"
comprueba "acepta un test en una ruta con acento" "traza_en \"$d\""
d=$(caso plano); fija_base "$d"; mkdir -p "$d/docs/specs/001"
printf -- '- CA-1. Criterio\n- **CA-2.** Otro\n' > "$d/docs/specs/001/spec.md"; guarda "$d"
comprueba "rechaza criterios sin test escritos sin negrita o con punto" "! traza_en \"$d\""
d=$(caso comentario); fija_base "$d"; mkdir -p "$d/docs/specs/001" "$d/src/test/resources"
printf -- '- **CA-1** Criterio\n' > "$d/docs/specs/001/spec.md"
printf '// CA-1 pendiente\ntest("otro comportamiento", () => {});\n' > "$d/src/a.test.ts"
printf '{"nota": "CA-1"}\n' > "$d/src/test/resources/datos.json"; guarda "$d"
comprueba "no acredita un criterio mencionado solo en comentarios o recursos" "! traza_en \"$d\""
d=$(caso renombrado); mkdir -p "$d/src"
for i in $(seq 30); do echo "// cabecera $i"; done > "$d/src/antes.test.ts"
printf 'test("CA-2 funciona", () => {});\n' >> "$d/src/antes.test.ts"; fija_base "$d"
git -C "$d" mv src/antes.test.ts src/despues.test.ts; sed -i 's/CA-2/CA-1/' "$d/src/despues.test.ts"
mkdir -p "$d/docs/specs/001"; printf -- '- **CA-1** Criterio\n' > "$d/docs/specs/001/spec.md"; guarda "$d"
comprueba "acepta un test renombrado y actualizado para el criterio" "traza_en \"$d\""

d=$(caso base-inexistente); fija_base "$d"; mkdir -p "$d/docs/specs/001"
printf -- '- **CA-1** Criterio\n' > "$d/docs/specs/001/spec.md"; guarda "$d"
comprueba "falla si la base no existe, en vez de aprobar" "! (cd \"$d\" && bash \"$raiz/plantillas/comun/scripts/trazabilidad.sh\" no-existe > /dev/null 2>&1)"
d=$(caso comentario-final); fija_base "$d"; mkdir -p "$d/docs/specs/001" "$d/src"
printf -- '- **CA-1** Criterio\n' > "$d/docs/specs/001/spec.md"
printf 'test("otro comportamiento", () => {}); // CA-1 pendiente\n' > "$d/src/a.test.ts"; guarda "$d"
comprueba "no acredita un criterio en un comentario al final de una línea" "! traza_en \"$d\""
d=$(caso comentario-bloque); fija_base "$d"; mkdir -p "$d/docs/specs/001" "$d/src"
printf -- '- **CA-1** Criterio\n' > "$d/docs/specs/001/spec.md"
printf '/*\nCA-1 pendiente\n*/\ntest("otro comportamiento", () => {});\n' > "$d/src/a.test.ts"; guarda "$d"
comprueba "no acredita un criterio dentro de un comentario de bloque" "! traza_en \"$d\""
d=$(caso url); fija_base "$d"; mkdir -p "$d/docs/specs/001" "$d/src"
printf -- '- **CA-1** Criterio\n' > "$d/docs/specs/001/spec.md"
printf 'test("abre http://ejemplo.com CA-1", () => {});\n' > "$d/src/a.test.ts"; guarda "$d"
comprueba "una URL en el nombre del test no se toma por comentario" "traza_en \"$d\""
d=$(caso grande); fija_base "$d"; mkdir -p "$d/docs/specs/001" "$d/src"
printf -- '- **CA-1** Criterio\n' > "$d/docs/specs/001/spec.md"
{ printf 'test("CA-1 primero", () => {});\n'; for i in $(seq 4000); do echo "const relleno$i = 'xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx';"; done; } > "$d/src/grande.test.ts"; guarda "$d"
comprueba "encuentra el criterio en un test grande (sin falsos fallos por tuberías cortadas)" "traza_en \"$d\""

echo "plantillas de calidad y mutación"
toml_tiene() { python3 -c "import sys,tomllib; t=tomllib.load(open(sys.argv[1],'rb'))['tasks'][sys.argv[2]]; r=t['run']; r=' '.join(r) if isinstance(r,list) else r; sys.exit(0 if sys.argv[3] in r else 1)" "$@"; }
comprueba "calidad-node ejecuta la trazabilidad" "toml_tiene \"$raiz/plantillas/tareas/calidad-node.toml\" calidad scripts/trazabilidad.sh"
comprueba "calidad-node repite en orden aleatorio los tests afectados con umbral de cobertura" "toml_tiene \"$raiz/plantillas/tareas/calidad-node.toml\" calidad '--sequence.shuffle' && toml_tiene \"$raiz/plantillas/tareas/calidad-node.toml\" calidad '--coverage.thresholds.lines=' && toml_tiene \"$raiz/plantillas/tareas/calidad-node.toml\" calidad '--passWithNoTests'"
comprueba "mutacion-node ejecuta Stryker" "toml_tiene \"$raiz/plantillas/tareas/mutacion-node.toml\" mutacion 'stryker run'"
comprueba "la configuración de Stryker usa Vitest y corta por debajo del umbral" "python3 -c \"import json,sys; c=json.load(open('$raiz/plantillas/opcional/mutacion/stryker.config.json')); sys.exit(0 if c['testRunner']=='vitest' and c['thresholds']['break'] else 1)\""
mut="$tmp/mut"; git init -q -b main "$mut"
(cd "$mut" && "$raiz/bin/pilotfish" scaffold --forge github --mutacion > /dev/null)
comprueba "scaffold --mutacion añade la configuración y la CI nocturna" "[ -f \"$mut/stryker.config.json\" ] && grep -q schedule \"$mut/.github/workflows/mutacion.yml\""
comprueba "sin --mutacion no se añade" "[ ! -f stryker.config.json ]"
mutg="$tmp/mutg"; git init -q -b main "$mutg"
comprueba "scaffold --mutacion con GitLab se rechaza sin copiar nada" "! (cd \"$mutg\" && \"$raiz/bin/pilotfish\" scaffold --forge gitlab --mutacion > /dev/null 2>&1) && [ -z \"\$(ls -A \"$mutg\" | grep -v '^.git$')\" ]"
comprueba "la mutación nocturna guarda el informe incremental entre ejecuciones" "grep -q 'actions/cache@v6' \"$mut/.github/workflows/mutacion.yml\" && grep -q 'stryker-incremental.json' \"$mut/.github/workflows/mutacion.yml\""

echo "pilotfish doctor"
printf '[tasks.setup]\nrun = "true"\n\n[tasks.check]\nrun = "true"\n\n[tasks.calidad]\nrun = "scripts/trazabilidad.sh"\n' > mise.toml
doctor() { "$raiz/bin/pilotfish" doctor > "$tmp/doctor.txt" 2>&1; }
comprueba "pasa en un proyecto que cumple el estándar" "doctor"
cp .githooks/pre-commit "$tmp/pre-commit"; printf '#!/bin/sh\nexit 0\n' > .githooks/pre-commit
comprueba "falla sin la guarda de main en el pre-commit" "! doctor && grep -q \"✗.*pre-commit\" \"$tmp/doctor.txt\""
cp "$tmp/pre-commit" .githooks/pre-commit
mkdir -p .claude/hooks; touch .claude/hooks/no-commit-main.sh
comprueba "falla si sigue el hook antiguo de los agentes" "! doctor && grep -q \"✗.*no-commit-main\" \"$tmp/doctor.txt\""
rm -r .claude/hooks
sed -i 's/tasks.calidad/tasks.otra/' mise.toml
comprueba "falla sin la tarea calidad" "! doctor && grep -q \"✗.*calidad\" \"$tmp/doctor.txt\""
rm mise.toml
printf '[tasks]\nsetup = "true"\ncheck = "true"\ncalidad = "scripts/trazabilidad.sh"\n' > mise.toml
comprueba "acepta las tareas de mise en tabla compacta" "doctor"
cp .githooks/commit-msg "$tmp/commit-msg"; printf '#!/bin/sh\nexit 0\n' > .githooks/commit-msg
comprueba "falla si commit-msg acepta cualquier mensaje" "! doctor && grep -q \"✗.*commit-msg\" \"$tmp/doctor.txt\""
cp "$tmp/commit-msg" .githooks/commit-msg
printf '#!/bin/sh\n# main | master\nexit 0\n' > .githooks/pre-commit
comprueba "falla si la guarda de main solo está en un comentario" "! doctor && grep -q \"✗.*pre-commit\" \"$tmp/doctor.txt\""
cp "$tmp/pre-commit" .githooks/pre-commit
cp .github/workflows/ci.yml "$tmp/ci.yml"
printf 'name: CI\non: push\njobs:\n  nada:\n    runs-on: ubuntu-latest\n    steps:\n      - run: "true"\n# mise run check\n# mise run calidad\n# comprobar-commits.sh\n' > .github/workflows/ci.yml
comprueba "falla si la CI solo menciona las comprobaciones en comentarios" "! doctor && grep -q \"✗.*CI\" \"$tmp/doctor.txt\""
cp "$tmp/ci.yml" .github/workflows/ci.yml
comprueba "vuelve a pasar con todo restaurado" "doctor"
comprueba "avisa de que la CI se comprueba por heurística" "grep -qi heuristic \"$tmp/doctor.txt\""
printf 'include:\n  - local: ci/comun.yml\n' > .gitlab-ci.yml
comprueba "avisa si GitLab usa include, que doctor no sigue" "doctor; grep -q \"!.*include\" \"$tmp/doctor.txt\""
rm .gitlab-ci.yml
rm mise.toml

echo "entorno por worktree"
falso="$tmp/falso"; mkdir -p "$falso"; export SQL_LOG="$tmp/sql.log"
cat > "$falso/docker" <<'FIN'
#!/bin/sh
case "$*" in
  *"ps -q"*) echo contenedor ;;
  *psql*) for a; do ultimo=$a; done; echo "$ultimo" >> "$SQL_LOG" ;;
esac
FIN
chmod +x "$falso/docker"
printf 'POSTGRES_USER=app\nPOSTGRES_PASSWORD=clave\nPOSTGRES_DB=app\nPOSTGRES_PORT=5432\n' > .env
PATH="$falso:$PATH" bash scripts/entorno-worktree.sh > /dev/null
comprueba "la copia principal usa sus bases de siempre" "grep -q '/app\$' .env.worktree && grep -q 'app_test:app_test@127.0.0.1:5432/app_test\$' .env.worktree"
comprueba "la copia principal conserva los puertos de .env" "! grep -qE '^(PORT|E2E_PORT)=' .env.worktree"
comprueba "la copia principal no se puede borrar" "! PATH=\"$falso:\$PATH\" bash scripts/entorno-worktree.sh --borrar 2>/dev/null"
preparar() { (cd "$1" && cp "$repo/.env" .env && PATH="$falso:$PATH" bash "$repo/scripts/entorno-worktree.sh" "${@:2}" > /dev/null); }
git worktree add -q "$tmp/Tarea-Uno" -b tarea-uno
preparar "$tmp/Tarea-Uno"
wt="$tmp/Tarea-Uno/.env.worktree"
comprueba "un worktree tiene bases propias acabadas en _test" "grep -qE '/app_wt_tarea_uno_[0-9a-f]{6}\$' '$wt' && grep -qE '/app_wt_tarea_uno_[0-9a-f]{6}_test\$' '$wt'"
comprueba "las bases de tests son del rol de tests" "grep -qE 'CREATE DATABASE \"app_wt_tarea_uno_[0-9a-f]{6}_test\" OWNER \"app_test\"' \"\$SQL_LOG\""
comprueba "un worktree tiene puertos propios" "grep -qE '^PORT=3[0-9]+\$' '$wt' && grep -qE '^E2E_PORT=4[0-9]+\$' '$wt'"
preparar "$tmp/Tarea-Uno" --borrar
comprueba "al borrar un worktree se borran solo sus bases" "grep -qE 'DROP DATABASE IF EXISTS \"app_wt_tarea_uno_[0-9a-f]{6}_test\"' \"\$SQL_LOG\" && ! grep -qE 'DROP DATABASE IF EXISTS \"app(_test)?\"' \"\$SQL_LOG\" && [ ! -f '$wt' ]"
git worktree remove --force "$tmp/Tarea-Uno"

: > "$SQL_LOG"
git worktree add -q "$tmp/test" -b rama-test
preparar "$tmp/test"; preparar "$tmp/test" --borrar
comprueba "un worktree llamado test no toca la base de tests principal" "! grep -qE '(CREATE|DROP) DATABASE (IF EXISTS )?\"app(_test)?\"' \"\$SQL_LOG\""
git worktree remove --force "$tmp/test"

mkdir -p "$tmp/a" "$tmp/b"
git worktree add -q "$tmp/a/tarea" -b tarea-a
git worktree add -q "$tmp/b/tarea" -b tarea-b
preparar "$tmp/a/tarea"; preparar "$tmp/b/tarea"
comprueba "dos carpetas con el mismo nombre no comparten bases" "[ \"\$(grep ^DATABASE_URL '$tmp/a/tarea/.env.worktree')\" != \"\$(grep ^DATABASE_URL '$tmp/b/tarea/.env.worktree')\" ]"
git worktree remove --force "$tmp/a/tarea"; git worktree remove --force "$tmp/b/tarea"

: > "$SQL_LOG"
PATH="$falso:$PATH" bash scripts/entorno-worktree.sh > /dev/null
git worktree add -q "$tmp/otro" -b otro
comprueba "con GIT_DIR heredado la copia principal sigue protegida" "! GIT_DIR=\"$repo/.git/worktrees/otro\" PATH=\"$falso:\$PATH\" bash scripts/entorno-worktree.sh --borrar 2>/dev/null && [ -f .env.worktree ] && ! grep -q DROP \"\$SQL_LOG\""
git worktree remove --force "$tmp/otro"

echo "elección de modelos"
casa="$tmp/casa"; mkdir -p "$casa/.claude" "$casa/agentes"
printf '#!/bin/sh\nexit 0\n' > "$casa/agentes/claude"
cat > "$casa/agentes/opencode" <<'FIN'
#!/bin/sh
[ "$1 $2" = "models deepseek" ] && printf 'deepseek/deepseek-flash\ndeepseek/deepseek-v4-pro\n'
exit 0
FIN
chmod +x "$casa/agentes/claude" "$casa/agentes/opencode"
eleccion() {  # eleccion <rol> [args…] → agente:modelo, o «paused»
  local papel="$1"; shift
  HOME="$casa" PATH="$casa/agentes:/usr/bin:/bin" PILOTFISH_CONFIG="$casa/team.toml" \
    python3 -I "$raiz/lib/team.py" --root "$raiz" --json "$@" |
    python3 -c "import json,sys; d=json.load(sys.stdin)['roles']['$papel']; print('paused' if d['status']=='paused' else d['agent']+':'+d['model'])"
}
touch "$casa/.claude/.credentials.json"
comprueba "solo Claude: el desarrollador usa Sonnet" "[ \"\$(eleccion developer)\" = claude:sonnet ]"
comprueba "solo Claude: planificar usa Opus" "[ \"\$(eleccion plan)\" = claude:opus ]"
mkdir -p "$casa/.local/share/opencode"; echo '{"deepseek":{"type":"api","key":"x"}}' > "$casa/.local/share/opencode/auth.json"
comprueba "con DeepSeek: el desarrollador usa DeepSeek Flash" "[ \"\$(eleccion developer)\" = opencode:deepseek/deepseek-flash ]"
comprueba "con DeepSeek: el revisor es de otro proveedor" "[ \"\$(eleccion reviewer)\" = claude:sonnet ]"
comprueba "Claude sin uso: seguridad pasa a DeepSeek Pro" "[ \"\$(eleccion security --without claude)\" = opencode:deepseek/deepseek-v4-pro ]"
comprueba "Claude y DeepSeek sin uso: seguridad se pausa" "[ \"\$(eleccion security --without claude,deepseek)\" = paused ]"
comprueba "--without repetido suma las exclusiones" "[ \"\$(eleccion security --without claude --without deepseek)\" = paused ]"
printf '[tiers]\nstrong = ["claude:opus"]\n[rules]\nwhen_tier_exhausted = "downgrade"\n' > "$casa/team.toml"
comprueba "Claude sin uso y «downgrade»: seguridad baja al nivel estándar" "[ \"\$(eleccion security --without claude)\" = opencode:deepseek/deepseek-v4-pro ]"
printf '[tiers]\nbudget = ["opencode:deepseek/deepseek-chat", "claude:sonnet"]\n' > "$casa/team.toml"
comprueba "salta un modelo que OpenCode no ofrece" "[ \"\$(eleccion developer)\" = claude:sonnet ]"
modo() { HOME="$casa" PATH="$casa/agentes:/usr/bin:/bin" PILOTFISH_CONFIG="$casa/team.toml" python3 -I "$raiz/lib/team.py" --root "$raiz" --json | python3 -c "import json,sys; print(json.load(sys.stdin)['team_mode'])"; }
: > "$casa/team.toml"
comprueba "por defecto el coordinador pregunta el modo de equipo" "[ \"\$(modo)\" = ask ]"
printf '[rules]\nteam_mode = "minimal"\n' > "$casa/team.toml"
comprueba "el modo de equipo se puede fijar en la configuración" "[ \"\$(modo)\" = minimal ]"
printf '[rules]\nteam_mode = "todo"\n' > "$casa/team.toml"
comprueba "rechaza un modo de equipo que no existe" "! modo 2>/dev/null"
echo "equipo por proyecto"
proyecto="$tmp/proyecto"; git init -q -b main "$proyecto"
pf() { (cd "$proyecto" && HOME="$casa" PATH="$casa/agentes:/usr/bin:/bin" PILOTFISH_CONFIG="$casa/team.toml" python3 -I "$raiz/lib/team.py" --root "$raiz" "$@"); }
pf_rol() { pf --json | python3 -c "import json,sys; d=json.load(sys.stdin)['roles']['$1']; print(d['agent']+':'+d['model'])"; }
: > "$casa/team.toml"
comprueba "detecta los modelos de OpenCode de cada proveedor conectado" "pf --detect --json | python3 -c \"import json,sys; d=json.load(sys.stdin); sys.exit(0 if 'opencode:deepseek/deepseek-v4-pro' in d['available'] and 'claude:opus' in d['available'] else 1)\""
comprueba "la vista previa de un punto de partida no guarda nada" "pf --preset ahorro > /dev/null && [ ! -f '$proyecto/.pilotfish.toml' ]"
pf --save --preset saving > /dev/null
comprueba "aplicar un punto de partida lo guarda en el proyecto" "grep -q 'reviewer = \"budget\"' '$proyecto/.pilotfish.toml' && [ \"\$(pf_rol plan)\" = claude:sonnet ]"
pf --save --role security=claude:opus,opencode:deepseek/deepseek-v4-pro --mode minimal --effort qa=low > /dev/null
comprueba "cambiar un papel conserva el resto" "[ \"\$(pf_rol security)\" = claude:opus ] && grep -q 'reviewer = \"budget\"' '$proyecto/.pilotfish.toml'"
comprueba "guarda el modo de equipo y el esfuerzo" "pf --json | python3 -c \"import json,sys; d=json.load(sys.stdin); sys.exit(0 if d['team_mode']=='minimal' and d['roles']['qa']['effort']=='low' else 1)\""
printf '[roles]\nplan = "budget"\n' > "$casa/team.toml"
comprueba "el proyecto manda sobre las preferencias del usuario" "[ \"\$(pf_rol plan)\" = claude:sonnet ]"
comprueba "rechaza un papel que no existe" "! pf --save --role arquitecto=strong 2>/dev/null"
comprueba "rechaza un modelo sin agente" "! pf --save --role qa=deepseek-flash 2>/dev/null"
git -C "$proyecto" -c user.name=Prueba -c user.email=prueba@example.com commit -q --allow-empty --no-verify -m "chore: inicio"
git -C "$proyecto" worktree add -q "$tmp/proyecto-wt" -b otra
comprueba "un worktree usa la configuración de su copia principal" "[ \"\$( (cd '$tmp/proyecto-wt' && HOME='$casa' PATH='$casa/agentes:/usr/bin:/bin' PILOTFISH_CONFIG='$casa/team.toml' python3 -I '$raiz/lib/team.py' --root '$raiz' --json) | python3 -c \"import json,sys; print(json.load(sys.stdin)['team_mode'])\")\" = minimal ]"
rm "$proyecto/.pilotfish.toml"
printf '3\n\nnecessary\n' | pf --interactive > /dev/null
comprueba "el asistente guarda el punto de partida y el modo elegidos" "grep -q 'reviewer = \"budget\"' '$proyecto/.pilotfish.toml' && grep -q 'team_mode = \"necessary\"' '$proyecto/.pilotfish.toml'"

printf '[roles]\nsecurity = ["claude:opus"]\n' > "$casa/team.toml"
comprueba "un papel con lista propia la respeta" "[ \"\$(eleccion security --without claude)\" = paused ]"

echo
if [ "$fallos" -eq 0 ]; then echo "Todo correcto."; else echo "$fallos comprobaciones fallidas."; exit 1; fi
