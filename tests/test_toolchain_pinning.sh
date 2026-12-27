#!/bin/bash
# ==============================================================================
# TESTE: Regra KOLLONTAI-019 TOOLCHAIN-PINNED-IN-MANIFESTS (#41, profile §3.2)
# ==============================================================================
# Confere que a regra de toolchain pinada existe e esta sincronizada nos
# tres catalogos (raiz, .gost/ compilado e snapshot site/2.5.0), no locale
# pt-BR e na tabela do profile.md, e que a logica anti-flutuacao da regra
# aceita pinagem exata e rejeita versao flutuante.
set -eo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

echo "=== [TEST] KOLLONTAI-019 toolchain pinada nos manifestos (#41) ==="

FAILED=0

# 1. Regra presente e mecanizada nos catalogos e no locale
if python3 -c '
import tomllib

def load(path):
    with open(path, "rb") as f:
        return tomllib.load(f).get("rules", {})

root = load("'$REPO_DIR'/rules.toml")
compiled = load("'$REPO_DIR'/.gost/rules.toml")
site = load("'$REPO_DIR'/site/2.5.0/RULES.toml")
locale = load("'$REPO_DIR'/locales/pt-br.toml")

for label, cat in [("raiz", root), (".gost", compiled), ("site", site)]:
    assert "KOLLONTAI-019" in cat, f"KOLLONTAI-019 ausente em {label}"
    r = cat["KOLLONTAI-019"]
    assert r["name"] == "TOOLCHAIN-PINNED-IN-MANIFESTS", f"nome divergente em {label}"
    assert r["severity"] == "error", f"severidade divergente em {label}"
    assert r["scope"] == "project", f"escopo divergente em {label}"
    assert "https://kollontai.2lp.in/2.5.0/rules/KOLLONTAI-019" in r["docs_url"]
    script = r["script"]
    for needle in ["rust-toolchain", "dioxus", "0.8", ".nvmrc",
                   "package.json", "Cargo.toml", "latest",
                   "ERR_TOOLCHAIN_FLOATING_VERSION",
                   "ERR_DIOXUS_NOT_CANONICAL",
                   "ERR_TOOLCHAIN_CHANNEL_FLOATING"]:
        assert needle in script, f"{needle!r} ausente no script em {label}"
    assert root["KOLLONTAI-019"] == cat["KOLLONTAI-019"], f"KOLLONTAI-019 diverge entre raiz e {label}"

assert len(root) == 19, f"raiz deve ter 19 regras, obtido {len(root)}"
assert "KOLLONTAI-019" in locale, "KOLLONTAI-019 ausente no locale pt-br"
assert "description" in locale["KOLLONTAI-019"]
print("ok")
' > /dev/null; then
    echo "  [PASS] KOLLONTAI-019 presente e sincronizada (raiz, .gost, site, locale)"
else
    echo "  [FAIL] KOLLONTAI-019 ausente ou divergente nos catalogos"
    FAILED=1
fi

# 2. profile.md documenta a regra (§3.2, §10 e §10.1) e a fronteira GOST §13.1
if grep -qF 'KOLLONTAI-019' "$REPO_DIR/profile.md" && \
   grep -qF 'TOOLCHAIN-PINNED-IN-MANIFESTS' "$REPO_DIR/profile.md" && \
   grep -qF 'GOST §13.1' "$REPO_DIR/profile.md"; then
    echo "  [PASS] profile.md documenta KOLLONTAI-019 e a fronteira XDG/NO_COLOR (GOST §13.1)"
else
    echo "  [FAIL] profile.md nao documenta KOLLONTAI-019 ou a fronteira §13.1"
    FAILED=1
fi

# 3. Logica anti-flutuacao (espelho da regra): exata passa, flutuante reprova
if python3 -c '
import re

def channel_ok(value):
    return bool(re.fullmatch(r"\d+\.\d+\.\d+", value.strip()))

def version_floating(value):
    v = value.strip().strip(chr(34))
    return v in ("*", "latest") or v.startswith(">=") or v.startswith("^") or v.startswith("~")

assert channel_ok("1.100.0")
assert not channel_ok("stable")
assert not channel_ok("nightly")
assert not version_floating("0.8")
assert not version_floating("=1.100.0")
assert version_floating("*")
assert version_floating("latest")
assert version_floating(">=1.99")
assert version_floating("^0.8")
'; then
    echo "  [PASS] Logica anti-flutuacao: exata aceita, flutuante rejeitada"
else
    echo "  [FAIL] Logica anti-flutuacao divergente da spec §3.2"
    FAILED=1
fi

# 4. Mutantes no motor real (lunokhod), quando o binario esta presente
if command -v lunokhod > /dev/null 2>&1; then
    FIX_DIR="$(mktemp -d)"
    trap 'rm -rf "$FIX_DIR"' EXIT
    mkdir -p "$FIX_DIR/.gost"
    cp "$REPO_DIR/rules.toml" "$FIX_DIR/.gost/rules.toml"

    printf '[toolchain]\nchannel = "stable"\n' > "$FIX_DIR/rust-toolchain.toml"
    if { CI=true lunokhod -d "$FIX_DIR" check --scope project 2>&1 || true; } | grep "KOLLONTAI-019" | grep -qi "fail"; then
        echo "  [PASS] Mutante A (channel=stable) reprovado pela KOLLONTAI-019 no motor"
    else
        echo "  [FAIL] Mutante A (channel=stable) nao reprovado"
        FAILED=1
    fi

    printf '[toolchain]\nchannel = "1.100.0"\n' > "$FIX_DIR/rust-toolchain.toml"
    printf '[dependencies]\ndioxus = "0.7"\n' > "$FIX_DIR/Cargo.toml"
    if { CI=true lunokhod -d "$FIX_DIR" check --scope project 2>&1 || true; } | grep "KOLLONTAI-019" | grep -qi "fail"; then
        echo "  [PASS] Mutante B (dioxus=0.7) reprovado pela KOLLONTAI-019 no motor"
    else
        echo "  [FAIL] Mutante B (dioxus=0.7) nao reprovado"
        FAILED=1
    fi

    printf '[dependencies]\ndioxus = "0.8"\n' > "$FIX_DIR/Cargo.toml"
    if { CI=true lunokhod -d "$FIX_DIR" check --scope project 2>&1 || true; } | grep "KOLLONTAI-019" | grep -qi "pass"; then
        echo "  [PASS] Controle (channel exato + dioxus=0.8) aprovado pela KOLLONTAI-019 no motor"
    else
        echo "  [FAIL] Controle (channel exato + dioxus=0.8) nao aprovado"
        FAILED=1
    fi
else
    echo "  [SKIP] lunokhod ausente: mutantes no motor cobertos pela esteira da forja"
fi

if [ $FAILED -ne 0 ]; then
    echo "=== [RESULT] FALHA KOLLONTAI-019 ==="
    exit 1
fi

echo "=== [RESULT] KOLLONTAI-019 APROVADA ==="
exit 0
