# Pruebas de resiliencia de Traefik y Orchestrator

**Fecha de ejecución:** 2026-12-02  
**Entorno:** Docker Compose local, red `pdf-extractortext_pdf-network`, Traefik + Consul Catalog.  
**Alcance:** middlewares del router de Orchestrator descubiertos mediante tags de Consul. Estas pruebas no deben confundirse con los mecanismos internos de `app/clients/base.py`.

## Configuración bajo prueba

| Middleware | Configuración observada |
|---|---|
| Retry | `attempts=2`, `initialInterval=100ms` |
| Circuit Breaker | `NetworkErrorRatio() > 0.5 || ResponseCodeRatio(500, 600, 0, 600) > 0.5`; `fallbackDuration=10s` |
| Bulkhead (InFlightReq) | `amount=10` solicitudes en vuelo |

## Resultados

| Funcionalidad | Resultado | Evidencia |
|---|---|---|
| Circuit Breaker | **Validado** | Durante la caída de Persistence, readiness devolvió 503. Después de 8 consultas, también liveness recibió 503 a través de Traefik, consistente con el circuito abierto. Tras recuperar Persistence, las respuestas siguieron en 503 a los 12 s y volvieron a 200 luego de otros 12 s. |
| Bulkhead | **Validado** | En 12 solicitudes concurrentes, 10 atravesaron el límite y llegaron a la aplicación (que respondió 409 por checksum duplicado); las otras 2 fueron rechazadas con 429 y el mensaje `max connections reached: 10`. |
| Retry | **Inconcluso** | Durante dos intentos de desconexión breve de Orchestrator, el GET de liveness terminó en 200 y el contenedor quedó healthy. No se registró con precisión si la petición salió mientras el backend estaba desconectado ni si Traefik ejecutó un reintento. El 200 no prueba por sí solo el funcionamiento de Retry. |
| Balanceo de Orchestrator | **Validado** | Con dos réplicas healthy, 30 GET independientes con `X-Request-ID` únicos respondieron HTTP 200. Los logs registraron 15 solicitudes en `orchestrator-1` y 15 en `orchestrator-2`. |
| Balanceo de Extractor | **Validado** | Con cinco réplicas, 30 POST a través de Traefik respondieron HTTP 200 y los logs registraron 6 solicitudes por instancia. |
| Retirada de Extractor unhealthy | **Validado** | Se pausó `extractor-3`. Consul marcó su check HTTP como `critical` por timeout. Mientras tanto, 10/10 POST a través de Traefik respondieron HTTP 200. |
| Recuperación de Extractor | **Validado** | Después de reanudar el contenedor, el check de Consul volvió a `passing`. |

## Prueba de Circuit Breaker

1. Confirmar que `GET https://universidad.localhost/api/v1/control/health` responde 200.
2. Detener Persistence: `docker compose stop persistence`.
3. Enviar 8 solicitudes GET a `/api/v1/control/health`, separadas aproximadamente 300 ms.
4. Consultar `/api/v1/control/health/live`. Durante la prueba también respondió 503, aunque liveness en la aplicación no depende de Persistence; esto es consistente con que Traefik haya abierto el circuito del router.
5. Iniciar Persistence: `docker compose start persistence`.
6. Se observó que liveness/readiness seguían devolviendo 503 luego de 12 segundos y ambas volvieron a 200 tras otros 12 segundos.
7. Confirmar el estado de los contenedores con `docker compose ps`.

**Resultado:** se observó apertura y recuperación del circuito. El tiempo medido fue aproximado y no representa un SLA ni una medición aislada del parámetro `fallbackDuration`.

## Prueba de Bulkhead

Se utilizó el endpoint seguro de carga de documentos:

`POST https://universidad.localhost/api/v1/documents/upload`

Se enviaron 12 solicitudes concurrentes mediante PowerShell Jobs, usando copias locales del mismo PDF. Las copias tenían nombres distintos, pero el contenido binario era idéntico y, por tanto, compartían checksum.

Resultado observado:

- 10 solicitudes llegaron a la aplicación y respondieron `409 duplicate_document`; el cuerpo indicó que el checksum ya existía.
- 2 solicitudes fueron rechazadas por el middleware con `429` y el mensaje `max connections reached: 10`.
- Los rechazos ocurrieron en aproximadamente 0,10 segundos.

El 409 no es un rechazo del Bulkhead: confirma que la solicitud superó el middleware y llegó a la lógica de duplicados. La evidencia del límite es el rechazo de las solicitudes 11 y 12 con el mensaje explícito de máximo 10 conexiones.

## Prueba de Retry

Configuración declarada en Consul para el router de Orchestrator: dos intentos y un intervalo inicial de 100 ms.

Se realizaron dos pruebas controladas desconectando brevemente el contenedor `orchestrator` de la red compartida y reconectándolo con su IP original. En ambas, el GET a `/api/v1/control/health/live` terminó en HTTP 200 y el contenedor quedó healthy.

**Limitación:** el procedimiento usó una reconexión programada en paralelo y no guardó marcas temporales del instante exacto de envío de la petición frente al instante de reconexión. Por eso no se puede descartar que la petición haya llegado después de la reconexión. El resultado es compatible con Retry, pero la ejecución funcional queda **inconclusa**.

Para cerrar esta validación se necesita una prueba instrumentada que registre el momento del fallo, los intentos del middleware y la respuesta final (por ejemplo, logs DEBUG/observabilidad de Traefik o un backend de prueba que registre cada llegada). No se debe afirmar que Retry fue probado hasta contar con esa evidencia.

## Prueba de retirada y recuperación automática de Extractor

Se ejecutaron cinco réplicas de Extractor. Se identificó el contenedor `pdf-extractortext-microservice-extractor-3` y se pausó temporalmente con `docker pause`, manteniéndolo registrado en Consul pero sin capacidad de responder al healthcheck HTTP.

Después de 15 segundos, Consul informó:

- Check de agente `serfHealth`: `passing`.
- Check de servicio `service:extractor-aab7f3377c4c`: `critical`.
- Salida del check: timeout al consultar `http://172.18.0.7:80/health`.

Con la instancia en estado crítico se enviaron 10 solicitudes POST concurrentes a `http://traefik:8080/api/v1/extract`. **Las 10 respondieron HTTP 200.** Esto demuestra que el tráfico siguió siendo atendido por las otras cuatro instancias saludables y que Traefik no dirigió solicitudes a la instancia no disponible.

Finalmente se ejecutó `docker unpause`. Tras 12 segundos, Consul mostró nuevamente los cinco checks de servicio en estado `passing`, incluida la instancia reanudada.

La configuración de Traefik Consul Catalog usa `strictChecks: [passing]`, por lo que las instancias con checks críticos quedan fuera de los backends elegibles.

## Recomendaciones y límites

- No usar un 409 de duplicado como evidencia de Retry o de rechazo del Bulkhead.
- No usar una respuesta 503 normal de readiness como evidencia aislada de Circuit Breaker; en esta prueba, la respuesta 503 adicional de liveness fue la señal que indicó que Traefik estaba bloqueando el router.
- El Retry de Traefik y los reintentos de los clientes internos de Orchestrator son mecanismos distintos.
- Los reintentos de solicitudes POST pueden repetir una operación si el backend alcanzó a procesarla antes de un fallo de red. Evitar pruebas con operaciones no idempotentes salvo que el escenario esté diseñado para ello.
- El balanceo de carga de Orchestrator y Extractor, así como la retirada y reincorporación automática de Extractor unhealthy, quedaron validados.
- Retry continúa inconcluso y requiere instrumentación adicional.
