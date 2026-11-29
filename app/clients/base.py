import asyncio
import logging
import time
from typing import Any

import httpx

from app.core.middleware import request_id_var

logger = logging.getLogger(__name__)

MAX_ATTEMPTS = 3
BACKOFF = (0.2, 0.5, 1.0)

# Códigos de estado que solo se reintentan en métodos idempotentes (GET/DELETE).
RETRYABLE_STATUS_CODES = (502, 503, 504)

# Errores de transporte previos a enviar el cuerpo: los únicos reintentables
# en métodos no idempotentes (POST, PUT, PATCH, ...).
WRITE_SIDE_TRANSPORT_ERRORS = (
    httpx.ConnectError,
    httpx.ConnectTimeout,
    httpx.PoolTimeout,
)

# Estados del circuit breaker.
CB_CLOSED = "closed"
CB_OPEN = "open"
CB_HALF_OPEN = "half_open"


class CircuitBreaker:
    """Circuit breaker simple con estados CLOSED/OPEN/HALF_OPEN.

    Política:
    * Mientras haya fallos consecutivos >= failure_threshold, se abre.
    * Mientras está OPEN, se rechazan llamadas hasta recovery_timeout.
    * Tras recovery_timeout pasa a HALF_OPEN y permite
      half_open_max_calls llamadas de prueba.
    * Si alguna falla, vuelve a OPEN. Si todas tienen éxito, cierra.
    """

    def __init__(
        self,
        failure_threshold: int = 5,
        recovery_timeout: float = 30.0,
        half_open_max_calls: int = 3,
    ):
        self.failure_threshold = failure_threshold
        self.recovery_timeout = recovery_timeout
        self.half_open_max_calls = half_open_max_calls
        self.state = CB_CLOSED
        self.failure_count = 0
        self.last_failure_time: float | None = None
        self.half_open_calls = 0
        self._lock = asyncio.Lock()

    async def can_execute(self) -> bool:
        """Devuelve True si se permite ejecutar la llamada."""
        async with self._lock:
            if self.state == CB_OPEN:
                if (
                    self.last_failure_time is not None
                    and time.time() - self.last_failure_time
                    >= self.recovery_timeout
                ):
                    self.state = CB_HALF_OPEN
                    self.half_open_calls = 0
                    return True
                return False
            return True

    async def record_success(self) -> None:
        async with self._lock:
            if self.state == CB_HALF_OPEN:
                self.half_open_calls += 1
                if self.half_open_calls >= self.half_open_max_calls:
                    self.state = CB_CLOSED
                    self.failure_count = 0
            elif self.state == CB_CLOSED:
                self.failure_count = 0

    async def record_failure(self) -> None:
        async with self._lock:
            self.failure_count += 1
            self.last_failure_time = time.time()
            if self.state == CB_HALF_OPEN:
                self.state = CB_OPEN
            elif self.failure_count >= self.failure_threshold:
                self.state = CB_OPEN


def _service_name_from_url(service_url: str) -> str:
    """Extrae un nombre corto de servicio desde la URL base.

    Ejemplos:
      http://extractor          -> extractor
      http://persistence:8000   -> persistence
    """
    host = service_url.split("://", 1)[-1]
    host = host.split(":", 1)[0]
    host = host.split("/", 1)[0]
    return host or "unknown"


