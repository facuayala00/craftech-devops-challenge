# Craftech DevOps Challenge

Entrega unificada de la evaluación técnica DevOps (nivel **Junior / Trainee**), incluyendo las **3 pruebas base** y los **3 desafíos adicionales** (estimación de costos y trade-offs en AWS, despliegue en Kubernetes local con `kind`, y pipeline CI/CD multi-ambiente con versionado inmutable y rollback).

## Estructura del repositorio

```text
.
├── .github/workflows/
│   └── prueba-3-nginx.yml         # Pipeline CI/CD (staging, promoción a prod, rollback manual)
├── docs/images/prueba-3/          # Capturas reales de ejecución en GitHub Actions
├── prueba-1/
│   ├── diagrama.png               # Diagrama de red de aplicación web en AWS
│   ├── descripcion.md             # Descripción arquitectónica y análisis de failover
│   └── costos.md                  # Estimación mensual AWS + trade-offs (-30 % y 2× tráfico)
├── prueba-2/
│   ├── backend/                   # Django 4.0 + DRF + Gunicorn (Dockerfile multi-stage)
│   ├── frontend/                  # React 17 + Nginx reverse proxy (Dockerfile multi-stage)
│   ├── k8s/                       # Desafío adicional: Kubernetes local con kind + Traefik v3
│   ├── docker-compose.yml         # Orquestación local unificada (db + backend + frontend)
│   └── .env.example               # Plantilla de variables de entorno (sin credenciales reales)
└── prueba-3/
    ├── Dockerfile                 # Nginx 1.27.5-alpine + HEALTHCHECK
    ├── nginx.conf                 # server_tokens off + /healthz
    ├── index.html                 # Página de prueba personalizada
    └── deploy/
        ├── docker-compose.yml     # Compose parametrizado para staging (:8081) y prod (:8080)
        └── deploy.sh              # Despliegue con smoke tests y rollback automático
```

