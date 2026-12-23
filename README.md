# Evaluación técnica - Craftech

Este repositorio contiene las soluciones a las 3 pruebas técnicas para el puesto de DevOps en Craftech. Incluye las 3 pruebas base más los 3 desafíos adicionales.

## Estructura del repositorio

- [`prueba-1/`](prueba-1/): Diagrama de red de una aplicación web en AWS, descripción de arquitectura y estimación mensual de costos.
- [`prueba-2/`](prueba-2/): Deploy de una app Django + React con Docker Compose y Kubernetes local (`kind`).
- [`prueba-3/`](prueba-3/): Nginx dockerizado, script de deploy con rollback y pipeline CI/CD en [`.github/workflows/prueba-3-nginx.yml`](.github/workflows/prueba-3-nginx.yml).
- [`docs/images/prueba-3/`](docs/images/prueba-3/): Capturas reales de las ejecuciones en GitHub Actions.

---

## Prueba 1 — Diagrama de red en AWS y costos

Arquitectura en AWS (`us-east-1`, 2 zonas de disponibilidad) para una app web con frontend en JavaScript, backend escalable con base relacional y NoSQL, y consumo de 2 microservicios externos.

- **Diagrama:** [`prueba-1/diagrama.png`](prueba-1/diagrama.png)
- **Descripción y decisiones:** [`prueba-1/descripcion.md`](prueba-1/descripcion.md)
- **Costos y trade-offs (−30 % presupuesto / 2× tráfico):** [`prueba-1/costos.md`](prueba-1/costos.md)

---

## Prueba 2 — Deployment Django + React

### Correr en local (Docker Compose)

```bash
cd prueba-2
docker compose up --build --wait
```

Queda disponible en `http://localhost:3000` (es el único puerto expuesto; Postgres y Django corren solo en la red interna). Para bajarlo:

```bash
docker compose down      # Conserva los datos
docker compose down -v   # Borra también la base de datos
```

### Desafío adicional: Kubernetes local (`kind`)

Requisitos: `docker`, `kubectl` y `kind` (sin Helm).

```bash
./prueba-2/k8s/up.sh     # Levanta todo en http://localhost
./prueba-2/k8s/down.sh   # Borra el cluster
```

- **Estructura de manifests (`prueba-2/k8s/`):** separados por servicio (`traefik/`, `postgres/`, `backend/`, `frontend/`) y unificados con `kustomization.yaml`. Elegí **Traefik v3** como Ingress Controller por el retiro oficial de `ingress-nginx` en marzo de 2026. Postgres corre con 1 réplica y disco persistente (PVC); backend y frontend corren con 2 réplicas; las migraciones se ejecutan aparte en un `Job` (`migrate-job.yaml`) para que las réplicas del backend no choquen al arrancar.
- **Env vars y secretos en prod:** los `secret.yaml` del repo son solo de demo local. En prod las variables comunes quedan en `ConfigMap` y los secretos (`SECRET_KEY`, contraseñas de DB) se guardan en **AWS Secrets Manager**, sincronizados con **External Secrets Operator** (cifrando `etcd`) o montados en memoria con **Secrets Store CSI Driver**.

### Cómo hacer el deploy en la nube (AWS)

Siguiendo el diseño de la Prueba 1 (**ECR + ECS Fargate + ALB + RDS + S3/CloudFront**):

1. Buildear la imagen del backend y subirla a **Amazon ECR** con un tag por commit (sin usar `latest`).
2. Levantar **RDS PostgreSQL Multi-AZ** en subredes privadas y cargar `SECRET_KEY` y credenciales de DB en **AWS Secrets Manager**.
3. Correr una tarea puntual en Fargate con `RUN_MIGRATIONS=true` y `command: ["true"]` para aplicar migraciones antes de publicar.
4. Levantar el servicio del backend en **ECS Fargate** (`RUN_MIGRATIONS=false`, `DEBUG=0`) detrás de un **ALB** que termina HTTPS y reenvía `/api/*` al puerto `8000` *(en prod conviene sumar un endpoint `/health` en Django para los chequeos del ALB)*.
5. Compilar el frontend (`cd prueba-2/frontend && npm ci && npm run build`) y subir `build/` a un bucket privado de **S3 + CloudFront** (con fallback a `/index.html` para las rutas de React). *(Si se corre el contenedor `frontend` en Fargate, hay que resolver `backend:8000` con Service Connect.)*
6. **Alternativa simple para demo/dev:** en una instancia **EC2** con Docker, clonar el repo, crear `prueba-2/.env` con `DEBUG=0` y credenciales seguras, y levantar `docker compose up -d` detrás de HTTPS.

