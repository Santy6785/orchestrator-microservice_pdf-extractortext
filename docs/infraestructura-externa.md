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

Cada servicio se registra al iniciar mediante `entrypoint-consul.sh`, con nombre, ID de instancia, dirección, puerto, tags de Traefik e intervalo de chequeo. Consul y Traefik consideran saludables las instancias cuyo check está `passing`.

Para Extractor, el router interno de Traefik debe enrutar tanto `PathPrefix(`/api/v1/extract`)` como `Path(`/health`)`, usando el servicio interno en el puerto 80. Incluir `/health` permite que Orchestrator consulte el healthcheck de Extractor a través de Traefik; si esa ruta no está contemplada, la consulta devuelve 404 y readiness de Orchestrator puede responder 503 aunque Extractor esté saludable.

**Distinción importante:** para Orchestrator, Consul y el healthcheck de Docker utilizan liveness. El endpoint `/api/v1/control/health/ready` sigue disponible para comprobar también Extractor y Persistence; puede devolver 503 si una dependencia no está disponible, sin que eso implique que el proceso Orchestrator esté caído.

Los tokens ACL y las credenciales se proporcionan mediante variables de entorno/archivos locales no versionados. No incluir valores secretos en el repositorio. El datacenter configurado en Consul es `dc1`.

## Routing y resiliencia

- Router de Orchestrator: `Host(`universidad.localhost`) && PathPrefix(`/api`)`, entrypoint HTTPS, TLS y puerto backend 8000.
- Retry: `attempts=2`, intervalo inicial de 100 ms.
- Circuit Breaker: `NetworkErrorRatio() > 0.5 || ResponseCodeRatio(500, 600, 0, 600) > 0.5`, fallback de 10 segundos.
- Bulkhead de Traefik (`InFlightReq`): máximo 10 solicitudes en vuelo para el router de Orchestrator.

La API de Traefik confirmó que los tres middlewares están habilitados y asociados a `orchestrator@consulcatalog`. Para Retry, la API informó `attempts=2` e `initialInterval=100ms`. **La configuración activa está comprobada; la ejecución efectiva de un reintento ante un fallo no quedó demostrada de forma concluyente.** Las pruebas dieron respuestas HTTP 200 durante desconexiones/pausas, pero no permitieron diferenciar un reintento de la selección directa de una réplica saludable. La validación funcional de Retry queda inconclusa y requerirá instrumentación de los intentos y marcas temporales.

La resiliencia de Traefik complementa los controles implementados dentro de Orchestrator; no los sustituye. Retry puede volver a enviar la solicitud ante errores de conexión; tener especial cuidado con operaciones no idempotentes porque un reintento podría repetir una operación cuyo resultado no llegó al cliente.

## MongoDB

MongoDB se ejecuta en un Compose externo, unido a la red compartida y con volumen persistente. Su healthcheck realiza un ping autenticado. Persistence recibe la URI mediante `MONGODB_URI`; no se versionan credenciales.

La configuración actual utiliza el usuario de inicialización de MongoDB. Como mejora de seguridad, se recomienda un usuario específico de aplicación con permisos mínimos. La política de backup/restauración de MongoDB queda explícitamente fuera del alcance de este issue.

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
- Los checks de Extractor, Persistence, Frontend y Orchestrator se observaron en estado `passing`.
- Se comprobó el acceso HTTPS a `https://universidad.localhost/`, `/health` y `/api/v1/control/health`; las respuestas fueron HTTP 200.
- En la prueba controlada de caída de Persistence, Orchestrator permaneció registrado y `passing` en Consul gracias al check de liveness.
- Al iniciar Persistence nuevamente, `/health/ready` respondió indicando conexión con MongoDB y la API pública respondió HTTP 200 con Orchestrator, Extractor y Persistence saludables.
- Circuit Breaker: se observó bloqueo temporal del router (503 también en liveness) y recuperación posterior a 200 tras restaurar Persistence.
- Bulkhead: de 12 solicitudes concurrentes, 10 llegaron a la aplicación y 2 fueron rechazadas con HTTP 429 y el mensaje `max connections reached: 10`.
- Retry: la API de Traefik mostró el middleware enabled, asociado al router, con 2 intentos y 100 ms de intervalo inicial. Una prueba adicional pausó la segunda réplica de Orchestrator; el GET de liveness respondió HTTP 200 (`{"orchestrator":"alive"}`) en 3,435 s, frente a un timeout configurado en el cliente de 3 s. Al reanudarla, ambas réplicas quedaron healthy. Este resultado no demuestra por sí solo que Traefik haya ejecutado un reintento; la prueba funcional queda inconclusa.
- Balanceo de Orchestrator: con dos réplicas healthy, se enviaron 30 GET independientes con identificadores únicos. Las 30 respondieron HTTP 200 y los logs mostraron 15 solicitudes atendidas por cada instancia.
- Balanceo de Extractor: con cinco réplicas, se enviaron 30 POST a través de Traefik; las 30 respondieron HTTP 200 y los logs mostraron 6 solicitudes atendidas por cada instancia.
- Retirada de Extractor unhealthy: se pausó una de las cinco réplicas. Consul marcó su check HTTP como `critical` por timeout; durante la pausa, 10/10 solicitudes POST a través de Traefik respondieron HTTP 200.
- Recuperación de Extractor: después de reanudar el contenedor, el check de Consul volvió a `passing` para las cinco instancias.

Los pasos, comandos y resultados de las pruebas de routing y resiliencia están en [pruebas/routing.md](pruebas/routing.md) y [pruebas/resiliencia.md](pruebas/resiliencia.md).

## Verificaciones pendientes

- Prueba concluyente de Retry con registro de los intentos del middleware y marcas temporales.
- Confirmar reproducibilidad integral de los Compose externos y alineación final de todos los Compose de aplicación.
