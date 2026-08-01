# Bookstore Inventory API

API REST para administrar el inventario de una cadena de librerías y calcular precios de venta a partir de la tasa USD → moneda local.

El proyecto está hecho con Django REST Framework y PostgreSQL. Elegí separar la consulta de tasas de la vista para que un problema del proveedor externo no afecte el CRUD ni mezcle infraestructura con reglas de negocio.

## Decisiones importantes

- Los importes usan `Decimal`, no `float`, y se redondean a dos decimales con `ROUND_HALF_UP`.
- El ISBN se guarda sin espacios ni guiones. Además de contar 10 o 13 caracteres, se valida su dígito de control; así, dos formatos del mismo ISBN no pueden saltarse la restricción de unicidad.
- La tasa externa tiene timeout y reintentos cortos. Si sigue fallando, se usa `DEFAULT_EXCHANGE_RATE` y la respuesta lo hace visible con `rate_source: "default_fallback"`.
- Producción no inicia sin `DATABASE_URL`: evita desplegar accidentalmente con SQLite. SQLite se conserva únicamente para pruebas y arranque local rápido.
- `LOCAL_CURRENCY` y el margen son configuración, no valores enterrados en el código.

## Stack

- Python 3.12+
- Django 5.2 y Django REST Framework
- PostgreSQL 16
- Gunicorn
- Docker / Docker Compose
- OpenAPI con Swagger UI

## Inicio rápido con Docker

Requisito: Docker Desktop o Docker Engine con Compose.

```bash
cd bookstore-inventory-api
docker compose up --build
```

La API queda disponible en `http://localhost:8000`, la documentación interactiva en `http://localhost:8000/docs` y el health check en `http://localhost:8000/health`.

Compose levanta PostgreSQL, espera a que esté saludable, aplica las migraciones y arranca Gunicorn. Para detenerlo:

```bash
docker compose down
```

Usa `docker compose down -v` solamente si también quieres borrar los datos locales.

## Ejecución sin Docker

Requisitos: Python 3.12+ y, para usar PostgreSQL local, una instancia accesible.

```bash
python -m venv .venv
source .venv/bin/activate
pip install -r requirements-dev.txt
cp .env.example .env
```

Django no carga `.env` automáticamente. Exporta sus variables en tu shell o utiliza una herramienta como `direnv`. Para una prueba rápida sin `DATABASE_URL`, el entorno `development` usa SQLite:

```bash
unset DATABASE_URL
python manage.py migrate
python manage.py runserver
```

## Configuración

| Variable | Requerida en producción | Valor de ejemplo | Uso |
|---|---:|---|---|
| `ENVIRONMENT` | Sí | `production` | Activa las protecciones de producción |
| `SECRET_KEY` | Sí | valor aleatorio largo | Firma criptográfica de Django |
| `DATABASE_URL` | Sí | `postgresql://...` | PostgreSQL local o gestionado |
| `ALLOWED_HOSTS` | Sí | `.vercel.app,api.midominio.com` | Hosts aceptados por Django |
| `LOCAL_CURRENCY` | No | `EUR` | Moneda destino |
| `PROFIT_MARGIN_PERCENTAGE` | No | `40` | Margen aplicado al costo local |
| `DEFAULT_EXCHANGE_RATE` | No | `0.85` | Respaldo cuando falla la API |
| `EXCHANGE_RATE_TIMEOUT_SECONDS` | No | `5` | Timeout de la consulta externa |
| `EXCHANGE_RATE_API_URL` | No | URL del enunciado | Proveedor de tasa USD |

No incluyas secretos reales en `.env.example` ni en el repositorio.

## Endpoints