### Decisiones principales

- **Limpieza del `entrypoint.sh`:** el original tenía `flush` (borraba la DB en cada reinicio), `makemigrations core` roto, `nc` (no viene en la imagen slim) y `runserver` en vez de `gunicorn`. Además, el usuario inicial solo se carga si la DB está vacía y se ajusta la secuencia de IDs de Postgres para poder registrar nuevos usuarios.
- **Un único Compose sin credenciales:** se eliminaron `backend/docker-compose.yml` y `backend/.env.postgres`.
- **Nginx como reverse proxy + `API_SERVER = '/api/'`:** con 1 línea en el frontend, la misma imagen sirve en Compose y Kubernetes sin problemas de CORS y sin exponer el backend.
- **Dockerfiles multi-stage y seguridad básica:** imágenes más livianas sin compiladores en runtime, backend con usuario no-root, healthcheck HTTP en Compose para evitar `502` al arrancar y flag `RUN_MIGRATIONS` para separar migraciones en K8s/ECS.

---

## Prueba 3 — CI/CD con Nginx

Pipeline en [`.github/workflows/prueba-3-nginx.yml`](.github/workflows/prueba-3-nginx.yml) con **GitHub Actions**, **GHCR** y un **self-hosted runner** corriendo en WSL2 con Docker Compose.

### Cómo funciona

- **Staging (`http://localhost:8081`):** cada `push` a `main` con cambios en `prueba-3/` (o el workflow) buildea la imagen en `ubuntu-latest`, la sube a GHCR con tag inmutable `sha-<7>` (sin `latest`) y la deploya automático en `staging`.
- **Prod (`http://localhost:8080`):** al pushear un tag `v*.*.*`, el pipeline promueve esa misma imagen sin recompilar (*build once, deploy many*), frena pidiendo **aprobación manual** en el Environment `production` y hace el deploy en `:8080`.
- **Rollback:**
  - *Automático* ([`prueba-3/deploy/deploy.sh`](prueba-3/deploy/deploy.sh)): guarda el último tag sano en `current_tag`; si el contenedor nuevo falla el healthcheck o el smoke test (`/` y `/healthz`), vuelve automáticamente a ese `current_tag` y marca el job como fallido (manejando también el primer deploy sin versión previa). `previous_tag` queda guardado aparte como historial.
  - *Manual* (`workflow_dispatch`): permite volver `staging` o `production` a cualquier tag anterior desde GitHub Actions (en prod también requiere aprobación).
- **Por qué estas herramientas:** GitHub Actions + GHCR + Docker Compose no requieren infraestructura extra de CI, se autentican directo con `GITHUB_TOKEN` y permiten aislar `staging` y `production` en un mismo host.

### Capturas de ejecución

| 1. Push a `main` → deploy en `staging` (`:8081`) | 2. Tag `v1.0.0` → espera aprobación en `production` |
| :---: | :---: |
| ![Staging deploy](docs/images/prueba-3/01-staging-deploy.png) | ![Production approval gate](docs/images/prueba-3/02-production-approval-gate.png) |

| 3. Aprobación confirmada → deploy en `production` (`:8080`) | 4. Rollback manual (`workflow_dispatch`) en `staging` |
| :---: | :---: |
| ![Production deploy](docs/images/prueba-3/03-production-deploy.png) | ![Manual rollback](docs/images/prueba-3/04-manual-rollback.png) |

### Cómo replicarlo

