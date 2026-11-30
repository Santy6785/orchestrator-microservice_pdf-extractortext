# Seguridad del Orchestrator

Esta guía describe los escaneos locales y la política de vulnerabilidades del Orchestrator. El workflow `.github/workflows/security.yml` ejecuta los mismos controles en CI.

## Herramientas

- [Grype](https://github.com/anchore/grype): vulnerabilidades en la imagen y dependencias.
- [Syft](https://github.com/anchore/syft): SBOM en CycloneDX y SPDX JSON.
- [Gitleaks](https://github.com/gitleaks/gitleaks): secretos en el historial Git y en el filesystem de la imagen.

Se usan las imágenes Docker `anchore/grype`, `anchore/syft` y `zricethezav/gitleaks`; para entornos regulados, fijá sus tags a versiones aprobadas en el workflow.

## Escaneo local

Desde la raíz del repositorio, con Docker disponible:

```bash
# Construir la misma imagen que se inspecciona en CI
docker build --pull -t orchestrator:security .

# Validar la política y regenerar .grype.yaml cuando cambien las excepciones
python scripts/security_exceptions.py --check

# SBOM de la imagen y del árbol fuente/dependencias
mkdir -p security-reports
docker run --rm -v /var/run/docker.sock:/var/run/docker.sock -v "$PWD:/work" -w /work anchore/syft:latest orchestrator:security -o cyclonedx-json=security-reports/image.cdx.json -o spdx-json=security-reports/image.spdx.json
docker run --rm -v "$PWD:/work" -w /work anchore/syft:latest dir:. -o cyclonedx-json=security-reports/source.cdx.json -o spdx-json=security-reports/source.spdx.json

# Reportes completos (no bloqueantes) de imagen y dependencias Python
docker run --rm -v /var/run/docker.sock:/var/run/docker.sock -v "$PWD:/work" -w /work anchore/grype:latest orchestrator:security --config .grype.yaml -o json --file security-reports/image.grype.json
docker run --rm -v /var/run/docker.sock:/var/run/docker.sock -v "$PWD:/work" -w /work anchore/grype:latest orchestrator:security --config .grype.yaml -o sarif --file security-reports/image.grype.sarif
docker run --rm -v "$PWD:/work" -w /work anchore/grype:latest dir:. --config .grype.yaml -o json --file security-reports/dependencies.grype.json
docker run --rm -v "$PWD:/work" -w /work anchore/grype:latest dir:. --config .grype.yaml -o sarif --file security-reports/dependencies.grype.sarif

# Gates: Critical con o sin fix; High solamente cuando hay fix
docker run --rm -v /var/run/docker.sock:/var/run/docker.sock -v "$PWD:/work" -w /work anchore/grype:latest orchestrator:security --config .grype.yaml --fail-on critical
docker run --rm -v /var/run/docker.sock:/var/run/docker.sock -v "$PWD:/work" -w /work anchore/grype:latest orchestrator:security --config .grype.yaml --only-fixed --fail-on high
docker run --rm -v "$PWD:/work" -w /work anchore/grype:latest dir:. --config .grype.yaml --fail-on critical
docker run --rm -v "$PWD:/work" -w /work anchore/grype:latest dir:. --config .grype.yaml --only-fixed --fail-on high

# Gitleaks sobre historial completo
docker run --rm -v "$PWD:/repo" -w /repo zricethezav/gitleaks:latest git . --redact --report-format json --report-path security-reports/gitleaks-history.json

# Gitleaks sobre filesystem exportado de la imagen
container_id="$(docker create orchestrator:security)"
mkdir -p security-reports/image-rootfs
docker export "$container_id" | tar -xf - -C security-reports/image-rootfs
docker rm "$container_id"
docker run --rm -v "$PWD:/repo" -w /repo zricethezav/gitleaks:latest dir security-reports/image-rootfs --redact --report-format json --report-path security-reports/gitleaks-image.json
```

Los comandos de Grype que generan reportes no aplican umbral de salida; los cuatro comandos de gates posteriores son los que determinan el resultado bloqueante. El comando de dependencias analiza el árbol fuente y los manifests/lockfiles reconocidos por Syft/Grype, incluido `uv.lock`.

## Interpretación de resultados

- **Grype JSON**: reporte completo, útil para automatización, filtros y seguimiento.
- **Grype SARIF**: formato interoperable que CI intenta publicar en GitHub Code Scanning. La carga SARIF es informativa y no reemplaza los gates.
- **CycloneDX JSON / SPDX JSON**: inventario reproducible de componentes (SBOM) para auditoría y análisis posterior.
- **Gitleaks JSON**: hallazgos de secretos; los reportes se generan con `--redact` para no incluir el valor detectado.

Prioridad de remediación: Critical, luego High con versión corregida disponible. Revisá paquete, versión instalada, identificadores CVE/GHSA, versiones corregidas y ruta de dependencia antes de actualizar. Repetí los escaneos después de modificar `pyproject.toml`, `uv.lock` o la imagen base. No publiques reportes sin revisar que no contengan información sensible.

## Excepciones temporales

Las excepciones se mantienen únicamente en `security/exceptions.json`. Cada entrada debe contener exactamente:

- `vulnerability`: identificador CVE/GHSA.
- `package`: nombre del paquete afectado.
- `reason`: justificación concreta y mitigación/plan de remediación.
- `owner`: usuario GitHub responsable de revisar y renovar o retirar la excepción.
- `expires_on`: fecha ISO `YYYY-MM-DD`.

Ejemplo de estructura (no es una excepción activa):

```json
{
  "exceptions": [
    {
      "vulnerability": "CVE-YYYY-NNNN",
      "package": "nombre-paquete",
      "reason": "Motivo, alcance y ticket de remediación",
      "owner": "usuario-github-responsable",
      "expires_on": "YYYY-MM-DD"
    }
  ]
}
```

El vencimiento debe ser una fecha futura y estar como máximo a 90 días del día de validación. No se aceptan entradas vencidas, duplicadas, sin owner asignado ni plazos superiores a 90 días. No agregues excepciones para evitar investigar un hallazgo.

Después de editar el JSON:

```bash
python scripts/security_exceptions.py --write
python scripts/security_exceptions.py --check
```

El script genera `.grype.yaml`; no lo edites manualmente. CI ejecuta `--check` y falla si el archivo falta, está desincronizado o alguna excepción incumple la política. Al renovar, documentá el motivo actualizado y establecé una nueva fecha de vencimiento de hasta 90 días.

## Línea base verificada localmente

Validación Docker local reportada para esta rama (30/11/2026):

- **0 hallazgos bloqueantes** en la imagen y en `uv.lock`, según los gates configurados (Critical sin fix y High con fix).
- La única dependencia Python con corrección disponible fue `opentelemetry-api`; se actualizó de `1.45.1` a `1.45.2` para cerrar `GHSA-mf5v-w3w3-f6cg` (Medium).
- **0 secretos detectados** por Gitleaks en los **71 commits** revisados.
- SBOM CycloneDX de la imagen generado: **1,35 MB**.
- Las excepciones activas corresponden a hallazgos Critical marcados como `won't fix` en Debian 12; tienen owner y vencimiento explícitos y no eliminan otros hallazgos del gate.

Estos resultados son la línea base de la ejecución local comunicada para esta rama; CI volverá a ejecutar los escaneos y los resultados pueden variar con la actualización de feeds.

## Flujo de remediación

1. Identificar el artefacto afectado (imagen base, paquete del sistema o dependencia Python).
2. Confirmar severidad, exploitability, versión corregida y dependencia que introduce el paquete.
3. Actualizar la imagen base o las restricciones/lockfile con `uv lock` y validar con tests.
4. Reconstruir la imagen y repetir Grype, SBOM y Gitleaks.
5. Si no existe una corrección inmediata, evaluar una excepción temporal con responsable, justificación, mitigación y vencimiento; nunca superar 90 días.
6. Adjuntar el análisis y la evidencia de remediación al issue/PR. Eliminar la excepción tan pronto como deje de ser necesaria.
