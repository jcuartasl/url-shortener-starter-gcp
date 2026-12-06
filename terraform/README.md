# terraform/

Aquí va **todo** el Terraform de tu proyecto: la infraestructura que decidas montar para desplegar el
frontend, el backend y lo que necesiten.

Si un recurso no está en esta carpeta, no cuenta. Los únicos pasos manuales permitidos están listados en la
sección 4 del `README.md` principal.

---

## Qué monta este Terraform

Plataforma elegida: **Cloud Run** (frontend y backend), **Cloud SQL for PostgreSQL** (tier más pequeño,
`db-f1-micro`) y **Secret Manager** para los secretos.

| Archivo | Qué hace |
|---|---|
| `versions.tf` | Terraform ≥ 1.9 y providers `google`, `google-beta`, `random` fijados. |
| `backend.tf` | *State* remoto en el bucket de GCS `bucket-tfstate-url-shortener` (US-EAST1), bloque completo. |
| `providers.tf` | Configura los providers con `project_id` y `region`. |
| `variables.tf` | Variables de entrada. Sin valores secretos por defecto. |
| `apis.tf` | Habilita las APIs necesarias; los recursos usan `depends_on` hacia ellas. |
| `artifact_registry.tf` | Repositorio Docker para las imágenes. |
| `sql.tf` | Instancia Postgres 15 `db-f1-micro`, base `shortener`, usuario `shortener`. |
| `secrets.tf` | Secretos `DB_PASSWORD` y `SHARED_SECRET` (generados, con versión). |
| `cloud_run.tf` | Los dos servicios Cloud Run, sus cuentas de servicio y permisos. |
| `iam_evaluator.tf` | Los dos roles del evaluador (sección 5). |
| `outputs.tf` | `frontend_url`, `backend_url`, `sql_instance_connection_name`, `project_id`. |

Las imágenes se construyen a partir de los `Dockerfile` de cada servicio (`app/backend/Dockerfile`
y `app/frontend/Dockerfile`), no desde Terraform.

## Variables que debes proporcionar

Copia `terraform.tfvars.example` a `terraform.tfvars` (ignorado por git) y complétalo:

| Variable | Obligatoria | Por defecto | Qué es |
|---|---|---|---|
| `project_id` | sí | — | ID de tu proyecto de Google Cloud. |
| `region` | no | `us-east1` | Región de Cloud Run, Cloud SQL y Artifact Registry. |
| `zone` | no | `us-east1-a` | Zona de cómputo. Ningún recurso la consume hoy (todo es regional); se declara por completitud. |
| `backend_image` | sí | — | Imagen del backend (se construye después). |
| `frontend_image` | sí | — | Imagen del frontend (se construye después). |
| `db_tier` | no | `db-f1-micro` | Tier de Cloud SQL. |
| `db_name` | no | `shortener` | Nombre de la base de datos. |
| `db_user` | no | `shortener` | Usuario de la base de datos. |
| `evaluator_member` | no | `user:vdrestrepot@unal.edu.co` | Miembro IAM del evaluador. |

Las contraseñas (`DB_PASSWORD`, `SHARED_SECRET`) **no** son variables: las genera Terraform con
`random_password` y las guarda en Secret Manager. Nunca aparecen en texto plano en los `.tf`.

## Pasos manuales (lo único que no es Terraform)

```text
# 1. Crear el proyecto y vincular facturación (ajusta los IDs).
gcloud projects create MI_PROYECTO
gcloud billing projects link MI_PROYECTO --billing-account=XXXXXX-XXXXXX-XXXXXX

# 2. Crear el bucket del state (Terraform no puede crear el bucket que necesita
#    para arrancar). Debe ser privado; nunca lo hagas público.
#    Ya está creado: bucket-tfstate-url-shortener, location US-EAST1 (regional),
#    uniform_bucket_level_access=true, public_access_prevention=enforced.
#    Si lo recreas, usa estos mismos valores:
gcloud storage buckets create gs://bucket-tfstate-url-shortener \
  --project=MI_PROYECTO --location=US-EAST1 \
  --uniform-bucket-level-access --public-access-prevention
gcloud storage buckets update gs://bucket-tfstate-url-shortener --versioning

# 3. Credenciales para que Terraform actúe en tu nombre.
gcloud auth application-default login
```

## Orden de init y apply

El bucket del state está fijado en `backend.tf` (bloque completo:
`bucket-tfstate-url-shortener`, prefix `terraform/state`), así que `init` no
necesita `-backend-config`.

```text
terraform init

terraform plan
terraform apply
```

> El primer `apply` puede fallar con un `403` / `IAM_PERMISSION_DENIED` porque una API recién habilitada
> tarda unos segundos en propagarse. No es un error de tu código: espera un minuto y vuelve a correr
> `terraform apply`. Los `depends_on` hacia `google_project_service` reducen el problema.

Las imágenes (`backend_image`, `frontend_image`) deben existir en el Artifact Registry que crea este
Terraform antes de que Cloud Run arranque de verdad. El repositorio se crea en el primer `apply`; construye y
sube las imágenes (por ejemplo con Cloud Build) y vuelve a aplicar si es necesario.

## Primer apply (imágenes incluidas)

`backend_image` y `frontend_image` son la ruta **completa** de Artifact Registry de cada imagen, con la forma
`REGION-docker.pkg.dev/PROJECT/url-shortener/SERVICE:TAG`. El repositorio `url-shortener` lo crea este mismo
Terraform, así que las imágenes no pueden existir antes del primer `apply`. Secuencia sin dolor:

```text
REGION=us-east1
PROJECT=mi-proyecto
REPO=$REGION-docker.pkg.dev/$PROJECT/url-shortener

# 1. Init (el bucket del state ya está fijado en backend.tf).
terraform init

# 2. Crea SOLO el repositorio de imágenes (y las APIs de las que depende).
terraform apply -target=google_artifact_registry_repository.images

# 3. Construye, etiqueta y sube ambas imágenes a ese repo.
gcloud auth configure-docker $REGION-docker.pkg.dev
docker build -t $REPO/backend:v1  app/backend
docker build -t $REPO/frontend:v1 app/frontend
docker push $REPO/backend:v1
docker push $REPO/frontend:v1

# 4. Copia esas dos rutas en terraform.tfvars:
#      backend_image  = "us-east1-docker.pkg.dev/mi-proyecto/url-shortener/backend:v1"
#      frontend_image = "us-east1-docker.pkg.dev/mi-proyecto/url-shortener/frontend:v1"

# 5. Aplica el resto.
terraform apply
```

Los `Dockerfile` de cada servicio ya están en `app/backend/` y `app/frontend/`; ambos usan
`python:3.11-slim` y arrancan con `uvicorn main:app --host 0.0.0.0 --port $PORT`.

## Imágenes desde GitHub Actions (Workload Identity Federation)

El pipeline (`.github/workflows/ci.yml`) construye ambas imágenes en cada ejecución y, **solo en pushes a
`main`**, las sube a Artifact Registry con la etiqueta del commit (`:SHA`) y `:latest`. **No despliega**:
para llevar una imagen nueva a Cloud Run se sigue haciendo `terraform apply` a mano con la ruta nueva.

El runner no tiene navegador, así que no puede usar `gcloud auth login` ni `configure-docker`. En su lugar,
`github_ci.tf` crea un *pool* de Workload Identity, un proveedor OIDC limitado a este repositorio y la cuenta
de servicio `github-ci`, que solo tiene `roles/artifactregistry.writer` sobre el repositorio `url-shortener`.
GitHub intercambia su token OIDC por un token temporal de Google: **no existe ninguna llave JSON**.

Configuración, una sola vez:

```text
# 1. Crear los recursos (después de un apply normal, o junto con él).
terraform apply

# 2. Leer los dos valores que necesita GitHub.
terraform output github_workload_identity_provider
terraform output github_ci_service_account

# 3. En GitHub: Settings → Secrets and variables → Actions → pestaña *Variables*, crear:
#      GCP_WIF_PROVIDER        = valor de github_workload_identity_provider
#      GCP_CI_SERVICE_ACCOUNT  = valor de github_ci_service_account
#    (No son secretos: identifican recursos, no dan acceso por sí solos.)
```

Para desplegar una imagen que el pipeline ya subió:

```text
terraform apply -var="backend_image=us-east1-docker.pkg.dev/url-shortener-sen/url-shortener/backend:<SHA>"
```

Si el repositorio cambia de dueño o nombre, ajusta la variable `github_repository`. Un *pool* o proveedor
borrado queda reservado 30 días: tras un `terraform destroy`, volver a aplicar en ese plazo puede fallar con
`409 already exists`.

## Decisiones de diseño

- **Backend: ingress = ALL + `run.invoker = allUsers`, con `SHARED_SECRET` como control efectivo.** El
  backend usa `ingress = INGRESS_TRAFFIC_ALL` y concede `roles/run.invoker` a `allUsers`, así que es
  invocable públicamente en la capa de plataforma. No se despliega balanceador ni red privada. El control que
  realmente protege el backend es el **secreto compartido** a nivel de aplicación: el backend exige la
  cabecera `x-shared-secret` con el valor de `SHARED_SECRET` (Secret Manager → app) y rechaza con `401`
  cualquier petición sin él (`app/backend/main.py`).

  **Por qué `allUsers` y no la SA del frontend.** El frontend envía `x-shared-secret` pero **no** adjunta un
  ID token de Google (`app/frontend/main.py` no pone `Authorization: Bearer`, y no tocamos el código de la
  app). Con `ingress = ALL` y `run.invoker` restringido solo a la SA del frontend, Cloud Run rechaza en la
  capa de plataforma toda llamada que no presente ese ID token; como el frontend no lo adjunta, **todas las
  llamadas frontend→backend devolvían `403` antes de llegar a la app** (incluido `GET /health`). Restringir
  `run.invoker` a la SA del frontend requeriría que el frontend adjuntara un ID token de Google, lo cual está
  **fuera de alcance** (implicaría cambiar el código de la app). Por eso `run.invoker = allUsers` y
  `SHARED_SECRET` es el control reforzado: coincide con cómo el frontend llama realmente al backend.

  El frontend usa `ingress = INGRESS_TRAFFIC_ALL` y concede `run.invoker` a `allUsers`, por lo que es público.
- **Etiquetas.** Ambos servicios Cloud Run llevan `labels = { app = "url-shortener", role = ... }`
  (`role = "backend"` y `role = "frontend"`) para identificarlos y filtrarlos.
- **Conexión a la base de datos.** El backend monta la instancia de Cloud SQL como volumen y usa el socket
  Unix `/cloudsql/CONNECTION_NAME` en `DB_HOST`. La instancia no tiene IP pública.
- **Secretos.** `DB_PASSWORD` y `SHARED_SECRET` llegan a Cloud Run con `value_source.secret_key_ref`, nunca
  como texto plano. `SHARED_SECRET` es el mismo secreto en ambos servicios.
- **Mínimo privilegio.** Cada servicio tiene su cuenta de servicio: el backend accede a ambos secretos y a
  Cloud SQL (`roles/cloudsql.client`); el frontend accede solo a `SHARED_SECRET`.
