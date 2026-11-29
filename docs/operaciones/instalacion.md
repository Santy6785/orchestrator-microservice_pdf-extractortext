# Instalación desde Cero - Microservicio Orquestador

## Requisitos previos

- Docker Desktop instalado y en ejecución
- [`uv`](https://docs.astral.sh/uv/) instalado (para ejecutar pruebas en el host)
- La red `pdf-extractortext_pdf-network` debe existir (creada por la infraestructura externa en `Dockers/`)
- Consul y Traefik deben estar levantados (infraestructura externa en `Dockers/`)

## Paso 1: Configurar variables de entorno

Copiar `.env.example` a `.env` y completar los valores:

```bash
cp .env.example .env
```

Editar `.env` con los valores reales (no commitear este archivo):

```env
EXTRACTOR_SERVICE_URL=http://extractor:80
PERSISTENCE_SERVICE_URL=http://persistence:8000
CONSUL_HTTP_ADDR=consul:8500
CONSUL_HTTP_TOKEN=
INTERNAL_CONTROL_TOKEN=
```

## Paso 2: Levantar el servicio

Desde el directorio `orchestrator-microservice_pdf-extractortext/`:

```bash
docker compose up -d --build
```

## Paso 3: Verificar el despliegue

```bash
# Verificar que el contenedor esté arriba
docker ps --filter "name=orchestrator"

# Verificar registro en Consul
docker exec consul curl -s http://127.0.0.1:8500/v1/catalog/service/orchestrator

# Verificar health check
curl http://orchestrator:8000/api/v1/control/health

# Verificar routing por Traefik (desde dentro de la red Docker)
docker exec consul curl -s -o /dev/null -w "%{http_code}" -H "Host: universidad.localhost" https://traefik:443/api/v1/control/health -k
# Resultado esperado: 200
```

## Orden de arranque del sistema completo

1. Consul
2. Traefik
3. MongoDB
4. Persistence
5. Extractor
6. **Orchestrator** (depende de Extractor y Persistence)
7. Frontend

## Comandos de parada

```bash
docker compose down
```