| Método | Ruta | Descripción |
|---|---|---|
| `POST` | `/books` | Crear libro |
| `GET` | `/books?page=1` | Listar con paginación |
| `GET` | `/books/{id}` | Obtener por ID |
| `PUT` | `/books/{id}` | Reemplazar los datos editables |
| `DELETE` | `/books/{id}` | Eliminar |
| `GET` | `/books/search?category=Literatura%20Clásica` | Buscar por categoría, sin distinguir mayúsculas |
| `GET` | `/books/low-stock?threshold=10` | Stock menor al umbral |
| `POST` | `/books/{id}/calculate-price` | Calcular y guardar precio sugerido |
| `GET` | `/health` | Estado de API y base de datos |
| `GET` | `/docs` | Swagger UI |
| `GET` | `/schema` | Esquema OpenAPI |

### Crear un libro

```bash
curl -X POST http://localhost:8000/books \
  -H 'Content-Type: application/json' \
  -d '{
    "title": "El Quijote",
    "author": "Miguel de Cervantes",
    "isbn": "978-84-376-0494-7",
    "cost_usd": "15.99",
    "stock_quantity": 25,
    "category": "Literatura Clásica",
    "supplier_country": "ES"
  }'
```

`selling_price_local`, `created_at` y `updated_at` son campos de solo lectura.

### Calcular el precio

```bash
curl -X POST http://localhost:8000/books/1/calculate-price
```

Respuesta de ejemplo:

```json
{
  "book_id": 1,
  "cost_usd": "15.99",
  "exchange_rate": "0.850000",
  "cost_local": "13.59",
  "margin_percentage": "40.00",
  "selling_price_local": "19.03",
  "currency": "EUR",
  "rate_source": "external_api",
  "calculation_timestamp": "2025-01-15T10:30:00Z"
}
```

La fórmula es `(cost_usd × exchange_rate) × 1.40`. Primero se redondea el costo local a centavos y luego el precio final.

## Errores

- `400`: datos o parámetros inválidos, ISBN duplicado.
- `404`: libro inexistente.
- `500`: configuración interna inválida o error no recuperable.
- `503`: tanto el proveedor como la tasa de respaldo están indisponibles/incorrectos.

Los errores controlados conservan una forma estable:

```json
{
  "error": {
    "code": 400,
    "details": {
      "cost_usd": ["Asegúrese de que este valor es mayor o igual a 0.01."]
    }
  }
}
```

## Pruebas y calidad

```bash
coverage run manage.py test
coverage report --show-missing
ruff check .
python manage.py check
python manage.py spectacular --validate --file schema.yml
```

La suite cubre CRUD, reglas inválidas, ISBN normalizado/duplicado, filtros, paginación, cálculo con API, fallback, persistencia del precio, 404 y health check. GitHub Actions ejecuta lint y exige al menos 85% de cobertura.

## Postman

Importa estos dos archivos:

- `postman/Bookstore Inventory API.postman_collection.json`
- `postman/Production.postman_environment.json`

Selecciona el entorno y ejecuta la colección completa. La petición **Crear libro** guarda automáticamente el ID devuelto en `book_id`; las demás peticiones lo reutilizan. **Eliminar libro** se ejecuta al final.

## Despliegue en Vercel + PostgreSQL gestionado

El repositorio incluye `vercel.json` y el adaptador WSGI en `api/index.py`.

1. Crea una base PostgreSQL gestionada (Neon, Supabase o Vercel Postgres).
2. Configura en Vercel `ENVIRONMENT=production`, `DEBUG=false`, `SECRET_KEY`, `DATABASE_URL`, `ALLOWED_HOSTS=.vercel.app`, `LOCAL_CURRENCY` y `DEFAULT_EXCHANGE_RATE`.
3. Ejecuta las migraciones una vez contra la base gestionada desde un entorno seguro:

   ```bash
   ENVIRONMENT=production SECRET_KEY='<secret>' DATABASE_URL='<managed-url>' \
     python manage.py migrate --noinput
   ```

4. Despliega con `vercel --prod`.
5. Verifica `/health`, ejecuta la colección de Postman contra la URL pública y actualiza `base_url` en el entorno exportado.

La URL de PostgreSQL es un secreto: debe vivir en el proveedor de despliegue y nunca en Git.
