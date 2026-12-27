# Template de repositório de servidor (Leme)

Copie o conteúdo desta pasta para criar o **repositório Git privado do seu servidor** (por exemplo, `minha-empresa/infra`).

---

## 1. O que vai no Git do servidor

Apenas a pasta `apps/` (um `.yaml` por sistema). **Segredos nunca entram aqui.**

```text
meu-servidor-infra/
├── apps/
│   ├── postgres.yaml
│   ├── backups.yaml
│   └── app-exemplo.yaml
└── README.md
```

- `apps/postgres.yaml`: PostgreSQL 17 unificado com volume persistente (`pgdata`), `shm_size: 256Mi` e rotina de backup a cada 30 min.
- `apps/backups.yaml`: rotina de backup diário completo para storage externo.
- Quer separar dev de produção? Crie `apps/dev/` e `apps/producao/`, cada uma com um `_ambiente.yaml`, que pode ser vazio. Veja [Ambientes](../docs/formato.md#ambientes).
- `apps/app-exemplo.yaml`: modelo completo de app web + tarefa agendada (cron).

---

## 2. O que você cria na VPS (FORA do Git)

Quando um YAML pede `segredos: [nome]`, o Leme lê `/opt/segredos/<app>/<nome>.env` no disco da VPS:

```text
/opt/segredos/
├── postgres/
│   ├── superuser.env
│   └── backup.env
└── app-exemplo/
    └── app.env
```

Crie as pastas e os arquivos com permissão `600` direto na VPS:

```bash
sudo install -d -m 0700 /opt/segredos/postgres /opt/segredos/app-exemplo
```

**`/opt/segredos/postgres/superuser.env`**
```dotenv
POSTGRES_PASSWORD=TROQUE_POR_UMA_SENHA_FORTE
```

**`/opt/segredos/postgres/backup.env`** *(só se ativar `backup-30m` / `backups/diario`)*
```dotenv
PGPASSWORD=MESMA_SENHA_DO_SUPERUSER
RCLONE_CONFIG_BASE64=COLE_AQUI_O_RCLONE_CONF_EM_BASE64
```

**`/opt/segredos/app-exemplo/app.env`**
```dotenv
DATABASE_URL=postgresql://app:TROQUE_A_SENHA@postgres:5432/app
JWT_SECRET=TROQUE_POR_UM_SEGREDO_ALEATORIO_LONGO
```

```bash
sudo chmod 600 /opt/segredos/*/*.env
```

---

## 3. Deploy automático (vai no repositório da APLICAÇÃO, não neste)

No repositório de código da sua app, crie `.github/workflows/deploy.yml` e cadastre o secret `SERVIDOR_DEPLOY_KEY` (chave SSH com permissão de escrita no repositório `meu-servidor-infra`):

```yaml
name: Build e Deploy no Leme

on:
  push:
    branches: [main]

permissions:
  contents: read
  packages: write

jobs:
  deploy:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4

      - name: Login no GHCR
        uses: docker/login-action@v3
        with:
          registry: ghcr.io
          username: ${{ github.actor }}
          password: ${{ secrets.GITHUB_TOKEN }}

      - name: Build e push da imagem
        uses: docker/build-push-action@v6
        with:
          context: .
          push: true
          tags: ghcr.io/${{ github.repository }}:sha-${{ github.sha }}

      - name: Atualizar tag no repositório do Leme
        env:
          DEPLOY_KEY: ${{ secrets.SERVIDOR_DEPLOY_KEY }}
          INFRA_REPO: git@github.com:MINHA-EMPRESA/infra.git
          APP_ARQUIVO: apps/app-exemplo.yaml
          IMAGEM: ghcr.io/${{ github.repository }}
          TAG: sha-${{ github.sha }}
        run: |
          set -euo pipefail
          mkdir -p ~/.ssh
          printf '%s\n' "$DEPLOY_KEY" > ~/.ssh/id_deploy
          chmod 600 ~/.ssh/id_deploy
          ssh-keyscan github.com >> ~/.ssh/known_hosts 2>/dev/null

          GIT_SSH_COMMAND="ssh -i ~/.ssh/id_deploy" git clone --depth 1 "$INFRA_REPO" infra
          cd infra
          sed -i -E "s#(imagem: ${IMAGEM}:)[^ ]+#\1${TAG}#" "$APP_ARQUIVO"
          git config user.name "github-actions[bot]"
          git config user.email "41898282+github-actions[bot]@users.noreply.github.com"
          git commit -am "deploy: ${APP_ARQUIVO} ${TAG}"
          GIT_SSH_COMMAND="ssh -i ~/.ssh/id_deploy" git pull --rebase
          GIT_SSH_COMMAND="ssh -i ~/.ssh/id_deploy" git push
```

O Leme percebe o commit em até 30 segundos e atualiza o container sem queda.
