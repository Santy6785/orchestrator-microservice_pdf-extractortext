"""Configuración de pytest para el paquete de tests.

Se ejecuta al importar este módulo (antes de que se recolecte e importe
cualquier test), por lo que el entorno se ajusta antes de que
``app.core.config`` instancie ``Settings()``.

- Elimina variables de entorno inyectadas por el sistema que
  ``pydantic-settings`` rechaza como campos extra (``extra_forbidden``),
  lo que impediría incluso la importación de los módulos de test.
- Desactiva la lectura de archivos ``.env`` para ``Settings`` durante los
  tests, de modo que ``monkeypatch.delenv`` funcione correctamente en los
  tests que esperan ``ValidationError`` al faltar variables requeridas.
"""

from __future__ import annotations

import os

_ENV_VARS_TO_CLEAR = [
    "consul_http_addr",
    "service_name",
    "service_port",
    "service_health_path",
    "health_interval",
    "health_timeout",
    "deregister_critical_after",
    "traefik_tags_json",
]

for _var in _ENV_VARS_TO_CLEAR:
    os.environ.pop(_var, None)

# Forzar a pydantic-settings a no leer archivos .env durante los tests.
import app.core.config as _cfg_mod  # noqa: E402

_cfg_mod.Settings.model_config = dict(
    _cfg_mod.Settings.model_config, env_file=None
)
_cfg_mod.settings = _cfg_mod.Settings()  # noqa: F841
