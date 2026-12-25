# Matrix Lock Security

Aplicación Android optimizada para OLED con **dos accesos directos**, **modos de ahorro extremo de batería**, **métodos de desbloqueo personalizables** y **notificaciones automáticas de actualización vía GitHub Releases**.

## Características principales

- **2 íconos en el teléfono:**
  - **Matrix Config:** Panel para elegir fondo, brillo, método de desbloqueo, permisos y actualizaciones.
  - **Matrix Lock:** Acceso directo que bloquea la pantalla inmediatamente.
- **Modos de fondo y ahorro de batería:**
  - **Negro OLED puro:** `0%` animaciones GPU/CPU y píxeles apagados.
  - **Efecto Matrix (`drawRawAtlas`):** Atlas de glifos pre-renderizado en GPU con límite configurable de FPS (`15 / 24 / 30 / 60 FPS`) y paleta de colores.
  - **Imagen personalizada:** Selección de foto desde galería con oscurecimiento OLED configurable.
  - **Brillo reducido automático** durante el bloqueo y restauración al desbloquear.
- **Métodos de desbloqueo configurables:**
  - Secuencia personalizada de botones de volumen (+ esquina de emergencia opcional).
  - Patrón táctil 3x3 (visible u oculto/invisible sobre el fondo).
  - Mantener presionado un sector configurable (esquinas o centro, duración ajustable).
  - PIN numérico OLED (4–8 dígitos).
  - Protección opcional con PIN o Patrón para abrir **Matrix Config**.
- **Actualizaciones automáticas para clientes:**
  - `WorkManager` consulta GitHub Releases cada 12 horas sin drenar batería y muestra una notificación local cuando hay nueva versión, permitiendo descargar e instalar el APK desde la app.

## Cómo publicar actualizaciones para tus clientes

1. Configura una sola vez tu firma de release (para que Android permita actualizar sin desinstalar):
   ```bash
   keytool -genkey -v -keystore release-keystore.jks -keyalg RSA -keysize 2048 -validity 10000 -alias matrixlock
   base64 -w0 release-keystore.jks
   ```
   Guarda en **GitHub -> Settings -> Secrets and variables -> Actions**:
   - `ANDROID_KEYSTORE_BASE64`
   - `ANDROID_KEYSTORE_PASSWORD`
   - `ANDROID_KEY_ALIAS`
   - `ANDROID_KEY_PASSWORD`
2. Cuando hagas cambios, publica un tag semántico:
   ```bash
   git tag v1.1.0+2
   git push origin v1.1.0+2
   ```
3. GitHub Actions (`.github/workflows/release.yml`) compilará los APKs optimizados (`--split-per-abi` y `universal`) y creará el Release automáticamente. Los teléfonos con la app instalada recibirán la notificación de actualización.
