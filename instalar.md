# Instalar o Leme em um servidor novo

Guia direto ao ponto para subir um servidor Linux (**amd64** ou **arm64**) com Leme + Caddy + HTTPS automático.

---

## 1. Pré-requisitos na VPS

- Linux com `systemd` (Ubuntu 22.04/24.04 ou Debian 12+, `x86_64/amd64` ou `aarch64/arm64`).
- **Firewall:** libere as portas **80/tcp**, **443/tcp** e **443/udp** (o Caddy emite e renova HTTPS sozinho).
- *(O instalador já instala `git`, `curl`, `openssl`, `nftables`, `conntrack` e `docker` automaticamente se a VPS vier zerada. Use `--sem-deps` para pular.)*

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

## 9. Várias máquinas

Serve para não depender de um servidor só, e para separar produção de teste. Use três ou mais: com duas, só a primeira sabe mandar.

**Antes de começar:**

- As máquinas ficam na mesma sub-rede e se enxergam pelo IP interno.
- Libere entre elas a porta **7071/tcp** e todo o tráfego dos ambientes (`10.0.0.0/8`, se você não escolheu outra faixa).
- Na AWS, desligue o *source/dest check* de cada máquina e libere entre elas todo o tráfego no *security group*. Sem isso a AWS joga fora o tráfego dos contêineres.
- As portas 80 e 443 ficam abertas em todas as que recebem tráfego de fora.

**Em cada máquina**, faça os passos 3 e 4. A licença, a senha do painel e os arquivos de `/opt/segredos` só precisam existir na primeira: as outras copiam. A chave do Git precisa estar em todas.

```bash
# Só na primeira: crie a chave do grupo e copie este arquivo para as outras, com chmod 600.
openssl rand -base64 32 | sudo tee /etc/leme/nos.chave >/dev/null && sudo chmod 600 /etc/leme/nos.chave
```

Em `/etc/leme/leme.yaml` da primeira:

```yaml
caddy:
  certificados: /var/lib/docker/volumes/borda_caddy_data/_data
nos:
  nome: n1
  endereco: 10.0.1.11
```

Nas outras, o mesmo bloco `caddy`, e:

```yaml
nos:
  nome: n2
  endereco: 10.0.1.12
  entrar: [10.0.1.11]
  marcas: [producao]      # opcional: só recebe quem pedir por ela
```

```bash
sudo systemctl restart leme   # a primeira antes, depois as outras
sudo leme nos                 # situação de cada uma
```

- **DNS:** aponte os domínios para uma ou mais máquinas. Todas atendem os endereços dos ambientes. Aplicação fora de ambiente só responde pela primeira.
- **Se você já tinha ambientes numa máquina só**, a rede deles muda de tamanho ao entrar em `nos`. O Leme avisa em `leme estado` qual rede do Docker precisa ser recriada.
- **Tirar uma máquina que não volta:** `sudo leme nos remover n2`.
- **Mudar um disco de máquina:** o Leme nunca move dados. Copie para um volume com outro nome na máquina nova, troque o nome em `volumes` e o `nos` do serviço, e confira antes de apagar o antigo.

---

## Atualizar o Leme ou voltar versão

O Leme confere uma vez por dia se há versão nova. Quando há, o painel mostra o botão **Atualizar o Leme**. Pela linha de comando:

```bash
sudo leme atualizar
```

As aplicações continuam no ar. O painel sai por alguns segundos, e nesse intervalo o Leme não testa a saúde nem muda a escala. Antes de trocar, ele confere a assinatura do pacote e se a versão nova entende os YAMLs deste servidor sem recriar contêiner. Depois, a versão nova passa um minuto em prova. Se ela não funcionar, a anterior volta sozinha e o painel mostra o motivo.

- **Primeira vez, vindo da 0.2.0 ou mais velha:** rode o comando do passo 3 sem `--repo` nem `--licenca`, e depois `sudo systemctl restart leme`. É também o jeito de aceitar uma versão que precisa recriar contêineres.
- **Num grupo de máquinas**, o botão é **Atualizar todas as máquinas**, e `sudo leme atualizar` em qualquer uma faz o mesmo. Vai uma por vez, cerca de 2 minutos em cada, com a que está no comando por último. Todas precisam estar no ar. Se a versão nova não funcionar numa delas, essa volta para a anterior e a atualização para ali.
- **Grupo na 0.3.0:** ela ainda não sabe atualizar o grupo. Atualize na mão uma última vez, com os comandos da primeira vez, em uma máquina por vez. Espere `leme nos` mostrar todas no ar antes da próxima. Os contêineres não param.
- **Ver o que a atualização fez:** `sudo journalctl -u 'leme-atualizar@*'`.
- **Voltar na mão para o binário anterior:**
  ```bash
  sudo mv /usr/local/bin/leme.anterior /usr/local/bin/leme && sudo systemctl restart leme
  ```
- **Logs do Leme:** `sudo journalctl -u leme -f` (`systemctl stop leme` nunca derruba containers nem o Caddy).
