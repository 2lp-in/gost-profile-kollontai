# Publicação do site via `ci_ready` — contrato deste repo

Contrato permanente da publicação do site do perfil Kollontai pelo modelo
`ci_ready`. Desenho: lumen/gost#109, com o refinamento `ci_ready` decidido
pela Lumen em 2026-12-27; norma: GOST §10.9 (manifesto `ci_ready`, notify
com OIDC, Gossnab como informação/validação, Kombinat como passo
derradeiro). Adoção neste repo: ticket #46. Referências vivas:
`.github/workflows/ci.yml` do `lumen/banca` (bundle de site) e o job
`notify` canônico do workflow do `cccp` (gossnab#112, #120, #124).

## A cadeia

1. **Gatilho:** push de tag `v*` — publicação de repo normativo só em tag
   (lumen/gost#57); tags só de release limpa. Push de `main` e pull
   request rodam só os checks.
2. **Checks (`test`):** a suíte normativa de `tests/*.sh`, como hoje.
3. **Publicação (`publish-site`, `needs: [test]`, só em tag):** monta o
   bundle `site.tar.gz` com o conteúdo de `site/` (o mesmo artefato que
   o `cccp package upload site` produzia pro registro da Gambi), publica
   o bundle como asset da **release da tag** no GitHub e emite o
   descritor do artefato (`type`, `name`, `version`, `location`,
   `digest` SHA-256), com `location` derivada de `github.repository` e
   da tag — nenhum endereço de infra hardcoded.
4. **Manifesto e aviso (`notify`, fase final, `needs: [test,
   publish-site]`, só com `success()`):** monta o `ci-manifest.json`
   (`{repo, sha, artifacts}`) a partir dos descritores, publica o
   manifesto na release `latest` e notifica o Gossnab **uma única vez
   por (repo, SHA)** com o evento `ci_ready`.
   - A release `latest` é sempre publicada, nunca rascunho e nunca
     pré-release, com promoção idempotente a cada run: a URL
     `releases/latest/download/ci-manifest.json` só resolve releases
     estáveis (prova da Banca, banca#131; diagnóstico do
     tulipa-infra#266).
   - Autenticação pelo token OIDC efêmero do run (`id-token: write`);
     nenhum segredo de notify reside neste repo, sob qualquer forma.
   - Endpoint e audiência vêm das variáveis do repo `GOSSNAB_URL` e
     `GOSSNAB_AUDIENCE` (gossnab#124): sem as variáveis, o job é pulado
     como verde — clone limpo, sem a infra da casa, roda a esteira
     inteira verde.
5. **Entrega:** o Gossnab recebe, valida repo, SHA e descritores e
   despacha; quem implanta é o **Kombinat, como passo derradeiro**,
   somente sobre o SHA aprovado que o manifesto nomeia (§10.9).

## O interruptor declarativo

A frente `[sites]` do `.gost/delivery.toml` declara `name`, `domain` e
`manifest_url` (a URL padronizada do manifesto na release `latest`).
É essa declaração que liga a frente ao caminho do manifesto
(kombinat#77, `docs/cd-orchestrator.md` §20): sem `manifest_url`, o
Kombinat segue pelo caminho antigo do registro genérico da Gambi — os
dois caminhos coexistem por declaração, sem fallback silencioso.

## O que este ciclo NÃO faz

- **O job `deploy-site` do `.forgejo/workflows/ci.yml` permanece.** Pelo
  critério de aceite do #46 e pelo desenho do gost#109, ele só sai
  depois da prova de ponta a ponta registrada em laudo: selo publicado
  pela cadeia nova (tag → checks verdes → bundle na release da tag →
  manifesto na `latest` → despacho `cd` no Gossnab casando o SHA →
  Kombinat entrega → `versions.json` público na versão nova), sem
  pacote novo no registro da Gambi. Remover antes da prova deixaria o
  site sem rota de publicação.
- A prova viva do notify OIDC em produção depende do deploy do
  tulipa-infra#228; a adoção (workflow + `delivery.toml`) mergeia
  antes, sem fingir aceite.
