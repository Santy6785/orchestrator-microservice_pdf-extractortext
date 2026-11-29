# Pruebas de Resiliencia - Microservicio Orquestador

## Estado: No ejecutadas (requieren contenedores en ejecución)

Las pruebas de resiliencia NO se ejecutaron para evitar causar indisponibilidad de servicios utilizados por otros desarrolladores.

## Retry

**Estado:** Implementado en `app/clients/base.py`, no probado.

- `MAX_ATTEMPTS = 3`
- `BACKOFF = (0.2, 0.5, 1.0)` segundos
- Solo métodos idempotentes (GET/DELETE) reintentan 502/503/504
- POST solo reintenta errores de transporte antes de enviar el cuerpo
- Nunca reintenta 4xx
- **No se reintentan operaciones POST indiscriminadamente** para evitar efectos secundarios duplicados

## Circuit Breaker

**Estado:** Implementado en `app/clients/base.py`, no probado.

- Clase `CircuitBreaker` con estados CLOSED/OPEN/HALF_OPEN
- Umbral: 5 fallos consecutivos → se abre
- Recuperación: 30s, luego HALF_OPEN con 3 llamadas de prueba
- Por instancia de cliente (independiente para Extractor y Persistence)

## Bulkhead

**Estado:** Implementado en `app/clients/base.py`, no probado.

- `asyncio.Semaphore(max_concurrent)` por instancia de cliente
- Orquestador → Extractor: `max_concurrent=10`
- Orquestador → Persistence: `max_concurrent=8`

## Pruebas no ejecutadas

| Prueba | Estado | Motivo |
|--------|--------|--------|
| Retry con fallos transitorios | ❌ No ejecutado | Requiere simular fallos de red |
| Circuit breaker con errores controlados | ❌ No ejecutado | Requiere forzar errores 5xx |
| Bulkhead con solicitudes concurrentes | ❌ No ejecutado | Requiere saturación intencional |
| Retiro de instancias unhealthy | ❌ No ejecutado | Requiere detener instancia |
| Recuperación de instancias | ❌ No ejecutado | Requiere reiniciar instancia |
