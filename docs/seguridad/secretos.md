# Gestión de Secretos - Microservicio Orquestador

## Reglas generales

1. **No commitear archivos `.env`** con valores reales de credenciales.
2. Usar `.env.example` como plantilla con valores vacíos o placeholders.
3. Los valores reales se inyectan mediante variables de entorno del host o archivos `.env` locales.
4. Nunca incluir tokens, contraseñas o claves en el código fuente.

## Variables sensibles

| Variable | Descripción | Secreto? |
|----------|-------------|----------|
| `INTERNAL_CONTROL_TOKEN` | Token para proteger endpoints de control internos (`/pause`, `/resume`, `/shutdown`, `/metrics`, `/trace`) | Sí |

## Cómo configurar los secretos

1. Copiar `.env.example` a `.env` en el directorio del microservicio:
   ```bash
   cp .env.example .env
   ```

2. Editar `.env` con los valores reales (nunca commitear este archivo):
   ```env
   INTERNAL_CONTROL_TOKEN=mi-token-secreto
   ```

3. Verificar que `.env` esté en `.gitignore` o no esté versionado.

## Recomendaciones de producción

1. Usar Docker Secrets o HashiCorp Vault para gestión de secretos
2. Rotar tokens periódicamente
3. No usar el usuario root para operaciones de aplicación
