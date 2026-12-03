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
| `iam_evaluator.tf` | Los dos roles del evaluador (sección 5). |
| `outputs.tf` | `frontend_url`, `backend_url`, `sql_instance_connection_name`, `project_id`. |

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

## Decisiones de diseño

- **Backend no público.** El backend usa `ingress = INGRESS_TRAFFIC_INTERNAL_LOAD_BALANCER` y solo la cuenta
  de servicio del frontend tiene `roles/run.invoker` sobre él. Así no recibe llamadas directas desde internet
  pero el frontend sí lo alcanza. El frontend usa `ingress = INGRESS_TRAFFIC_ALL` y concede `run.invoker` a
  `allUsers`, por lo que es público.
- **Conexión a la base de datos.** El backend monta la instancia de Cloud SQL como volumen y usa el socket
  Unix `/cloudsql/CONNECTION_NAME` en `DB_HOST`. La instancia no tiene IP pública.
- **Secretos.** `DB_PASSWORD` y `SHARED_SECRET` llegan a Cloud Run con `value_source.secret_key_ref`, nunca
  como texto plano. `SHARED_SECRET` es el mismo secreto en ambos servicios.
- **Mínimo privilegio.** Cada servicio tiene su cuenta de servicio: el backend accede a ambos secretos y a
  Cloud SQL (`roles/cloudsql.client`); el frontend accede solo a `SHARED_SECRET`.