class BaseClient:
    """Base HTTP client con retry, circuit breaker, bulkhead y request-ID.

    Política de reintentos (``_request``):
    * ``GET`` y ``DELETE``: se reintentan errores de transporte
      (``httpx.TransportError``, incluido ``TimeoutException``) y respuestas
      ``502``/``503``/``504``.
    * ``POST`` y cualquier otro método: solo se reintentan
      ``httpx.ConnectError``, ``httpx.ConnectTimeout`` y
      ``httpx.PoolTimeout`` (fallos antes de enviar el cuerpo). Nunca por
      código de estado, ni ante ``ReadTimeout``, ``WriteError``,
      ``ReadError`` o ``RemoteProtocolError``.
    * Nunca se reintentan ``4xx``.
    * Se intentan como máximo ``MAX_ATTEMPTS`` veces en total (incluido el
      primero), esperando ``BACKOFF[k-1]`` segundos antes del reintento k.
    * ``raise_for_status()`` se ejecuta FUERA del bucle de reintentos y fuera
      de cualquier ``try``. Si se agotan los intentos con una última respuesta
      ``502/503/504`` se lanza ``httpx.HTTPStatusError`` con esa respuesta;
      si se agotan por errores de transporte, se propaga la excepción de
      transporte que ven hoy los llamadores.

    Circuit breaker:
    * Se abre tras ``cb_failure_threshold`` fallos consecutivos.
    * Mientras está abierto, rechaza llamadas hasta ``cb_recovery_timeout``.
    * Luego pasa a HALF_OPEN y permite ``cb_half_open_max_calls`` de prueba.

    Bulkhead:
    * ``max_concurrent`` limita las llamadas concurrentes simultáneas a este
      servicio mediante un ``asyncio.Semaphore``.
    """

    def __init__(
        self,
        service_url: str,
        timeout: float = 5.0,
        max_concurrent: int = 10,
        cb_failure_threshold: int = 5,
        cb_recovery_timeout: float = 30.0,
        cb_half_open_max_calls: int = 3,
    ):
        self.timeout = timeout
        self.service_url = service_url
        self._service_name = _service_name_from_url(service_url)
        self._client = httpx.AsyncClient(timeout=self.timeout)
        # Bulkhead: límite de llamadas concurrentes simultáneas a este servicio.
        self._semaphore = asyncio.Semaphore(max_concurrent)
        # Circuit breaker independiente por cliente/servicio.
        self._circuit_breaker = CircuitBreaker(
            failure_threshold=cb_failure_threshold,
            recovery_timeout=cb_recovery_timeout,
            half_open_max_calls=cb_half_open_max_calls,
        )

    async def _record_retry(
        self, method: str, url: str, attempt: int, exc: Any
    ) -> None:
        """Registra un reintento en métricas y logs estructurados."""
        from app.core.metrics import get_metrics_collector

        collector = get_metrics_collector()
        await collector.record_downstream_retry(self._service_name)
        request_id = request_id_var.get() or ""
        logger.warning(
            "%s request to %s failed on attempt %d/%d: %s (request_id=%s)",
            method,
            url,
            attempt,
            MAX_ATTEMPTS,
            exc,
            request_id,
        )

    async def _record_cb_failure(self) -> None:
        """Registra un fallo en el circuit breaker y métricas."""
        await self._circuit_breaker.record_failure()
        from app.core.metrics import get_metrics_collector

        collector = get_metrics_collector()
        await collector.record_downstream_retry(self._service_name)

    async def _request(self, method: str, path: str, **kwargs) -> Any:
        url = f"{self.service_url}{path}"
        headers = kwargs.pop("headers", {})
        # Propagate request‑ID from contextvar if present
        request_id = request_id_var.get()
        if request_id:
            headers["X-Request-ID"] = request_id

        idempotent = method.upper() in ("GET", "DELETE")

        # Circuit breaker: si está OPEN, rechazar la llamada inmediatamente.
        if not await self._circuit_breaker.can_execute():
            await self._record_cb_failure()
            raise httpx.ConnectError(
                f"Circuit breaker OPEN for {self._service_name}"
            )

        async with self._semaphore:
            for attempt in range(1, MAX_ATTEMPTS + 1):
                try:
                    response = await self._client.request(
                        method, url, headers=headers, **kwargs
                    )
                except httpx.TransportError as exc:
                    # GET/DELETE reintentan cualquier error de transporte;
                    # POST y el resto solo fallos antes de enviar el cuerpo.
                    retryable = idempotent or isinstance(
                        exc, WRITE_SIDE_TRANSPORT_ERRORS
                    )
                    if not retryable or attempt == MAX_ATTEMPTS:
                        await self._circuit_breaker.record_failure()
                        raise
                    await self._record_retry(method, url, attempt, exc)
                    await asyncio.sleep(BACKOFF[attempt - 1])
                    continue

                # Solo GET/DELETE reintentan 502/503/504, y solo mientras
                # queden intentos. En el último intento la respuesta se deja
                # para raise_for_status() abajo.
                if (
                    idempotent
                    and response.status_code in RETRYABLE_STATUS_CODES
                    and attempt < MAX_ATTEMPTS
                ):
                    request_id = request_id_var.get() or ""
                    from app.core.metrics import get_metrics_collector

                    collector = get_metrics_collector()
                    await collector.record_downstream_retry(
                        self._service_name
                    )
                    logger.warning(
                        "%s request to %s failed on attempt %d/%d: HTTP %d (request_id=%s)",
                        method,
                        url,
                        attempt,
                        MAX_ATTEMPTS,
                        response.status_code,
                        request_id,
                    )
                    await asyncio.sleep(BACKOFF[attempt - 1])
                    continue
                break

            # raise_for_status() va FUERA del bucle y fuera de cualquier try
            # de reintento. HTTPStatusError (incluido 4xx) se propaga aquí.
            try:
                response.raise_for_status()
            except httpx.HTTPStatusError as exc:
                await self._circuit_breaker.record_failure()
                raise

            # Éxito: registrar en circuit breaker y devolver respuesta.
            await self._circuit_breaker.record_success()
            if "application/json" in response.headers.get("content-type", ""):
                if not response.content:
                    # Cuerpo vacío (p. ej. 200/204 con Content-Type JSON):
                    # no hay nada que decodificar; se devuelve el texto
                    # vacío en lugar de llamar response.json() y provocar
                    # JSONDecodeError.
                    return response.text
                return response.json()
            return response.text

    async def get(self, path: str, **kwargs) -> Any:
        return await self._request("GET", path, **kwargs)

    async def post(
        self, path: str, json: dict[str, Any] | None = None, **kwargs
    ) -> Any:
        return await self._request("POST", path, json=json, **kwargs)

    async def delete(self, path: str, **kwargs) -> Any:
        return await self._request("DELETE", path, **kwargs)

    async def close(self):
        await self._client.aclose()
