# Infraestructura y resiliencia del Orchestrator

La infraestructura compartida y su configuración efectiva están documentadas en [infraestructura-externa.md](infraestructura-externa.md). Los resultados reproducibles de las pruebas están en [pruebas/resiliencia.md](pruebas/resiliencia.md).

## Configuración efectiva de Traefik

El router de Orchestrator se descubre mediante Consul Catalog y aplica estos middlewares:

| Middleware | Configuración | Estado de prueba |
|---|---|---|
| Retry | 2 intentos; intervalo inicial 100 ms | Inconcluso: las solicitudes terminaron en 200, pero no se confirmó que Traefik ejecutara un reintento |
| Circuit Breaker | `NetworkErrorRatio() > 0.5 || ResponseCodeRatio(500, 600, 0, 600) > 0.5`; fallback 10 s | Validado: bloqueo temporal del router y recuperación |
| InFlightReq (Bulkhead) | 10 solicitudes simultáneas | Validado: 2 de 12 solicitudes concurrentes fueron rechazadas con 429 |

El límite de concurrencia corresponde al router de Orchestrator en Traefik; no reemplaza los límites internos de cada microservicio. Los reintentos de Traefik también son independientes de los reintentos implementados por los clientes HTTP internos.

## Healthchecks

- Consul y el healthcheck de Docker para Orchestrator utilizan `GET /api/v1/control/health/live`, que comprueba que el proceso responde sin depender de otros servicios.
- `GET /api/v1/control/health/ready` comprueba también Extractor y Persistence y puede devolver HTTP 503 cuando una dependencia no está disponible.
- La prueba controlada deteniendo Persistence confirmó que Orchestrator permaneció registrado y `passing` en Consul. Tras iniciar Persistence, readiness volvió a responder correctamente y la API pública respondió HTTP 200.

## Estado de las pruebas

Circuit Breaker y Bulkhead tienen evidencia funcional registrada. Retry quedó inconcluso y requiere una prueba instrumentada que permita observar los intentos del middleware y los tiempos exactos de caída, envío y recuperación. El balanceo entre varias réplicas y la retirada/reincorporación de instancias tampoco se validaron en esta sesión.

Consultar [infraestructura-externa.md](infraestructura-externa.md) para el estado global y [pruebas/resiliencia.md](pruebas/resiliencia.md) para el procedimiento detallado.
