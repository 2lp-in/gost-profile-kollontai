#!/bin/bash
set -eo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DELIVERY="$REPO_DIR/.gost/delivery.toml"
WORKFLOW="$REPO_DIR/.github/workflows/ci.yml"
FORGEJO="$REPO_DIR/.forgejo/workflows/ci.yml"

echo "=== [TEST] Contrato ci_ready da publicação do site (Ticket #46, GOST §10.9) ==="

check_all() {
    local delivery="$1" workflow="$2" forgejo="$3"
    local failed=0

    # 1. delivery.toml: interruptor declarativo da frente [sites]
    grep -qF 'name = "kollontai"' "$delivery" || failed=1
    grep -qF 'domain = "kollontai.2lp.in"' "$delivery" || failed=1
    grep -qF 'manifest_url = "https://github.com/lumenpink/gost-profile-kollontai/releases/latest/download/ci-manifest.json"' "$delivery" || failed=1
    grep -qF 'target = "cloudflare-pages"' "$delivery" || failed=1
    grep -qF 'dir = "site"' "$delivery" || failed=1

    # 2. Gatilho de publicação só em tag v* e jobs da cadeia presentes
    grep -qF "tags:" "$workflow" || failed=1
    grep -qF -- "- 'v*'" "$workflow" || failed=1
    grep -qF "publish-site:" "$workflow" || failed=1
    grep -qF "notify:" "$workflow" || failed=1
    grep -qF "needs: [test, publish-site]" "$workflow" || failed=1
    grep -qF "startsWith(github.ref, 'refs/tags/v')" "$workflow" || failed=1

    # 3. Bundle do site publicado na release da tag + descritor (location + sha256)
    grep -qF "tar -czf site.tar.gz -C site ." "$workflow" || failed=1
    grep -qF 'gh release upload "$REL" site.tar.gz --clobber' "$workflow" || failed=1
    grep -qF "sha256:" "$workflow" || failed=1
    grep -qF "descriptors/site.tar.gz.json" "$workflow" || failed=1

    # 4. notify canônico (gossnab#112/#120/#124): manifesto, latest estável, OIDC, skip verde
    grep -qF "jq -s '{repo:" "$workflow" || failed=1
    grep -qF "ci-manifest.json" "$workflow" || failed=1
    grep -qF "gh release upload latest ci-manifest.json --clobber" "$workflow" || failed=1
    grep -qF "gh release edit latest --draft=false --prerelease=false" "$workflow" || failed=1
    grep -qF "id-token: write" "$workflow" || failed=1
    grep -qF "ACTIONS_ID_TOKEN_REQUEST_TOKEN" "$workflow" || failed=1
    grep -qF 'audience=${{ vars.GOSSNAB_AUDIENCE }}' "$workflow" || failed=1
    grep -qF "vars.GOSSNAB_URL != ''" "$workflow" || failed=1
    grep -qF "vars.GOSSNAB_AUDIENCE != ''" "$workflow" || failed=1
    grep -qF '"${{ vars.GOSSNAB_URL }}/api/v1/webhooks/github"' "$workflow" || failed=1
    grep -qF "X-GitHub-Event: ci_ready" "$workflow" || failed=1

    # 5. Desacoplamento e higiene de segredos: nenhum endereço de infra
    #    hardcoded e nenhum segredo além do GITHUB_TOKEN do próprio run
    if grep -qF "gossnab.2lp.in" "$workflow" || grep -qF "gambi.2lp.in" "$workflow"; then
        failed=1
    fi
    if grep -oF "secrets." "$workflow" >/dev/null && grep "secrets\." "$workflow" | grep -vqF "secrets.GITHUB_TOKEN"; then
        failed=1
    fi
    if grep -qE "release create latest .*--prerelease( |$)" "$workflow"; then
        failed=1
    fi

    # 6. Caminho velho preservado até a prova de aceite (remoção é ciclo posterior)
    grep -qF "deploy-site:" "$forgejo" || failed=1
    grep -qF "cccp package upload site" "$forgejo" || failed=1

    return $failed
}

if check_all "$DELIVERY" "$WORKFLOW" "$FORGEJO"; then
    echo "  [PASS] delivery.toml declara name/domain/manifest_url da frente [sites]"
    echo "  [PASS] Workflow do GitHub: tag v* -> publish-site (bundle + descritor) -> notify ci_ready OIDC"
    echo "  [PASS] Desacoplado (variáveis do repo, skip verde) e sem segredo de notify"
    echo "  [PASS] deploy-site da forja preservado até a prova de aceite"