### Índice rápido
- [Prueba 1 — Arquitectura de Red en AWS y Costos](#prueba-1--arquitectura-de-red-en-aws-y-costos)
- [Prueba 2 — Deployment Django + React.js (Docker Compose, Kubernetes y AWS)](#prueba-2--deployment-django--reactjs-docker-compose-kubernetes-y-aws)
- [Prueba 3 — CI/CD con Nginx (GitHub Actions + GHCR + Self-Hosted Runner)](#prueba-3--cicd-con-nginx-github-actions--ghcr--self-hosted-runner)
- [Uso de IA](#uso-de-ia)
- [Deuda técnica conocida y mejoras futuras](#deuda-técnica-conocida-y-mejoras-futuras)

---

## Prueba 1 — Arquitectura de Red en AWS y Costos

Diseño de una aplicación web escalable y altamente disponible en **AWS (`us-east-1`)**, separando la entrega estática del frontend en JavaScript de la ejecución del backend y sus bases de datos en dos Availability Zones (`us-east-1a` y `us-east-1b`).

![Aplicación web en AWS](prueba-1/diagrama.png)

### Documentación detallada
- **Descripción de la arquitectura, decisiones, cobertura de requisitos y análisis ante caída de una AZ:** [`prueba-1/descripcion.md`](prueba-1/descripcion.md)
- **Desafío adicional — Estimación mensual de costos (`us-east-1`) y análisis de trade-offs:** [`prueba-1/costos.md`](prueba-1/costos.md)

### Resumen de arquitectura y costos

| Escenario | Costo mensual estimado (USD) | Resumen |
| --- | ---: | --- |
| **Arquitectura base (`us-east-1`)** | **272,39** | Route 53 + CloudFront (ACM) + S3 (OAC) + ALB + ECS Fargate (2–3 tasks) + 2 NAT Gateways + RDS PostgreSQL Multi-AZ (`db.t4g.medium`) + DynamoDB On-Demand vía VPC Gateway Endpoint (`$0,00`). |
| **Presupuesto −30 %** *(tope 190,67)* | **180,66** | `db.t4g.small` Multi-AZ + Fargate ARM64 + 1 NAT Gateway compartido (`−33,68 %`). Mantiene HTTPS, subredes privadas y RDS Multi-AZ; acepta punto único de falla en salida a Internet. |
| **Tráfico 2×** | **340,59** | Aumenta solo **+25,04 %** gracias a los componentes fijos por hora. Los próximos cuellos de botella a monitorear son conexiones a PostgreSQL (RDS Proxy), CPU/IOPS de RDS y límites de los 2 microservicios externos. |

> **Qué agregaría para un entorno productivo crítico** *(excluido del diagrama base para priorizar claridad y evitar sobreingeniería)*: **AWS WAF** en CloudFront, **AWS Secrets Manager** para credenciales/API keys y **Amazon CloudWatch** para observabilidad centralizada y alarmas (`~USD 15,41/mes` adicionales sobre el escenario base).

---

## Prueba 2 — Deployment Django + React.js (Docker Compose, Kubernetes y AWS)

Aplicación full-stack compuesta por **Django 4.0.1 + DRF + Gunicorn**, **React 17 + Nginx** y **PostgreSQL 16**.

### 1. Ejecución local con Docker Compose

**Requisitos:** Docker Engine + Docker Compose v2.

```bash
cd prueba-2

# (Opcional) Personalizar variables de entorno; sin .env usa defaults seguros de desarrollo
cp .env.example .env

# Compilar imágenes y levantar los servicios esperando a que db y backend estén healthy
docker compose up --build --wait
```

- **Aplicación disponible en:** `http://localhost:3000` (único puerto expuesto al host; `db:5432` y `backend:8000` solo existen en la red interna `app-network`).
- **Verificaciones rápidas:**
  ```bash
  # Estado de contenedores (db y backend deben figurar healthy)
  docker compose ps

  # Correr tests de Django dentro del contenedor
  docker compose exec backend python manage.py test api

  # Verificar persistencia de datos tras reiniciar el backend
  docker compose restart backend
  ```
- **Detener el entorno:**
  ```bash
  docker compose down      # Conserva el volumen postgres_data
  docker compose down -v   # Borra también los datos de PostgreSQL
  ```

### 2. Desafío adicional — Kubernetes local con `kind` + Traefik v3

**Requisitos:** `docker`, `kubectl` (con Kustomize integrado) y `kind`. No requiere Helm.

```bash
# Levanta el cluster, instala Traefik v3, construye y carga imágenes, corre migraciones y valida rutas
./prueba-2/k8s/up.sh
```

- **Aplicación disponible en:** `http://localhost` (puerto `80` mapeado a `NodePort 30080` de Traefik; no colisiona con `http://localhost:3000` de Compose).
- **Idempotencia:** ejecutar `./prueba-2/k8s/up.sh` una segunda vez reutiliza el clúster y el PVC sin borrar usuarios ni recargar el fixture.
- **Prueba de auto-recuperación (*self-healing*):**
  ```bash
  # Borrar 1 sola réplica del backend (la otra absorbe el tráfico mientras K8s crea el reemplazo)
  kubectl -n craftech delete pod "$(kubectl -n craftech get pod -l app=backend -o jsonpath='{.items[0].metadata.name}')"
  kubectl -n craftech get pods -w
  ```
- **Eliminar el clúster:**
  ```bash
  ./prueba-2/k8s/down.sh
  ```

#### Estructura de manifests (`prueba-2/k8s/`) y por qué se organizó así

- [`kind-config.yaml`](prueba-2/k8s/kind-config.yaml) y [`namespace.yaml`](prueba-2/k8s/namespace.yaml): clúster reproducible con imagen de nodo fijada por digest y aislamiento en el namespace `craftech`.
- [`traefik/`](prueba-2/k8s/traefik/): Ingress Controller **Traefik `v3.8.3`** declarativo sin Helm, corriendo como usuario no-root (`65532`), `readOnlyRootFilesystem: true`, `capabilities: drop: [ALL]`, con un `Role` acotado al namespace `craftech` (incluyendo lectura de `Secret` solo en ese namespace para TLS) y un `ClusterRole` mínimo de solo lectura para `nodes` e `ingressclasses`. Se descartó `kubernetes/ingress-nginx` por su retiro oficial en marzo de 2026; se mantiene el objeto `Ingress` porque la consigna lo solicita explícitamente, señalando **Gateway API** como evolución estándar.
- [`postgres/`](prueba-2/k8s/postgres/): 1 réplica con `strategy: Recreate` (evita doble escritura sobre el mismo volumen), `PVC` de `1Gi` con `subPath: pgdata`, probes `pg_isready` y `Service` `db:5432`.
- [`backend/`](prueba-2/k8s/backend/): `Deployment` de **2 réplicas** (`RUN_MIGRATIONS=false`, `DEBUG=0`, `minReadySeconds: 3`, `preStop: sleep: 3`) + **`migrate-job.yaml`** dedicado con `initContainer` esperando a Postgres, `RUN_MIGRATIONS=true` y `args: ["true"]`. Separar migraciones en un `Job` evita *race conditions* cuando escalan múltiples réplicas.
- [`frontend/`](prueba-2/k8s/frontend/), [`ingress.yaml`](prueba-2/k8s/ingress.yaml) y [`kustomization.yaml`](prueba-2/k8s/kustomization.yaml): 2 réplicas de Nginx sirviendo la SPA sin rebuild (gracias a `API_SERVER = '/api/'`), `Ingress` enrutando `/api` → `backend:8000` y `/` → `frontend:80`, y un `kustomization.yaml` raíz para aplicar todo con `kubectl apply -k`.

#### Manejo de variables de entorno y secretos en producción

Los archivos `postgres/secret.yaml` y `backend/secret.yaml` contienen únicamente valores de demo local y **nunca** deben versionarse con credenciales reales en producción (en Kubernetes `Secret` usa codificación Base64, no cifrado de extremo a extremo por defecto). En un entorno productivo real:
1. Los valores no sensibles (`SQL_HOST`, `DEBUG`, `RUN_MIGRATIONS`) permanecen en `ConfigMap`.
2. Las credenciales (`SECRET_KEY`, `SQL_PASSWORD`) se almacenan en **AWS Secrets Manager** (o HashiCorp Vault) con rotación automática y cifrado KMS.
3. El clúster sincroniza esos valores desde Secrets Manager como objetos `Secret` de Kubernetes mediante **External Secrets Operator** (autenticado con **IRSA / Pod Identity** en EKS, sin credenciales estáticas) y se habilita cifrado en reposo de `etcd` con KMS. Si además se requiere evitar la persistencia de secretos en `etcd`, se puede usar **Secrets Store CSI Driver** para montarlos únicamente en memoria (`tmpfs`) dentro de los Pods.

### 3. Instrucciones para desplegar en la nube (AWS)

El despliegue productivo recomendado reutiliza exactamente las mismas imágenes de `prueba-2` sobre la arquitectura diseñada en **Prueba 1** (**Amazon ECR + ECS Fargate + ALB + RDS PostgreSQL**):

1. **Crear repositorios en Amazon ECR y publicar las imágenes con tag inmutable:**
   ```bash
   export AWS_REGION=us-east-1
   export AWS_ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
   export IMAGE_TAG=$(git rev-parse --short HEAD)

   aws ecr create-repository --repository-name craftech-backend --region "$AWS_REGION"
   aws ecr create-repository --repository-name craftech-frontend --region "$AWS_REGION"

   aws ecr get-login-password --region "$AWS_REGION" | \
     docker login --username AWS --password-stdin "${AWS_ACCOUNT_ID}.dkr.ecr.${AWS_REGION}.amazonaws.com"

   docker build -t "${AWS_ACCOUNT_ID}.dkr.ecr.${AWS_REGION}.amazonaws.com/craftech-backend:${IMAGE_TAG}" prueba-2/backend
   docker build -t "${AWS_ACCOUNT_ID}.dkr.ecr.${AWS_REGION}.amazonaws.com/craftech-frontend:${IMAGE_TAG}" prueba-2/frontend
   docker push "${AWS_ACCOUNT_ID}.dkr.ecr.${AWS_REGION}.amazonaws.com/craftech-backend:${IMAGE_TAG}"
   docker push "${AWS_ACCOUNT_ID}.dkr.ecr.${AWS_REGION}.amazonaws.com/craftech-frontend:${IMAGE_TAG}"
   ```
2. **Base de datos y secretos:** crear una instancia **RDS PostgreSQL 16 Multi-AZ** en subredes privadas de datos (Security Group permitiendo solo `5432` desde el Security Group de ECS) y cargar `SECRET_KEY`, `SQL_USER` y `SQL_PASSWORD` en **AWS Secrets Manager**.
3. **Migraciones one-off (sin *race conditions*):** registrar una Task Definition del backend inyectando secretos desde Secrets Manager (`valueFrom`) y ejecutar una tarea puntual con `RUN_MIGRATIONS=true` y `command: ["true"]`:
   ```bash
   aws ecs run-task \
     --cluster craftech-prod \
     --launch-type FARGATE \
     --task-definition craftech-backend \
     --overrides '{"containerOverrides":[{"name":"backend","command":["true"],"environment":[{"name":"RUN_MIGRATIONS","value":"true"}]}]}' \
     --network-configuration "awsvpcConfiguration={subnets=[subnet-app-a,subnet-app-b],securityGroups=[sg-backend],assignPublicIp=DISABLED}"
   ```
4. **Servicios en ECS Fargate + ALB (y frontend en S3 + CloudFront):**
   - Crear el servicio `backend` (`desiredCount: 2`, `RUN_MIGRATIONS=false`, `DEBUG=0`, `DJANGO_ALLOWED_HOSTS=<tu-dominio>`) detrás del Target Group `/api/*` del **ALB** (TLS termina en el ALB y reenvía en `HTTP :8000`). **Nota sobre health checks del ALB:** el ALB ejecuta `GET` usando la IP privada del target en el header `Host`, mientras DRF devuelve `405` a `GET` en `/api/users/login` y Django rechazaría una IP no listada en `ALLOWED_HOSTS` con `400`; para producción se debe exponer un endpoint dedicado `/health` (con middleware/excepción de `ALLOWED_HOSTS` para la IP del target) en lugar de mantener `*`.
   - **Frontend recomendado en S3 + CloudFront (como en Prueba 1):** compilar el bundle estático y subirlo al bucket privado detrás de CloudFront (configurando respuestas de error personalizadas `403`/`404` → `/index.html` con HTTP `200` para soportar rutas SPA como `/app/dashboard/default`):
     ```bash
     cd prueba-2/frontend && npm ci && npm run build
     aws s3 sync build/ s3://<tu-bucket-frontend> --delete
     ```
   - **Alternativa contenedor `frontend` en Fargate:** como [`nginx.conf`](prueba-2/frontend/nginx.conf) define `proxy_pass http://backend:8000;`, requiere habilitar **ECS Service Connect** (o AWS Cloud Map) exponiendo el servicio `backend` bajo ese nombre DNS para que Nginx resuelva el upstream al arrancar.
5. **Alternativa simple para demo/dev:** en una única instancia **EC2 Ubuntu** con Docker instalado, clonar el repositorio, crear `prueba-2/.env` con `DEBUG=0`, `DJANGO_ALLOWED_HOSTS=<tu-dominio>` y credenciales seguras, restringir Security Groups (solo `80`/`443` detrás de un proxy TLS como Caddy/Nginx) y levantar con `docker compose up -d`.

### 4. Justificación de decisiones en Prueba 2

| Decisión / cambio | Tipo | Justificación |
| --- | --- | --- |
| Quitar `flush --no-input`, `makemigrations core`, loop `nc` y `runserver` de [`entrypoint.sh`](prueba-2/backend/entrypoint.sh) | Obligatorio (bugs del skeleton) | `flush` borraba la DB en cada reinicio; `core` no existe en `INSTALLED_APPS`; `nc` no está en `python:3.10-slim`; `runserver` es solo desarrollo y bloqueaba `exec "$@"` (señales `SIGTERM` como PID 1). |
| Reemplazar `runserver` por `gunicorn==21.2.0` + `exec "$@"` | Obligatorio | Servidor WSGI apto para producción con múltiples workers y apagado limpio. |
| Carga condicional de `initial_data.json` + `sequence_reset_sql` dentro de `transaction.atomic()` | Obligatorio (bug real) | El fixture inserta `"pk": 1` explícito; sin esto, cada reinicio sobreescribe cambios al usuario `1` y desincroniza la secuencia de PostgreSQL causando `IntegrityError` al registrar el primer usuario nuevo. |
| Unificar en [`prueba-2/docker-compose.yml`](prueba-2/docker-compose.yml) y eliminar `backend/docker-compose.yml` + `backend/.env.postgres` | Obligatorio + seguridad | Elimina Postgres 12 (EOL), evita exponer `:5432` al host y remueve credenciales versionadas. |
| Cambiar `API_SERVER` a `'/api/'` (1 línea en [`constant.js`](prueba-2/frontend/src/config/constant.js)) + Nginx reverse proxy | Criterio DevOps | La misma imagen del frontend funciona sin rebuild en Docker Compose, Kubernetes (`Ingress`) y ECS con Service Connect (o sirviendo el bundle en S3 + CloudFront detrás del mismo dominio), evita CORS (mismo origen) y no expone el backend al host. |
| Multi-stage builds (`python:3.10-slim` + wheels de `psycopg2` con `--mount=type=bind`, `node:20-alpine` → `nginx:1.27.5-alpine`) + usuario no-root + `server_tokens off` | Criterio DevOps | Sin compiladores (`gcc`/`build-essential`) ni Node en runtime, imagen backend reducida de `301 MB` a `277 MB`, menor privilegio (`appuser` UID 1000) y ocultamiento de versión de Nginx. |
| Healthcheck HTTP (`OPTIONS /api/users/login`) en Compose y `readinessProbe` en K8s | Criterio DevOps | Elimina la ventana de `502` al arrancar; se usa `OPTIONS` (en vez de `GET`, que devuelve `405` en DRF) para comprobar que Gunicorn y Django atienden peticiones sin agregar endpoints al código de negocio. |
| Flag `RUN_MIGRATIONS=true/false` | Portabilidad Compose → K8s/ECS | Permite reutilizar la misma imagen en Compose (1 réplica) y en Kubernetes/ECS (2+ réplicas con `Job`/Task de migración separado). |

---

## Prueba 3 — CI/CD con Nginx (GitHub Actions + GHCR + Self-Hosted Runner)

Pipeline completo en [`.github/workflows/prueba-3-nginx.yml`](.github/workflows/prueba-3-nginx.yml) que automatiza build, publicación en **GitHub Container Registry (GHCR)**, despliegue multi-ambiente (`staging` y `production`), promoción sin rebuild y rollback automático y manual.

### Flujo del pipeline

```mermaid
flowchart LR
    A["Push a main<br/>(prueba-3/** o workflow)"] --> B["build-staging<br/>(ubuntu-latest)"]
    B --> C["GHCR<br/>sha-&lt;7&gt; + staging"]
    C --> D["deploy-staging<br/>(self-hosted :8081)"]

    E["Push tag v*.*.*"] --> F["promote-production<br/>(ubuntu-latest · imagetools)"]
    F --> G{"Aprobación manual<br/>Environment: production"}
    G -->|Aprobado| H["deploy-production<br/>(self-hosted :8080)"]

    I["workflow_dispatch<br/>(env + image_tag)"] --> J1["rollback-staging<br/>(self-hosted :8081)"]
    I --> G2{"Aprobación manual<br/>Environment: production"}
    G2 -->|Aprobado| J2["rollback-production<br/>(self-hosted :8080)"]

    D --> K{"Healthcheck +<br/>Smoke test (/ y /healthz)"}
    H --> K
    J1 --> K
    J2 --> K
    K -->|OK| L["Actualiza current_tag<br/>y previous_tag"]
    K -->|Falla| M["Rollback automático al último<br/>tag sano (current_tag) + exit 1"]
```

### Cómo funciona cada parte

1. **Imagen Nginx ([`prueba-3/Dockerfile`](prueba-3/Dockerfile)):** basada en `nginx:1.27.5-alpine` (versión fija), incluye [`nginx.conf`](prueba-3/nginx.conf) con `server_tokens off` y endpoint `/healthz`, [`index.html`](prueba-3/index.html) personalizado y `HEALTHCHECK` nativo.
2. **Ambientes diferenciados y versionado inmutable:**
   - **Push a `main`** (filtrado por `paths: ['prueba-3/**', '.github/workflows/prueba-3-nginx.yml']` para no disparar builds al editar otras pruebas o docs): construye en `ubuntu-latest`, sube a GHCR con tag inmutable **`sha-<7>`** (más alias `staging`, **nunca `latest`**) y despliega automáticamente en **`staging`** (`http://localhost:8081`).
   - **Push de tag `v*.*.*`** (ej. `v1.0.0`): aplica ***build once, deploy many*** — `promote-production` verifica si `sha-<7>` existe en GHCR y lo re-etiqueta a `vX.Y.Z` con `docker buildx imagetools create` **sin recompilar** *(con fallback de build solo si ese commit no tocó `prueba-3/`)*. Luego pausa esperando **aprobación manual** en el GitHub Environment `production` y despliega en **`production`** (`http://localhost:8080`).
   - Ambos ambientes conviven aislados en el mismo host mediante proyectos Docker Compose independientes (`craftech-nginx-staging` y `craftech-nginx-production`) usando [`prueba-3/deploy/docker-compose.yml`](prueba-3/deploy/docker-compose.yml) con bind en `127.0.0.1`.
3. **Rollback automático y manual:**
   - **Automático ([`prueba-3/deploy/deploy.sh`](prueba-3/deploy/deploy.sh)):** persiste `current_tag` (última versión verificada) y `previous_tag` (referencia histórica para rollbacks manuales) en `~/craftech-deploy/<env>/`. Antes de desplegar un tag nuevo lee `current_tag` en memoria; tras recrear el contenedor valida tanto el estado `healthy` de Docker como `curl` contra `/healthz` y `/`. Si falla, revierte automáticamente a ese último `current_tag` sano y devuelve `exit 1` para marcar el run como fallido. Maneja de forma segura el **primer despliegue** (cuando aún no existe `current_tag`) bajo `set -euo pipefail`, limpiando el contenedor fallido.
   - **Manual (`workflow_dispatch`):** permite revertir `staging` o `production` a cualquier tag inmutable anterior (`sha-...` o `vX.Y.Z`), validando el tag con regex y rechazando `latest`. El rollback de producción también pasa por la aprobación manual del Environment `production`.

### Evidencia de ejecuciones reales en GitHub Actions

| 1. Push a `main` → deploy automático a `staging` (`:8081`) | 2. Tag `v1.0.0` → promoción sin rebuild + espera de aprobación |
| :---: | :---: |
| ![Staging deploy](docs/images/prueba-3/01-staging-deploy.png) | ![Production approval gate](docs/images/prueba-3/02-production-approval-gate.png) |

| 3. Aprobación confirmada → deploy a `production` (`:8080`) | 4. Rollback manual por `workflow_dispatch` en `staging` |
| :---: | :---: |
| ![Production deploy](docs/images/prueba-3/03-production-deploy.png) | ![Manual rollback](docs/images/prueba-3/04-manual-rollback.png) |

### Cómo replicar el entorno de Prueba 3

1. **En GitHub (repositorio público):**
   - Ir a **Settings → Environments**, crear `production` y agregar tu usuario en **Required reviewers**.
   - En **Settings → Actions → General → Fork pull request workflows from outside collaborators**, seleccionar **Require approval for all outside collaborators** (`all_external_contributors`).
2. **Registrar el self-hosted runner** en tu host Linux / WSL2 (fuera del repositorio, por ejemplo `~/actions-runner/`):
   - Seguir **Settings → Actions → Runners → New self-hosted runner**, configurar con `./config.sh` y ejecutar `./run.sh` solo durante las pruebas (apagarlo al finalizar).
3. **Probar el flujo completo:**
   ```bash
   # 1. Cambio en staging (:8081) sin afectar production
   git push origin main

   # 2. Esperar a que el run de staging termine en verde (garantiza que sha-<7> exista
   #    en GHCR y sea promovido sin rebuild) antes de crear y pushear el tag de release
   git tag -a v1.1.0 -m "Release v1.1.0"
   git push origin v1.1.0

   # 3. Rollback manual: desde GitHub Actions -> Prueba 3 - Nginx CI/CD -> Run workflow
   #    Elegir environment (staging o production) y un tag inmutable previo (ej. sha-fb6781d)
   ```
4. **Prueba local opcional de `deploy.sh` sin configurar runner ni GHCR:**
   ```bash
   docker build -t local/prueba-3-nginx:sha-0000001 prueba-3
   DEPLOY_STATE_DIR=/tmp/craftech-test ./prueba-3/deploy/deploy.sh staging local/prueba-3-nginx sha-0000001 --skip-pull
   ```

### Justificación de herramientas, seguridad y limitaciones

- **GitHub Actions + GHCR + Docker Compose:** integración nativa sin infraestructura adicional de CI, autenticación sin secretos estáticos mediante `GITHUB_TOKEN`, y despliegue liviano y reproducible en un único host.
- **Seguridad del self-hosted runner en repo público:** un fork puede proponer su propio archivo de workflow con `runs-on: self-hosted`, por lo que omitir `pull_request` en nuestro workflow no basta por sí solo. La barrera principal es exigir aprobación manual en GitHub para **todos los colaboradores externos** (`all_external_contributors`) y mantener el runner apagado fuera de demos. Como capas adicionales: nuestro workflow nunca se dispara en `pull_request`/`pull_request_target`, el build corre aislado en `ubuntu-latest`, y los jobs `self-hosted` usan `persist-credentials: false`, validan inputs por `env:` y solo ejecutan `docker pull` + `deploy.sh`.
- **Limitaciones conocidas:**
  - Al correr el `self-hosted` runner en WSL2 local, los despliegues dependen de que el equipo y el runner estén encendidos (y pertenecer al grupo `docker` equivale a privilegios de root en el host). En producción se desplegaría hacia un servicio administrado (ECS/EKS) mediante OIDC.
  - `deploy-production` y `rollback-production` comparten grupo de concurrencia para evitar despliegues simultáneos; si un release queda esperando aprobación en `production`, debe rechazarse/cancelarse antes de ejecutar un rollback manual sobre producción.
  - Si se re-despliega exactamente el mismo tag que ya está activo (`current_tag`) y falla, no existe un tag distinto para rollback automático.

---

## Uso de IA

Siguiendo la consigna, detallo con transparencia cómo utilicé herramientas de IA durante el desarrollo de esta prueba técnica, priorizando siempre entender y validar cada decisión:

### 1. Herramientas, modelos y MCPs utilizados
- **Interfaz:** T3 Code corriendo sobre WSL2 (`Ubuntu 24.04`).
- **Metodología anti-sesgo (separación de roles entre 3 familias de modelos):**
  - **Planificación, repaso conceptual y auditoría por fase:** **Gemini (`gemini-4-neon`)**, partiendo de una propuesta inicial generada con **Claude** que fue auditada contra el skeleton real antes de ejecutar nada.
  - **Ejecución de código, manifests, scripts y diagrama:** **Codex (`gpt-6.3-astra`)**, delegando por fase de forma secuencial para revisar cada bloque antes de avanzar.
  - **Auditoría final independiente (solo lectura):** **Claude (`claude-opus-5-6`, `effort: high`)** actuando como evaluador técnico sobre el repositorio completo, cuyos hallazgos fueron contrastados uno a uno con Gemini antes de aplicar correcciones.
- **MCP utilizado:** servidor MCP **`t3-code`** (`orchestrator_capabilities` y `delegate_task`) para orquestar la delegación entre modelos en el workspace compartido sin perder control de commits ni mezclar roles.

### 2. Síntesis de prompts iterativos
Trabajé de forma secuencial en 5 fases con el mismo patrón:
1. **Auditoría inicial del skeleton y del enunciado:** *"Inspeccioná el enunciado y el código fuente real de `prueba-2` y detectá bugs, incompatibilidades o riesgos antes de escribir código."*
2. **Repaso conceptual + decisión por opciones (antes de cada fase):** *"Explicame los conceptos clave (Nginx reverse proxy, Kubernetes local con `kind`, CI/CD y rollbacks, ALB/NAT Gateway/RDS/CIDR), presentame 2 opciones concretas por decisión y yo elijo."*
3. **Delegación acotada por fase (sin commits automáticos):** *"Implementá únicamente los archivos definidos con estas decisiones, ejecutá pruebas locales reales y dejá el working tree sin commitear para auditoría."*
4. **Auditoría independiente y refinamiento:** *"Revisá el diff, ejecutá verificaciones independientes, simplificá lo que agregue complejidad innecesaria y armá commits atómicos."*

### 3. Qué revisé, qué corregí y qué decidí yo
- **Alcance e higiene del repositorio:** decidí completar los 3 desafíos adicionales pese a postular a Junior/Trainee para diferenciar la entrega, y mantener todos mis apuntes internos (plan, bitácora, `.drawio` editable) fuera del repositorio público.
- **Hallazgos señalados por las auditorías, validados y resueltos con criterio propio:**
  - *Prueba 2 (Docker Compose):* a partir del diagnóstico inicial del skeleton (que señaló `flush --no-input`, `makemigrations core`, el loop con `nc`, `.env.postgres` y el riesgo de `IntegrityError` por `"pk": 1` en `initial_data.json`), decidí resolver la inicialización con carga condicional + `sequence_reset_sql` dentro de una transacción, usar multi-stage wheels para `psycopg2` y cambiar `API_SERVER` a `'/api/'`. Tras la primera pasada, pedí una segunda pasada para agregar el healthcheck HTTP `OPTIONS` (eliminando el `502` transitorio al arrancar) y `server_tokens off`.
  - *Prueba 2 (Kubernetes):* ante el retiro oficial de `kubernetes/ingress-nginx` (marzo 2026) señalado en la auditoría inicial, elegí **Traefik v3**; verifiqué por qué `httpGet` devuelve `405` en DRF (usando `OPTIONS` para readiness y TCP para liveness) y cómo `up.sh` mantiene idempotente el `Job` de migraciones.
  - *Prueba 3 (CI/CD):* exigí manejar el primer despliegue sin `current_tag` bajo `set -euo pipefail`, validé la interacción de `paths` + `tags` en GitHub Actions y ubiqué las capturas en `docs/images/prueba-3/` (fuera de `prueba-3/`) para no disparar despliegues al actualizar docs.
  - *Prueba 1 (AWS):* contrasté la nueva propuesta contra un diseño propio de 2025 (corrigiendo el uso erróneo de API Gateway para egress por 2 NAT Gateways + IGW, agregando subnets públicas, sacando Auto Scaling del plano de datos HTTP, corrigiendo el acceso a RDS Multi-AZ vía endpoint DNS y sumando VPC Gateway Endpoint para DynamoDB). Además decidí simplificar el diagrama quitando el bloque lateral de WAF/Secrets Manager/CloudWatch para mantenerlo legible y dejarlos como mejoras de producción.
  - *Auditoría cruzada final (Claude Opus 5.6 + verificación Gemini):* corrigió imprecisiones del README (rollback automático vía `current_tag`, diferencia entre External Secrets Operator y Secrets Store CSI Driver, detalles de health checks del ALB y Service Connect en AWS, actualización de fechas EOL a Django `5.2 LTS`), ajustó las flechas `ALB → ECS` del diagrama a `HTTP :8000` y llevó la política de forks en GitHub a `all_external_contributors`.
- **Verificación manual y commits atómicos:** probé los entornos en vivo desde WSL2 y Windows, aprobé manualmente el despliegue `v1.0.0` en GitHub Actions, ejecuté el rollback por `workflow_dispatch` y organicé todo el historial en commits atómicos siguiendo Conventional Commits.

### 4. Conceptos subyacentes aplicados
- **Redes y Cloud (AWS):** VPC, segmentación CIDR (`/16`, `/24`), subnets públicas/privadas, IGW, NAT Gateway (alta disponibilidad por AZ), ALB (capa 7), CloudFront + ACM + S3 OAC, RDS Multi-AZ (replicación sincrónica con failover automático), DynamoDB On-Demand + VPC Gateway Endpoint, costos fijos vs. variables y trade-offs de disponibilidad vs. presupuesto.
- **Contenedores y Orquestación:** multi-stage builds, caché de capas y BuildKit `--mount=type=bind`, ejecución no-root, PID 1 + `exec "$@"`, Nginx como servidor SPA + reverse proxy, healthchecks de aplicación, y objetos Kubernetes (`Namespace`, `Deployment`, `Service`, `Ingress`/`IngressClass`, `ConfigMap`, `Secret`, `PVC`, `Job`, probes, `preStop` y RBAC por namespace).
- **CI/CD:** separación CI/CD, artefactos inmutables (`sha-<7>`, `vX.Y.Z`), *build once, deploy many* con `imagetools`, aislamiento multi-ambiente, approval gates con GitHub Environments, rollback automático/manual y endurecimiento de `self-hosted` runners en repositorios públicos.

---

## Deuda técnica conocida y mejoras futuras

- **EOL de runtimes e imágenes base:** Django `4.0.1` y Python `3.10` están fuera de soporte oficial y se mantuvieron por compatibilidad con el código base del challenge (migración recomendada a **Django 5.2 LTS** y **Python 3.12+**). Asimismo, `node:20-alpine` (usado solo en la etapa de build por compatibilidad con `react-scripts 5`) venció en abril 2026 y `nginx:1.27.5-alpine` (rama mainline) en junio 2025; en producción se actualizarían a ramas LTS/estables vigentes.
- **Vulnerabilidades heredadas en `prueba-2/frontend`:** `npm ci` reporta 103 vulnerabilidades (13 críticas) propias del skeleton (`react: 17.0.1`, `react-scripts: 5.0.0`, `sass: 1.32.8`). Se conservaron sin modificar dependencias para no romper compatibilidad; en producción se migraría a Vite + React 18/19.
- **Endpoint `/health` dedicado en Django:** permitiría usar probes `httpGet` nativas en Kubernetes/ALB/Docker sin invocar Python con `OPTIONS` ni depender de `ALLOWED_HOSTS=*`.
- **Hardening adicional en Kubernetes:** agregar TLS (`cert-manager`), `NetworkPolicy` (restringiendo acceso a `db:5432` solo desde `backend`), `HorizontalPodAutoscaler` y migrar de `Ingress` a **Gateway API**.
- **CI/CD y seguridad continua:** incorporar escaneo de vulnerabilidades de imágenes con **Trivy**, ejecución automática de `pytest`/linters en CI, fijar GitHub Actions por commit SHA inmutable (actualizando `docker/login-action` y `docker/setup-buildx-action` para eliminar la advertencia de Node 20 → Node 24), y provisión de la arquitectura de Prueba 1 mediante **Terraform** (IaC).
