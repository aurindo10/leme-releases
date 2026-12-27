#!/usr/bin/env bash
# Baixa a release oficial assinada do Leme, valida SHA-256 + assinatura criptográfica Ed25519,
# detecta a arquitetura (amd64/arm64) e executa o instalar.sh.
#
# Exemplo em uma VPS nova (repositório oficial só de binários — sem código-fonte):
#   curl -fsSL https://raw.githubusercontent.com/aurindo10/leme-releases/main/instalar.sh \
#     | sudo bash -s -- --repo git@github.com:CLIENTE/infra.git --licenca "LEME-1...."
#
# Variáveis opcionais:
#   LEME_REPO     dono/repo de releases no GitHub (padrão: aurindo10/leme-releases)
#   LEME_VERSAO   tag da release (ex.: v0.2.0) ou "latest" (padrão: latest)
#   LEME_TOKEN    token opcional (só necessário se baixar de um repositório privado)
#   LEME_ARCH     força arquitetura: amd64 ou arm64
#   LEME_LICENCA  token da licença (alternativa a --licenca)
set -euo pipefail

REPO="${LEME_REPO:-aurindo10/leme-releases}"
VERSAO="${LEME_VERSAO:-latest}"
TOKEN="${LEME_TOKEN:-${GITHUB_TOKEN:-${GH_TOKEN:-}}}"
ARCH_FORCADA="${LEME_ARCH:-}"

# Chave pública Ed25519 oficial do fabricante para validar a autenticidade das releases.
CHAVE_PUBLICA_RELEASE='-----BEGIN PUBLIC KEY-----
MCowBQYDK2VwAyEA7EjRCq2AhzV3ZSN3mLvDt/f8tYd88HUesRyFtyh0JBg=
-----END PUBLIC KEY-----'

args_orig=("$@")
i=0
while [ "$i" -lt "${#args_orig[@]}" ]; do
  if [ "${args_orig[$i]}" = "--arch" ] && [ $((i + 1)) -lt "${#args_orig[@]}" ]; then
    ARCH_FORCADA="${args_orig[$((i + 1))]}"
    break
  fi
  i=$((i + 1))
done

for cmd in curl tar openssl; do
  command -v "$cmd" >/dev/null 2>&1 || { echo "Falta o programa $cmd." >&2; exit 1; }
done

resolver_arch() {
  local bruto="${1:-$(uname -m)}"
  case "$bruto" in
    x86_64|amd64) echo "amd64" ;;
    aarch64|arm64) echo "arm64" ;;
    *)
      echo "Arquitetura não suportada: $bruto (use amd64 ou arm64)." >&2
      exit 1
      ;;
  esac
}

conferir_sha256() {
  local arquivo_sha="$1"
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum --quiet -c "$arquivo_sha"
  elif command -v shasum >/dev/null 2>&1; then
    shasum -a 256 --quiet -c "$arquivo_sha"
  else
    echo "Falta sha256sum ou shasum." >&2
    exit 1
  fi
}

extrair_asset_url() {
  local json_file="$1"
  local nome="$2"
  if command -v python3 >/dev/null 2>&1; then
    python3 - "$json_file" "$nome" <<'PY'
import json, sys
data = json.load(open(sys.argv[1], encoding="utf-8"))
for asset in data.get("assets", []):
    if asset.get("name") == sys.argv[2]:
        print(asset["url"])
        sys.exit(0)
sys.exit(1)
PY
  elif command -v jq >/dev/null 2>&1; then
    jq -er --arg n "$nome" '.assets[] | select(.name == $n) | .url' "$json_file"
  else
    awk -v target="$nome" '
      /"url": *"https:\/\/api\.github\.com\/repos\/[^"]+\/releases\/assets\/[0-9]+"/ {
        u = $0
        sub(/^.*"url": *"/, "", u)
        sub(/".*$/, "", u)
        last_url = u
      }
      index($0, "\"name\": \"" target "\"") || index($0, "\"name\":\"" target "\"") {
        if (last_url != "") { print last_url; exit 0 }
      }
      END { exit 1 }
    ' "$json_file"
  fi
}

arch="$(resolver_arch "$ARCH_FORCADA")"
pacote="leme-linux-$arch.tar.gz"
pacote_sha="$pacote.sha256"
pacote_sig="$pacote.sig"

if [ "$VERSAO" = "latest" ]; then
  api_release="https://api.github.com/repos/$REPO/releases/latest"
else
  api_release="https://api.github.com/repos/$REPO/releases/tags/$VERSAO"
fi

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

auth_args=()
if [ -n "$TOKEN" ]; then
  auth_args=(-H "Authorization: Bearer $TOKEN")
fi

echo "Consultando release ($VERSAO) de $REPO para linux/$arch..."
if ! curl -fsSL "${auth_args[@]}" \
  -H "Accept: application/vnd.github+json" \
  -H "X-GitHub-Api-Version: 2022-11-28" \
  "$api_release" -o "$tmp/release.json"; then
  echo "Falha ao consultar $api_release." >&2
  exit 1
fi

url_pacote="$(extrair_asset_url "$tmp/release.json" "$pacote" || true)"
url_sha="$(extrair_asset_url "$tmp/release.json" "$pacote_sha" || true)"
url_sig="$(extrair_asset_url "$tmp/release.json" "$pacote_sig" || true)"

if [ -z "$url_pacote" ] || [ -z "$url_sha" ] || [ -z "$url_sig" ]; then
  echo "Release não contém pacote completo ($pacote, .sha256 e .sig)." >&2
  exit 1
fi

echo "Baixando $pacote..."
curl -fsSL "${auth_args[@]}" -H "Accept: application/octet-stream" "$url_pacote" -o "$tmp/$pacote"
curl -fsSL "${auth_args[@]}" -H "Accept: application/octet-stream" "$url_sha" -o "$tmp/$pacote_sha"
curl -fsSL "${auth_args[@]}" -H "Accept: application/octet-stream" "$url_sig" -o "$tmp/$pacote_sig"

echo "Conferindo SHA-256..."
(cd "$tmp" && conferir_sha256 "$pacote_sha")

echo "Validando assinatura criptográfica Ed25519..."
printf '%s\n' "$CHAVE_PUBLICA_RELEASE" > "$tmp/release-pub.pem"
if ! openssl pkeyutl -verify -pubin -inkey "$tmp/release-pub.pem" -rawin \
  -in "$tmp/$pacote" -sigfile "$tmp/$pacote_sig" >/dev/null 2>&1; then
  echo "ERRO: assinatura Ed25519 inválida para $pacote. Instalação abortada." >&2
  exit 1
fi

mkdir -p "$tmp/extraido"
tar -xzf "$tmp/$pacote" -C "$tmp/extraido"

bash "$tmp/extraido/instalar.sh" --arch "$arch" "$@"
