# Instalar o Leme em um servidor novo

Guia direto ao ponto para subir um servidor Linux (**amd64** ou **arm64**) com Leme + Caddy + HTTPS automático.

---

## 1. Pré-requisitos na VPS

- Linux com `systemd` (Ubuntu 22.04/24.04 ou Debian 12+, `x86_64/amd64` ou `aarch64/arm64`).
- **Firewall:** libere as portas **80/tcp**, **443/tcp** e **443/udp** (o Caddy emite e renova HTTPS sozinho).
- *(O instalador já instala `git`, `curl`, `openssl` e `docker` automaticamente se a VPS vier zerada. Use `--sem-deps` para pular.)*

---

## 2. Criar o repositório Git do servidor

Crie um repositório Git privado para o servidor (ex.: `sua-empresa/infra`) copiando os arquivos da pasta [`template/`](template/).

A única pasta que o Leme lê é `apps/`, com um `.yaml` por sistema:

```text
sua-empresa-infra/
└── apps/
    ├── postgres.yaml
    ├── backups.yaml
    └── app-exemplo.yaml
```

---

## 3. Instalar o Leme (1 comando)

Na VPS nova, rode o instalador oficial com o endereço do repositório do servidor e a licença recebida:

```bash
curl -fsSL https://raw.githubusercontent.com/aurindo10/leme-releases/main/instalar.sh \
  | sudo bash -s -- \
      --repo git@github.com:SUA-EMPRESA/infra.git \
      --licenca "LEME-1.SUA_LICENCA_AQUI"
```

Esse comando faz tudo automaticamente:
- detecta se a VPS é **amd64** ou **arm64**;
- baixa o pacote oficial assinado, valida **SHA-256** e a **assinatura criptográfica Ed25519**;
- instala `git` e `docker` se faltarem;
- instala `/usr/local/bin/leme`, `leme.service`, `LICENSE` e grava `/etc/leme/licenca.key` (`chmod 600`);
- cria `/etc/leme/leme.yaml`, a rede Docker `servidor`, o `Caddyfile` e sobe o container `borda-caddy` (se já existir, não toca nele; use `--sem-caddy` para gerenciar proxy por fora).

---

## 4. Conectar o Git, registry e ligar o Leme

```bash
# 1. Gere a chave SSH do Leme e cadastre a chave pública em:
#    Repo do servidor -> Settings -> Deploy keys -> Add deploy key (MARQUE "Allow write access")
sudo ssh-keygen -t ed25519 -N '' -C leme -f /etc/leme/chave-git
sudo cat /etc/leme/chave-git.pub

# 2. (Só se usar imagens Docker privadas, ex.: GHCR) Faça login no Docker como root:
sudo docker login ghcr.io

# 3. Confira a licença, crie a senha do painel (guarde no cofre) e ative o serviço:
sudo leme licenca
sudo leme senha
sudo systemctl enable --now leme
sudo leme estado
```

---

## 5. Variáveis de ambiente e segredos

O Leme separa configuração em 3 camadas (precedência: `ambiente` > `segredos` > `config`):

| Onde fica | Equivalente no Kubernetes | Para que usar |
|---|---|---|
| `ambiente:` no YAML (Git) | `ConfigMap` / `env` no Git | Valores **não sensíveis** (`NODE_ENV`, `PORT`, `TZ`, URLs públicas) |
| `/opt/config/<app>/<nome>.env` | `ConfigMap` local do servidor | Configurações não sensíveis específicas daquela VPS |
| `/opt/segredos/<app>/<nome>.env` (`chmod 600`) | `Secret` | **Senhas, tokens e chaves** — fora do Git, mascarados automaticamente em logs e erros |

Os modelos prontos do que criar em `/opt/segredos/` estão em [`template/README.md`](template/README.md).

---

## 6. DNS e acesso ao painel web

- **DNS:** aponte o registro `A` dos domínios para o IP da VPS. Assim que o app subir no Leme, o Caddy emite o certificado HTTPS sozinho.
- **Painel web:** escuta apenas em `127.0.0.1:7070`. Para acessar com segurança pela rede privada Tailscale:
  ```bash
  sudo tailscale serve --bg --https=7443 http://127.0.0.1:7070
  ```
  Ou abra temporariamente por túnel SSH: `ssh -L 7070:127.0.0.1:7070 usuario@servidor`.

---

## 7. Licença offline e renovação

- O arquivo da licença fica em `/etc/leme/licenca.key` (`chmod 600`) e é validado **100% offline** via Ed25519.
- Para renovar, basta substituir `/etc/leme/licenca.key` pelo novo token — o Leme detecta a atualização sozinho em até 30 segundos, sem precisar reiniciar.
- Se uma licença vencer, **nenhum container no ar é derrubado**: apenas novos deploys e alterações ficam pausados até a renovação.
- Confira a situação a qualquer momento com `sudo leme licenca` ou `sudo leme estado`.

---

## 8. Opcionais úteis

- **Avisos de queda:** adicione `avisos: { comando: [/etc/leme/avisar] }` no `/etc/leme/leme.yaml` e teste com `sudo leme avisar`.
- **Teto global de RAM (`apps.slice`):** crie `/etc/systemd/system/apps.slice` com `[Slice]\nMemoryMax=4G` e rode `sudo systemctl daemon-reload`.
- **Deploy automático das apps:** veja o workflow modelo em [`template/README.md`](template/README.md#3-deploy-automático-vai-no-repositório-da-aplicação-não-neste).

---

## Atualizar o Leme ou voltar versão

- **Atualizar uma VPS existente:** rode o comando do passo 3 sem `--repo` nem `--licenca`, e depois `sudo systemctl restart leme`.
- **Voltar para o binário anterior:**
  ```bash
  sudo mv /usr/local/bin/leme.anterior /usr/local/bin/leme && sudo systemctl restart leme
  ```
- **Logs do Leme:** `sudo journalctl -u leme -f` (`systemctl stop leme` nunca derruba containers nem o Caddy).