1. En GitHub: crear el Environment `production` con tu usuario como **Required reviewer** y activar la aprobación de workflows de forks para **todos los colaboradores externos**.
2. Registrar un `self-hosted` runner fuera del repo (`~/actions-runner/`) y prenderlo con `./run.sh` solo mientras se prueba.
3. Probar el flujo:
   ```bash
   git push origin main                         # Deploy automático a staging (:8081)
   # Esperar a que staging termine en verde antes de taggear (promueve sin rebuild)
   git tag -a v1.1.0 -m "Release v1.1.0"
   git push origin v1.1.0                       # Aprobar en Actions -> prod (:8080)
   ```
   Para rollback manual: **Actions → Prueba 3 - Nginx CI/CD → Run workflow**. *(Para probar `deploy.sh` local sin runner se puede usar el flag `--skip-pull`.)*

> **Seguridad y limitaciones:** en un repo público, la barrera real del `self-hosted` runner es exigir aprobación de forks a todos los externos y mantener el runner apagado fuera de la demo (además el build corre en `ubuntu-latest` y nuestro workflow no usa `pull_request`). En WSL2 los deploys dependen de que la PC esté prendida; en prod se desplegaría en ECS/EKS con OIDC. Si hay un release esperando aprobación en `production`, conviene rechazarlo antes de disparar un rollback manual porque comparten cola de concurrencia.

---

## Uso de IA

- **Herramientas, modelos y MCP:** usé **T3 Code** sobre WSL2 separando roles entre **Gemini** (planificación, repaso y revisión), **Codex (`gpt-6.3-astra`)** (implementación por fases) y **Claude (`claude-opus-5-6`)** (borrador inicial y auditoría final en solo lectura), orquestados con el MCP **`t3-code`** (`orchestrator_capabilities` y `delegate_task`).
- **Síntesis de prompts:**
  1. Revisar el enunciado y el código base de `prueba-2` para detectar errores antes de empezar.
  2. Validar conceptos conmigo y presentarme opciones concretas por decisión para que yo elija.
  3. Implementar solo los archivos acordados por fase sin hacer commits automáticos.
  4. Auditar diffs y simplificar lo que sobraba antes de armar commits atómicos.
- **Decisiones y revisiones mías:**
  - *Prueba 1:* comparé un diagrama mío de 2025 (corrigiendo el uso de API Gateway como salida externa por NAT Gateways), elegí `us-east-1` + 2 NAT Gateways y simplifiqué el diagrama sacando WAF, Secrets Manager y CloudWatch para dejarlos como mejoras de prod.
  - *Prueba 2:* elegí `API_SERVER = '/api/'` con Nginx como proxy, Dockerfiles multi-stage sin root, healthcheck para evitar `502` al iniciar y **Traefik v3** en Kubernetes por el retiro de `ingress-nginx` en marzo de 2026.
  - *Prueba 3:* filtré el workflow a `prueba-3/`, dejé las capturas afuera (`docs/images/prueba-3/`) para no disparar deploys con docs, probé todo el ciclo en vivo (staging, aprobación de `v1.0.0`, aislamiento y rollback) y endurecí la aprobación de forks en GitHub tras la auditoría final.
- **Conceptos aplicados:**
  - *AWS y redes:* VPC, CIDR (`/16`, `/24`), subnets públicas/privadas, ALB, NAT Gateway, CloudFront + S3 (OAC), RDS Multi-AZ, DynamoDB + VPC Gateway Endpoint y trade-offs de costo.
  - *Docker y Kubernetes:* multi-stage builds, usuario no-root, Nginx reverse proxy, healthchecks, Deployments, Services, Ingress/Traefik, PVC, Jobs de migraciones y manejo de secretos.
  - *CI/CD:* tags inmutables, *build once, deploy many*, ambientes aislados, approval gates, rollback automático/manual y seguridad de self-hosted runners.

---

## Posibles mejoras futuras

- Actualizar versiones viejas heredadas del challenge (Django `4.0.1` → `5.2 LTS`, Python `3.10` → `3.12+`, React 17 / Node 20 y Nginx a ramas vigentes).
- Agregar un endpoint `/health` en Django para simplificar health checks en Docker, Kubernetes y ALB.
- Sumar TLS (`cert-manager`), `NetworkPolicy`, autoscaling (`HPA`) y migración a **Gateway API** en Kubernetes.
- Incorporar escaneo de imágenes con Trivy, tests automáticos y Actions fijadas por SHA en CI, además de Terraform (IaC) para la Prueba 1.
