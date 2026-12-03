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
| `backend.tf` | *State* remoto en un bucket de GCS (config parcial: el bucket se pasa en `init`). |
| `providers.tf` | Configura los providers con `project_id` y `region`. |
| `variables.tf` | Variables de entrada. Sin valores secretos por defecto. |
| `apis.tf` | Habilita las APIs necesarias; los recursos usan `depends_on` hacia ellas. |
| `artifact_registry.tf` | Repositorio Docker para las imágenes. |
| `sql.tf` | Instancia Postgres 15 `db-f1-micro`, base `shortener`, usuario `shortener`. |
| `secrets.tf` | Secretos `DB_PASSWORD` y `SHARED_SECRET` (generados, con versión). |
| `cloud_run.tf` | Los dos servicios Cloud Run, sus cuentas de servicio y permisos. |
| `network.tf` | VPC y subred privadas para que el frontend alcance al backend interno. |
| `iam_evaluator.tf` | Los dos roles del evaluador (sección 5). |
| `outputs.tf` | `frontend_url`, `backend_url`, `sql_instance_connection_name`, `project_id`. |

Las imágenes se construyen a partir de los `Dockerfile` de cada servicio (`app/backend/Dockerfile`
y `app/frontend/Dockerfile`), no desde Terraform.

## Variables que debes proporcionar

Copia `terraform.tfvars.example` a `terraform.tfvars` (ignorado por git) y complétalo:

| Variable | Obligatoria | Por defecto | Qué es |
|---|---|---|---|
| `project_id` | sí | — | ID de tu proyecto de Google Cloud. |
| `region` | no | `us-central1` | Región de Cloud Run, Cloud SQL y Artifact Registry. |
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
gcloud storage buckets create gs://MI-BUCKET-STATE \
  --project=MI_PROYECTO --location=us-central1 \
  --uniform-bucket-level-access
gcloud storage buckets update gs://MI-BUCKET-STATE --versioning

# 3. Credenciales para que Terraform actúe en tu nombre.
gcloud auth application-default login
```

## Orden de init y apply

```text
# El bucket del state se pasa aquí (backend parcial).
terraform init -backend-config="bucket=MI-BUCKET-STATE"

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
REGION=us-central1
PROJECT=mi-proyecto
REPO=$REGION-docker.pkg.dev/$PROJECT/url-shortener

# 1. Init con el bucket del state.
terraform init -backend-config="bucket=MI-BUCKET-STATE"

# 2. Crea SOLO el repositorio de imágenes (y las APIs de las que depende).
terraform apply -target=google_artifact_registry_repository.images

# 3. Construye, etiqueta y sube ambas imágenes a ese repo.
gcloud auth configure-docker $REGION-docker.pkg.dev
docker build -t $REPO/backend:v1  app/backend
docker build -t $REPO/frontend:v1 app/frontend
docker push $REPO/backend:v1
docker push $REPO/frontend:v1

# 4. Copia esas dos rutas en terraform.tfvars:
#      backend_image  = "us-central1-docker.pkg.dev/mi-proyecto/url-shortener/backend:v1"
#      frontend_image = "us-central1-docker.pkg.dev/mi-proyecto/url-shortener/frontend:v1"

# 5. Aplica el resto.
terraform apply
```

Los `Dockerfile` de cada servicio ya están en `app/backend/` y `app/frontend/`; ambos usan
`python:3.11-slim` y arrancan con `uvicorn main:app --host 0.0.0.0 --port $PORT`.

## Decisiones de diseño

- **Backend no público (opción elegida: ingress interno + Direct VPC egress).** El backend usa
  `ingress = INGRESS_TRAFFIC_INTERNAL`: Cloud Run bloquea **todo** el tráfico de internet en el perímetro de
  red, antes incluso de evaluar IAM. Solo llega tráfico desde la VPC del proyecto (`network.tf`). El frontend
  sale a esa VPC con **Direct VPC egress** (`vpc_access` con `egress = ALL_TRAFFIC`), así su petición a la URL
  `run.app` del backend viaja por la ruta interna de Google y el ingress interno la acepta.

  - **Por qué `allUsers` en `run.invoker` del backend y no solo la SA del frontend.** El frontend se autentica
    ante el backend con la cabecera `SHARED_SECRET`, **no** con un ID token de Google (`app/frontend/main.py`
    no adjunta `Authorization: Bearer`, y no podemos modificar el código de la app). Un binding `run.invoker`
    restringido a la SA del frontend devolvería `403` en cada petición real. La seguridad descansa entonces en
    dos capas que sí se cumplen: (1) el ingress `INTERNAL` descarta internet antes de IAM, de modo que
    `allUsers` significa en la práctica "cualquiera que haya llegado por la VPC"; (2) el backend rechaza toda
    petición sin la cabecera `SHARED_SECRET` correcta.
  - **Trade-off frente al Internal HTTP(S) Load Balancer.** La opción (a) "pura" del enunciado (NEG serverless
    + backend service interno + URL map + target proxy + forwarding rule + conector de VPC Access) logra el
    mismo objetivo —backend fuera de internet, frontend lo alcanza— pero con muchos más recursos. Para una
    única llamada servicio-a-servicio dentro del mismo proyecto es desproporcionada: Direct VPC egress contra
    un servicio de ingress interno es el patrón GA recomendado por Google para este caso y deja `BACKEND_URL`
    como la URL `run.app` del backend sin cambios de código. Elegimos esta variante por eso. El LB interno
    aportaría valor si hubiese que exponer una IP interna estable, varios backends tras un mismo frontend, o
    reglas de ruteo/host; aquí no aplica.

  El frontend usa `ingress = INGRESS_TRAFFIC_ALL` y concede `run.invoker` a `allUsers`, por lo que es público.
- **Conexión a la base de datos.** El backend monta la instancia de Cloud SQL como volumen y usa el socket
  Unix `/cloudsql/CONNECTION_NAME` en `DB_HOST`. La instancia no tiene IP pública.
- **Secretos.** `DB_PASSWORD` y `SHARED_SECRET` llegan a Cloud Run con `value_source.secret_key_ref`, nunca
  como texto plano. `SHARED_SECRET` es el mismo secreto en ambos servicios.
- **Mínimo privilegio.** Cada servicio tiene su cuenta de servicio: el backend accede a ambos secretos y a
  Cloud SQL (`roles/cloudsql.client`); el frontend accede solo a `SHARED_SECRET`.
