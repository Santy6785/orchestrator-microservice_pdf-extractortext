# Pruebas de Routing (Traefik) - Microservicio Orchestrator

## Estado: Routing básico, TLS y balanceo verificados

### Routing por Host y PathPrefix

El router de Orchestrator se descubre a través de Consul Catalog y utiliza la regla `Host(`universidad.localhost`) && PathPrefix(`/api`)`, entrypoint HTTPS, TLS y backend en el puerto 8000.

| URL probada | Código HTTP | Resultado |
|---|---:|---|
| `https://universidad.localhost/` | 200 | Frontend servido correctamente |
| `https://universidad.localhost/health` | 200 | Health del Frontend |
| `https://universidad.localhost/api/v1/control/health/live` | 200 | Liveness de Orchestrator |
| `https://universidad.localhost/api/v1/control/health` | 200 | Readiness compuesta de Orchestrator, Extractor y Persistence |

### TLS

**Estado:** Funcionando. Se comprobó el acceso HTTPS a `universidad.localhost` con `curl.exe -k`. Los certificados mkcert para `universidad.localhost` y wildcards `*.universidad.localhost` están configurados en Traefik.

### Prioridad de router

| Router | Prioridad | Estado |
|---|---:|---|
| Orchestrator | 20 | Verificado para el prefijo `/api` |
| Frontend | 1 | La ruta raíz respondió 200 |

## Balanceo entre réplicas de Orchestrator

**Estado: Validado el 2026-12-02.**

Se levantaron dos instancias con:

```powershell
docker compose up -d --scale orchestrator=2 orchestrator
docker compose ps orchestrator
```

Ambas instancias aparecieron `healthy`. Se enviaron 30 solicitudes GET independientes a `/api/v1/control/health/live`, cada una con un `X-Request-ID` distinto (`lb-test-01` a `lb-test-30`). Las 30 respondieron HTTP 200.

Se inspeccionaron los logs de ambos contenedores y se encontró la siguiente distribución:

| Instancia | Solicitudes recibidas |
|---|---:|
| orchestrator-1 | 15 |
| orchestrator-2 | 15 |
| **Total** | **30** |

Luego se redujo el servicio a una réplica con `docker compose up -d --scale orchestrator=1 orchestrator`; la segunda instancia fue retirada y `GET /api/v1/control/health` volvió a responder HTTP 200 con Orchestrator, Extractor y Persistence saludables.

## Balanceo entre réplicas de Extractor

**Estado: Validado el 2026-12-02.**

Se ejecutaron cinco réplicas de Extractor y se enviaron 30 solicitudes POST independientes a través de Traefik a `/api/v1/extract`, con identificadores `extractor-lb-01` a `extractor-lb-30`. Se utilizó el mismo PDF de prueba en todas las solicitudes.

Las 30 solicitudes respondieron HTTP 200. La inspección de los logs confirmó una distribución uniforme:

| Instancia | Solicitudes recibidas |
|---|---:|
| extractor-1 | 6 |
| extractor-2 | 6 |
| extractor-3 | 6 |
| extractor-4 | 6 |
| extractor-5 | 6 |
| **Total** | **30** |

Durante la corrección del enrutamiento se comprobó también que el router interno de Extractor debe contemplar tanto `PathPrefix(`/api/v1/extract`)` como `Path(`/health`)`. Esta última ruta permite que Orchestrator consulte el healthcheck de Extractor a través de Traefik; sin ella, la comprobación recibía 404 y readiness devolvía 503.

## Retirada y reincorporación automática de Extractor unhealthy

**Estado: Validado el 2026-12-02.**

Se pausó el contenedor `pdf-extractortext-microservice-extractor-3` para simular una instancia que sigue registrada pero no responde. Después de esperar el intervalo de healthcheck, Consul informó el check de servicio como `critical` por timeout al consultar `http://172.18.0.7:80/health`.

Mientras la instancia permanecía pausada, se enviaron 10 solicitudes POST concurrentes a través de Traefik a `/api/v1/extract`. Las 10 respondieron HTTP 200, mostrando que el tráfico continuó siendo atendido por las otras instancias saludables. Al reanudar el contenedor, el check volvió a `passing` y la instancia quedó nuevamente registrada como saludable.

Esta prueba valida la exclusión por healthcheck crítico y la reincorporación tras la recuperación. Se apoya en la configuración de Traefik Consul Catalog con `strictChecks: [passing]`.

## Pruebas pendientes

| Prueba | Estado | Motivo |
|---|---|---|
| Retirada automática de una instancia unhealthy | Validada | Consul marcó la instancia como `critical`; 10/10 solicitudes respondieron HTTP 200 sin ella |
| Reincorporación automática de una instancia unhealthy | Validada | Tras reanudar el contenedor, Consul volvió a mostrar el check como `passing` |
| Retry de Traefik | Inconcluso | No se registraron de forma concluyente los intentos del middleware |

La prueba de resiliencia de Circuit Breaker, Bulkhead y Retry se documenta en [resiliencia.md](resiliencia.md).
