#!/bin/bash
# ==============================================================================
# TESTE: Paridade raiz x .gost/rules.toml compilado (#42)
# ==============================================================================
# O compilado .gost/rules.toml deve ser copia fiel do catalogo de raiz
# (catalogo da propria camada), incluindo as severidades reclassificadas
# pela diretriz em camadas (GOST §17): KOLLONTAI-001, 002, 005, 011, 014
# e 015 em warn; as demais em error.
set -eo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ROOT_RULES="$REPO_DIR/rules.toml"
COMPILED_RULES="$REPO_DIR/.gost/rules.toml"

echo "=== [TEST] Paridade .gost/rules.toml x rules.toml (#42) ==="

FAILED=0

# 1. Ambos os catalogos existem
if [ -f "$ROOT_RULES" ] && [ -f "$COMPILED_RULES" ]; then
    echo "  [PASS] rules.toml e .gost/rules.toml presentes"
else
    echo "  [FAIL] catalogo de raiz ou compilado ausente"
    FAILED=1
fi

# 2. Paridade byte a byte
if cmp -s "$ROOT_RULES" "$COMPILED_RULES"; then
    echo "  [PASS] .gost/rules.toml identico a raiz (byte a byte)"
else
    echo "  [FAIL] .gost/rules.toml diverge da raiz"
    FAILED=1
fi

# 3. Severidades em camadas conferidas nos dois catalogos
if python3 -c '
import tomllib
for path in ["'$ROOT_RULES'", "'$COMPILED_RULES'"]:
    with open(path, "rb") as f:
        rules = tomllib.load(f).get("rules", {})
    assert len(rules) == 18, f"{path}: esperado 18 regras, obtido {len(rules)}"
    warn = {"KOLLONTAI-001", "KOLLONTAI-002", "KOLLONTAI-005",
            "KOLLONTAI-011", "KOLLONTAI-014", "KOLLONTAI-015"}
    for rid, data in rules.items():
        expected = "warn" if rid in warn else "error"
        sev = data.get("severity")
        assert sev == expected, f"{path}: {rid} severity={sev!r} != {expected!r}"
print("ok")
' > /dev/null; then
    echo "  [PASS] Severidades §17 conferem (6 warn, 12 error) na raiz e no compilado"
else
    echo "  [FAIL] Severidades §17 divergem do esperado"
    FAILED=1
fi

# 4. Mutante: severidade divergente no compilado e detectada
TMP_MUT="$(mktemp)"
trap 'rm -f "$TMP_MUT"' EXIT
sed '0,/severity = "warn"/s//severity = "error"/' "$COMPILED_RULES" > "$TMP_MUT"
if cmp -s "$ROOT_RULES" "$TMP_MUT"; then
    echo "  [FAIL] Mutante (severidade divergente) nao detectado"
    FAILED=1
else
    echo "  [PASS] Mutante (severidade divergente no compilado) detectado"
fi

if [ $FAILED -ne 0 ]; then
    echo "=== [RESULT] FALHA NA PARIDADE DO COMPILADO ==="
    exit 1
fi

echo "=== [RESULT] PARIDADE DO COMPILADO APROVADA ==="
exit 0
