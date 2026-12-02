# Infraestructura y resiliencia del Orchestrator

La infraestructura compartida y su configuración efectiva están documentadas en [infraestructura-externa.md](infraestructura-externa.md).

## Configuración efectiva de Traefik

El router de Orchestrator se descubre mediante Consul Catalog y aplica estos middlewares:

| Middleware | Configuración |
|---|---|
| Retry | 2 intentos; intervalo inicial 100 ms |
| Circuit Breaker | `NetworkErrorRatio() > 0.5 || ResponseCodeRatio(500, 600, 0, 600) > 0.5`; fallback 10 s |
| InFlightReq (Bulkhead) | 10 solicitudes simultáneas |

Los métodos no idempotentes no se reintentan. El límite de concurrencia corresponde al router de Orchestrator en Traefik; no reemplaza los límites internos de cada microservicio.

## Healthchecks

- Consul y el healthcheck de Docker para Orchestrator utilizan `GET /api/v1/control/health/live`, que comprueba que el proceso responde sin depender de otros servicios.
- `GET /api/v1/control/health/ready` comprueba también Extractor y Persistence y puede devolver HTTP 503 cuando una dependencia no está disponible.
- La prueba controlada realizada deteniendo Persistence confirmó que Orchestrator permaneció registrado y `passing` en Consul. Tras iniciar Persistence, su readiness volvió a responder correctamente y la API pública respondió HTTP 200.

## Estado de las pruebas de resiliencia

La configuración de Retry, Circuit Breaker e InFlightReq está declarada en los tags que Consul entrega a Traefik. La prueba de caída de Persistence valida el healthcheck de liveness y la continuidad del registro de Orchestrator; no debe presentarse como prueba funcional de los tres middlewares.

Quedan por ejecutar pruebas específicas de Retry, Circuit Breaker e InFlightReq bajo fallos/concurrencia controlados. Consultar [infraestructura-externa.md](infraestructura-externa.md) para el estado global de la infraestructura.
