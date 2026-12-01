"""Estado de coordinación del apagado del Orchestrator.

La gestión de SIGTERM/SIGINT pertenece al servidor ASGI (Uvicorn).
Este módulo únicamente mantiene el estado del shutdown iniciado por la
aplicación, por ejemplo, mediante el endpoint HTTP de control.
"""

_shutdown_started = False


def is_signal_shutdown_started() -> bool:
    """Indica si el shutdown fue iniciado desde la aplicación."""
    return _shutdown_started


def mark_signal_shutdown_started() -> None:
    """Marca el shutdown como iniciado para evitar solicitudes duplicadas."""
    global _shutdown_started
    _shutdown_started = True


def reset_shutdown_state() -> None:
    """Restablece el estado. Útil para pruebas aisladas."""
    global _shutdown_started
    _shutdown_started = False