else
    echo "❌ [FAIL] Contrato ci_ready ainda não adotado (delivery.toml e/ou workflow do GitHub)."
    exit 1
fi

echo "=== [MUTATION] Verificando sensibilidade dos testes normativos a mutações ==="

TMP_DIR=$(mktemp -d)
trap 'rm -rf "$TMP_DIR"' EXIT
cp "$DELIVERY" "$TMP_DIR/delivery.toml"
cp "$WORKFLOW" "$TMP_DIR/ci.yml"
cp "$FORGEJO" "$TMP_DIR/forgejo.yml"

# Mutante 1: manifest_url removido do delivery.toml (interruptor desligado)
grep -v "manifest_url" "$DELIVERY" > "$TMP_DIR/delivery.toml"
if check_all "$TMP_DIR/delivery.toml" "$WORKFLOW" "$FORGEJO"; then
    echo "  [FAIL] Mutante 1 (sem manifest_url) não foi capturado!"
    exit 1
else
    echo "  [PASS] Mutante 1 (sem manifest_url) capturado com precisão"
fi
cp "$DELIVERY" "$TMP_DIR/delivery.toml"

# Mutante 2: endereço do Gossnab hardcoded no lugar da variável do repo
sed 's|${{ vars.GOSSNAB_URL }}|https://gossnab.2lp.in|g' "$WORKFLOW" > "$TMP_DIR/ci.yml"
if check_all "$DELIVERY" "$TMP_DIR/ci.yml" "$FORGEJO"; then
    echo "  [FAIL] Mutante 2 (Gossnab hardcoded) não foi capturado!"
    exit 1
else
    echo "  [PASS] Mutante 2 (Gossnab hardcoded) capturado com precisão"
fi
cp "$WORKFLOW" "$TMP_DIR/ci.yml"

# Mutante 3: OIDC removido do job notify (id-token: write fora)
grep -v "id-token: write" "$WORKFLOW" > "$TMP_DIR/ci.yml"
if check_all "$DELIVERY" "$TMP_DIR/ci.yml" "$FORGEJO"; then
    echo "  [FAIL] Mutante 3 (sem OIDC) não foi capturado!"
    exit 1
else
    echo "  [PASS] Mutante 3 (sem OIDC) capturado com precisão"
fi
cp "$WORKFLOW" "$TMP_DIR/ci.yml"

# Mutante 4: notify sem depender do publish-site (manifesto de esteira incompleta)
sed 's/needs: \[test, publish-site\]/needs: [test]/' "$WORKFLOW" > "$TMP_DIR/ci.yml"
if check_all "$DELIVERY" "$TMP_DIR/ci.yml" "$FORGEJO"; then
    echo "  [FAIL] Mutante 4 (notify sem needs do publish-site) não foi capturado!"
    exit 1
else
    echo "  [PASS] Mutante 4 (notify sem needs do publish-site) capturado com precisão"
fi
cp "$WORKFLOW" "$TMP_DIR/ci.yml"

# Mutante 5: manifest_url apontando pra outro repo (interruptor trocado)
sed 's|gost-profile-kollontai/releases|gost-profile-lilya/releases|' "$DELIVERY" > "$TMP_DIR/delivery.toml"
if check_all "$TMP_DIR/delivery.toml" "$WORKFLOW" "$FORGEJO"; then
    echo "  [FAIL] Mutante 5 (manifest_url de outro repo) não foi capturado!"
    exit 1
else
    echo "  [PASS] Mutante 5 (manifest_url de outro repo) capturado com precisão"
fi
cp "$DELIVERY" "$TMP_DIR/delivery.toml"

# Mutante 6: release latest criada como pre-release (manifesto inalcançável)
sed 's|gh release create latest --title|gh release create latest --prerelease --title|' "$WORKFLOW" > "$TMP_DIR/ci.yml"
if check_all "$DELIVERY" "$TMP_DIR/ci.yml" "$FORGEJO"; then
    echo "  [FAIL] Mutante 6 (latest pre-release) não foi capturado!"
    exit 1
else
    echo "  [PASS] Mutante 6 (latest pre-release) capturado com precisão"
fi

echo "✔ [GREEN TEST] Todas as asserções e mutações foram aprovadas com 100% de conformidade."
exit 0
