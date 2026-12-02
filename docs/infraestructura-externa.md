# Infraestructura externa

## Arquitectura

La infraestructura compartida se administra en stacks Docker Compose separados de los cuatro microservicios:

- **Traefik 3.6:** proxy inverso, terminación TLS, routing y balanceo.
- **Consul 2.0.4:** registro y descubrimiento de servicios.
- **MongoDB 7:** persistencia de documentos.
- **Red Docker externa:** `pdf-extractortext_pdf-network`, compartida por los stacks.

Kafka queda fuera del alcance actual.

## Descubrimiento y healthchecks

Traefik utiliza Consul Catalog como proveedor de servicios, con `watch: true`, `exposedByDefault: false` y `strictChecks: [passing]`. El proveedor Docker no está habilitado.

| Servicio | Puerto interno | Check HTTP de Consul |
|---|---:|---|
| Extractor | 80 | `/health` |
| Persistence | 8000 | `/health/ready` |
| Orchestrator | 8000 | `/api/v1/control/health/live` |
| Frontend | 80 | `/health` |

Cada servicio se registra al iniciar mediante `entrypoint-consul.sh`, con nombre, ID de instancia, dirección, puerto, tags de Traefik e intervalo de chequeo. Consul retira del catálogo saludable las instancias cuyo check no está `passing`.

**Distinción importante:** para Orchestrator, Consul y el healthcheck de Docker deben utilizar liveness. El endpoint `/api/v1/control/health/ready` sigue disponible para comprobar también Extractor y Persistence; puede devolver 503 si una dependencia no está disponible, sin que eso implique que el proceso Orchestrator esté caído.

Los tokens ACL y las credenciales se proporcionan mediante variables de entorno/archivos locales no versionados. No incluir valores secretos en el repositorio. El datacenter configurado en Consul es `dc1`.

## Routing y resiliencia

- Orchestrator: `Host(universidad.localhost) && PathPrefix(/api)`, entrypoint HTTPS y TLS.
- Router de Orchestrator: puerto backend 8000.
- Retry: 2 intentos, intervalo inicial 100 ms.
- Circuit Breaker: `NetworkErrorRatio() > 0.5 || ResponseCodeRatio(500, 600, 0, 600) > 0.5`, fallback de 10 segundos.
- Bulkhead de Traefik (InFlightReq): máximo 10 solicitudes en vuelo para el router de Orchestrator.

El middleware Retry conserva el comportamiento predeterminado de Traefik y no reintenta métodos no idempotentes. La resiliencia de Traefik complementa los controles implementados dentro de Orchestrator; no los sustituye.

## MongoDB

MongoDB se ejecuta en un Compose externo, unido a la red compartida y con volumen persistente. Su healthcheck realiza un ping autenticado. Persistence recibe la URI mediante `MONGODB_URI`; no se versionan credenciales.

La configuración actual utiliza el usuario de inicialización de MongoDB. Como mejora de seguridad, se recomienda un usuario específico de aplicación con permisos mínimos. Los backups deben programarse y su restauración debe probarse; no se afirma que exista una restauración validada hasta ejecutar esa prueba.

## Redis / Dragonfly

No se despliega Redis ni Dragonfly. La evaluación de Extractor concluyó que la caché local ofrece mejor resultado para el escenario medido; Persistence dispone de consultas MongoDB indexadas. Se evita sumar una dependencia externa sin una mejora demostrada. Kafka tampoco se despliega en esta etapa.

## Orden de arranque

1. Crear la red Docker compartida.
2. Iniciar MongoDB y comprobar su healthcheck.
3. Iniciar Consul.
4. Iniciar Traefik.
5. Iniciar Extractor y Persistence.
6. Iniciar Orchestrator y Frontend.
7. Comprobar registros, checks y routers.

## Verificaciones realizadas

- Los cuatro servicios aparecen registrados en Consul.
- Los checks de Extractor, Persistence, Frontend y Orchestrator se han observado en estado `passing`.
- Se comprobó el acceso HTTPS a `https://universidad.localhost/` y a `/api/v1/control/health`.
- En la prueba controlada de caída de Persistence, Orchestrator permaneció registrado y `passing` en Consul gracias al check de liveness.
- Al iniciar Persistence nuevamente, `/health/ready` respondió indicando conexión con MongoDB y la API pública respondió HTTP 200 con Orchestrator, Extractor y Persistence saludables.

## Verificaciones todavía pendientes

La prueba anterior valida el registro y la recuperación de la dependencia Persistence, pero no demuestra por sí sola todos los comportamientos de resiliencia de Traefik. Antes de afirmar que están probados, ejecutar pruebas específicas de Retry, Circuit Breaker, límite InFlightReq y retirada/reincorporación de una instancia backend. También debe verificarse la restauración de backups de MongoDB.
