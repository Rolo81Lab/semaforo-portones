# Semáforo Portones

App Flutter (Android + iOS) para:

- **Avisar "Persona en Portón Sur / Portón Norte"** con las cámaras TP-Link Tapo C246D.
- **Manejar el semáforo** (Macro LED Smart) con botones **Encender/Apagar**, **Verde** y **Rojo**.

Pensada para quedar fija en la tablet **Lenovo Tab M10 (TB-X306F)**, siempre encendida y en la misma red Wi‑Fi que las cámaras.

## Cómo funciona

```
 Tapo C246D (Portón Sur) ──ONVIF :2020──┐
                                        ├──> Tablet (app) ──> notificación + pantalla roja "PERSONA EN ..."
 Tapo C246D (Portón Norte) ─ONVIF :2020─┘          │
                                                   └──HTTPS──> Tuya Cloud ──> Macro LED Smart (semáforo)
```

- **Cámaras:** la app se suscribe a los eventos ONVIF de cada cámara (PullPoint, puerto 2020) por la red local.
  Si la cámara envía el evento de persona (`PeopleDetector` / `IsPeople`) se avisa como "Persona".
  Si tu firmware sólo envía movimiento, activá **"Avisar también por movimiento"** en Ajustes.
  En el registro de eventos de la pantalla principal se ven los eventos que manda cada cámara.
- **Semáforo:** se maneja por la API Cloud de Tuya (la plataforma que usan Smart Life, Tuya Smart y muchas apps de marca como Macroled).
  Los comandos de cada botón son configurables (`codigo:valor`), con un botón para **ver las funciones** del equipo.
- **En segundo plano (Android):** un servicio en primer plano mantiene la vigilancia aunque la app no esté visible.
- **iOS:** el semáforo funciona igual; la vigilancia de cámaras sólo corre con la app abierta (iOS no permite conexiones continuas en segundo plano).
  Para avisos en el iPhone con la app cerrada, la app Tapo ya envía sus propias notificaciones.

## Configuración

### 1. Cámaras Tapo
1. App Tapo → cámara → ⚙️ → **Configuración avanzada → Cuenta de cámara**: crear usuario y contraseña.
2. App Tapo → **Yo → Servicios de terceros / Compatibilidad con terceros → Activado** (en firmwares recientes).
3. Anotar la **IP** de cada cámara (⚙️ → Información del dispositivo). Conviene reservarla en el router.
4. Activar la **detección de personas** en la app Tapo.
5. En la app: Ajustes → cargar IP, usuario y contraseña de cada cámara → **Guardar**.

### 2. Semáforo (Tuya Cloud)
1. Si el equipo está en la app *Macroled*, y esa app no permite vincularse con Tuya, quitarlo y agregarlo en la app **Smart Life** (misma red Wi‑Fi 2.4 GHz).
2. Crear cuenta en <https://iot.tuya.com> → **Cloud → Development → Create Cloud Project**
   (Data Center: **Western America**). Copiar **Access ID** y **Access Secret**.
3. En el proyecto: **Devices → Link App Account → Add App Account**, escanear el QR con Smart Life (Yo → ícono de escanear).
4. Copiar el **Device ID** del semáforo de la lista de dispositivos.
5. En la app: Ajustes → Semáforo → cargar los datos → **Probar conexión y ver funciones**.
   Ajustar los comandos: por defecto `switch_1` = encendido, `switch_2` = verde, `switch_3` = rojo.

## Compilar

```bash
flutter pub get
flutter test
flutter build apk --release          # Android -> build/app/outputs/flutter-apk/app-release.apk
flutter build ios --release          # iOS (requiere Mac + Xcode + cuenta de Apple)
```

También hay un workflow de GitHub Actions (`.github/workflows/build.yml`) que compila el APK en cada push.
