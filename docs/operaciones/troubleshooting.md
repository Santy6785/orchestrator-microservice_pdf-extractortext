# Solución de Problemas - Microservicio Orquestador

## Orquestador no se registra en Consul

**Síntoma:** El contenedor del orquestador arranca pero no aparece en Consul Catalog.

**Verificar:**
1. Que el archivo `entrypoint-consul.sh` esté montado en el contenedor
2. Que las variables de entorno `CONSUL_HTTP_ADDR`, `SERVICE_NAME`, `SERVICE_PORT`, `SERVICE_HEALTH_PATH` estén definidas
3. Los logs del contenedor:
   ```bash
   docker logs orchestrator
   ```

## Healthcheck fallando en Consul

**Síntoma:** El check de un servicio muestra `critical` en Consul.

**Verificar:**
1. Que el endpoint de health responda:
   ```bash
   curl http://orchestrator:8000/api/v1/control/health
   ```
2. Que el contenedor esté en la red `pdf-extractortext_pdf-network`

## Orquestador no puede conectar a Extractor o Persistence

**Síntoma:** El orquestador no puede comunicarse con los servicios downstream.

**Verificar:**
1. Que Extractor y Persistence estén registrados en Consul
2. Que las URLs `EXTRACTOR_SERVICE_URL` y `PERSISTENCE_SERVICE_URL` sean correctas
3. Los logs del contenedor:
   ```bash
   docker logs orchestrator
   ```

## Circuit breaker abierto

**Síntoma:** Las llamadas a Extractor o Persistence fallan inmediatamente con error de circuit breaker.

**Verificar:**
1. Que los servicios downstream estén respondiendo
2. Que el circuit breaker se recupere automáticamente tras 30s (medio abierto)

## Bulkhead saturado

**Síntoma:** Las solicitudes al Extractor o Persistence fallan por concurrencia excedida.

**Verificar:**
1. Que no haya demasiadas peticiones concurrentes al mismo servicio
2. Que los límites de `max_concurrent` (10 para Extractor, 8 para Persistence) sean adecuados
