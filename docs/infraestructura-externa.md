# Infraestructura externa

## Arquitectura

La infraestructura se despliega separada de los cuatro microservicios.

- **Traefik 3.6:** reverse proxy, terminación TLS, routing y balanceo.
- **Consul:** registro y descubrimiento de servicios.
- **MongoDB 7:** persistencia de documentos.
- **Docker network:** `pdf-extractortext_pdf-network`, compartida por los stacks.

Kafka no forma parte de esta etapa.

## Service discovery

Traefik utiliza exclusivamente Consul Catalog como proveedor de servicios. Docker Provider no está habilitado.

| Servicio | Puerto | Healthcheck |
|---|---:|---|
| Extractor | 80 | `/health` |
| Persistence | 8000 | `/health/ready` |
| Orchestrator | 8000 | `/api/v1/control/health` |
| Frontend | 80 | `/health` |

Los servicios se registran en Consul mediante sus scripts de entrada y publican tags para configurar sus routers en Traefik.

Las credenciales y tokens se configuran mediante variables de entorno y no deben versionarse.

## Routing y resiliencia

- Frontend: `Host(universidad.localhost)`.
- Orchestrator: `Host(universidad.localhost) && PathPrefix(/api)`.
- Extractor: `Host(extractor.universidad.localhost) && PathPrefix(/extract)`.
- HTTPS mediante certificados TLS.
- Retry: dos intentos.
- Circuit Breaker: apertura ante una proporción superior al 50% de errores.
- Bulkhead: máximo de 10 solicitudes simultáneas en el router del Orchestrator.

El middleware Retry no habilita reintentos de métodos no idempotentes.

## MongoDB

MongoDB se ejecuta en un Compose externo y utiliza un volumen persistente `./data:/data/db`.

Persistence se conecta por la red Docker compartida mediante `MONGODB_URI`. La URI y las credenciales se mantienen fuera del repositorio.

El healthcheck verifica la disponibilidad de MongoDB mediante un ping autenticado.

El usuario configurado actualmente es el usuario root de inicialización. Se recomienda migrar a un usuario de aplicación con permisos limitados.

Los backups deben realizarse periódicamente y comprobarse mediante pruebas de restauración. No se consideran verificados hasta ejecutar una restauración.

## Redis / Dragonfly

No se despliega Redis ni Dragonfly en esta etapa.

La caché local de Extractor y las consultas indexadas de MongoDB son suficientes para el escenario actual. Se evita incorporar una dependencia externa sin una mejora demostrada.

## Orden de arranque

1. Crear la red Docker compartida.
2. Iniciar MongoDB y verificar su healthcheck.
3. Iniciar Consul.
4. Iniciar Traefik.
5. Iniciar Extractor y Persistence.
6. Iniciar Orchestrator y Frontend.
7. Verificar registros, checks y routers.

## Verificaciones

Se verificó el registro de los cuatro servicios en Consul, el enrutamiento HTTPS, los healthchecks y el procesamiento de documentos.

Las pruebas específicas de saturación, caída y recuperación de Traefik deben ejecutarse antes de considerar validada la resiliencia bajo carga.
