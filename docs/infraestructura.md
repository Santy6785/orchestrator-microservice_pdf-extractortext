# Infraestructura y Resiliencia del Orquestador

## 1. Objetivo

El microservicio Orchestrator coordina las solicitudes de la aplicación PDF Extractor Text. Recibe las peticiones del cliente y se comunica con los microservicios Extractor y Persistence.

Para mejorar la disponibilidad y evitar la propagación de fallos, se utiliza Traefik como proxy inverso y balanceador, junto con Consul como servicio de descubrimiento.

## 2. Arquitectura implementada

Los componentes involucrados son:

- **Traefik:** recibe las solicitudes HTTP/HTTPS, aplica las reglas de routing y ejecuta los middlewares.
- **Consul:** mantiene el registro de los microservicios y sus respectivos tags.
- **Orchestrator:** coordina las operaciones entre los servicios Extractor y Persistence.

El registro del orquestador en Consul se realiza mediante los tags definidos en la variable de entorno `TRAEFIK_TAGS_JSON`.

## 3. Middlewares de resiliencia

Se configuraron tres middlewares en el router del orquestador.

### 3.1 InFlightReq (control de concurrencia)

Limita la cantidad de solicitudes simultáneas que pueden procesarse.

Configuración:

- Límite: 20 solicitudes simultáneas.
- Las solicitudes que superan el límite reciben HTTP 429.

Su objetivo es evitar que el orquestador acumule una cantidad excesiva de solicitudes concurrentes.

### 3.2 Circuit Breaker

Permite detectar una proporción elevada de errores y dejar de enviar temporalmente solicitudes al servicio cuando se considera que está fallando.

Expresión configurada:

`ResponseCodeRatio(500,600,0,600) > 0.25 || NetworkErrorRatio() > 0.10`

Parámetros:

- Período de evaluación: 5 segundos.
- Duración de fallback: 10 segundos.
- Período de recuperación: 10 segundos.

Cuando el circuito se encuentra abierto, Traefik puede responder con HTTP 503.

### 3.3 Retry

Permite realizar nuevos intentos ante determinados fallos de comunicación con el backend.

Configuración:

- Cantidad de intentos: 2.
- Intervalo inicial: 100 ms.
- No se habilitaron reintentos para métodos no idempotentes.

Esto último es importante porque el endpoint de extracción utiliza POST y no queremos provocar procesamientos duplicados de archivos PDF.

## 4. Integración con Consul y Traefik

El orquestador publica sus tags de Traefik mediante `TRAEFIK_TAGS_JSON`.

Se verificó que:

1. Docker Compose interpreta correctamente la variable.
2. El contenedor recibe los tags configurados.
3. Consul registra los tags del servicio.
4. Traefik crea los tres middlewares.
5. Los tres middlewares aparecen asociados al router del orquestador.

Durante la configuración se detectó que una variable de entorno antigua de PowerShell sobrescribía el valor del archivo `.env`. Se solucionó eliminando la variable de la sesión actual:

`Remove-Item Env:TRAEFIK_TAGS_JSON`

También se eliminó el tag `retryNonIdempotentMethod`, que provocaba un error de interpretación en Traefik. Se conserva el comportamiento predeterminado, que no reintenta métodos no idempotentes.

## 5. Verificaciones realizadas

Se comprobó el funcionamiento del routing HTTPS mediante:

`curl.exe -k https://universidad.localhost/api/v1/control/health`

Respuesta obtenida:

```json
{
  "orchestrator": "healthy",
  "extractor": "ok",
  "persistence": "ready"
}
```

También se verificó desde el Dashboard de Traefik que los tres middlewares están creados y asociados al router del orquestador.

## 6. Estado actual y tareas pendientes

Se considera completada la integración y configuración de los mecanismos de resiliencia en Traefik para el router del orquestador.

Todavía queda pendiente realizar pruebas controladas para verificar el comportamiento efectivo de:

- InFlightReq al superar las 20 solicitudes simultáneas.
- Circuit Breaker ante una proporción elevada de errores.
- Retry ante fallos de comunicación con el backend.

Los valores configurados son iniciales y podrán ajustarse después de analizar los resultados de las pruebas de carga y estrés.

## 7. Consideración arquitectónica

Los middlewares están asociados al router del orquestador y protegen las solicitudes entrantes a este servicio. No sustituyen los mecanismos de control de concurrencia, manejo de errores y resiliencia que deben implementarse en los microservicios Extractor y Persistence.

---

**Nota:** Esta documentación describe la resiliencia a nivel de **infraestructura** (middlewares de Traefik). La resiliencia a nivel de **aplicación** (reintentos, circuit breaker y bulkhead en el cliente HTTP `app/clients/base.py`) está documentada en `docs/pruebas/resiliencia.md` y `docs/decisiones.md` (ADR D7). Ambas capas son complementarias.
