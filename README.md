# Leme — Instalação Oficial

Repositório oficial de distribuição dos binários assinados do **Leme** (Linux `amd64` e `arm64`) e do template inicial de servidor.

Este software é proprietário ([LICENSE](LICENSE)) e requer uma licença válida (`LEME-1...`) para aplicar deploys.

## Instalação em 1 comando (VPS Linux nova)

```bash
curl -fsSL https://raw.githubusercontent.com/aurindo10/leme-releases/main/instalar.sh \
  | sudo bash -s -- \
      --repo git@github.com:SUA-EMPRESA/infra.git \
      --licenca "LEME-1.SUA_LICENCA_AQUI"
```

O instalador detecta `amd64` ou `arm64`, valida **SHA-256** e a **assinatura criptográfica Ed25519**, instala `git` e `docker` se faltarem, sobe a rede `servidor` + `borda-caddy` (HTTPS automático) e configura o serviço `leme`.

## Guias

- [**Guia passo a passo de instalação**](instalar.md)
- [**Template de repositório do servidor (`template/`)**](template/README.md)
