# Instant

Capturas de pantalla para macOS: hazlas, edítalas y encuéntralas después por el texto que contienen. Hecha en Swift, sin dependencias y sin red.

![Ventana de inicio de Instant](capturas-demo/20-inicio.png)

## Qué hace

- **Captura** un área, una ventana, la pantalla o una página larga que se une al desplazarte. El área se captura al soltar el ratón.
- **Lee** texto y códigos QR, copia el color de un punto y mide distancias.
- **Graba** vídeo con sonido, micrófono, cámara, clics y atajos, y lo recorta. Exporta MP4 y GIF.
- **Edita** en una ventana grande, con zoom del 10 al 800 %, flechas, texto, pasos, resaltador y fondos. Encuentra y tapa correos, teléfonos y tarjetas.
- **Programa** la captura en 3, 5, 8 o 10 segundos, o de 1 a 3600.
- **No guarda** la siguiente captura si se lo pides: solo queda lo que copies o guardes tú.
- **Guarda un historial** en el que puedes buscar por el texto de cada captura.

| Programar una captura | Editor |
| --- | --- |
| ![Barra de captura con los tiempos](capturas-demo/25-programar-en-la-barra.png) | ![Editor con flechas y datos tapados](capturas-demo/6-editor.png) |

![Historial de capturas](capturas-demo/10-historial.png)

Todo lo que se ve en las imágenes es inventado.

## Atajos

| Teclas | Qué hace |
| --- | --- |
| Control + Comando + X (⌃⌘X) | Capturar con el último tipo elegido |
| Control + Mayúsculas + Comando + S (⌃⇧⌘S) | Lo mismo |
| Opción (⌥) al soltar | Dejar la zona para ajustarla en vez de capturar |
| Intro | Confirmar la zona marcada |
| Esc | Cancelar la selección o la cuenta atrás |

En el editor:

| Teclas o gesto | Qué hace |
| --- | --- |
| Pellizco, o ⌘ y la rueda | Acercar y alejar hacia el puntero |
| ⌘+ y ⌘− | Acercar y alejar |
| ⌘0 | Ajustar a la ventana |
| ⌘1 | Tamaño real (100 %) |
| Doble toque con dos dedos | Acercar ahí, y volver a ajustar |
| Dos dedos, o Espacio y arrastrar | Moverse por la imagen |

Los dos primeros funcionan en cualquier app y se cambian o quitan en Ajustes.

## Compilar e instalar

Hace falta macOS 26 y las Command Line Tools de Xcode con Swift 6.

```bash
./build.sh
```

Deja la app en `.build/Instant.app`, con firma ad hoc. Se puede abrir desde ahí. Como esa firma cambia en cada compilación, macOS puede volver a pedir los permisos.

`./instalar.sh` la firma con un certificado propio llamado «Mi certificado», que no está en este repositorio, y la copia a Aplicaciones. Para usar el tuyo, cambia `FIRMA` en el script.

La primera vez, macOS pide permiso para grabar la pantalla. Micrófono, cámara y «Monitorización de entrada» solo se piden si enciendes esas opciones al grabar.

## Privacidad

- Todo se queda en el Mac: no hay cuenta, ni servidor, ni estadísticas. El texto se lee con las herramientas de macOS.
- El historial está en `~/Library/Application Support/Instant.noindex`. Solo lo puede abrir tu usuario y Spotlight no lo mira. Se puede apagar, o borrar lo antiguo a 1, 7, 30 o 90 días.
- Las capturas no van cifradas una a una: en reposo las protege FileVault, si lo tienes activado. Una app con acceso a tus archivos podría leerlas. Time Machine las incluye en sus copias.
- Con «No guardar esta captura», Instant no escribe la imagen, el texto ni la miniatura. Si la arrastras o la compartes, hace un archivo de paso que se quita a los dos minutos. Al copiarla la marca como oculta para los gestores de portapapeles que respetan esa marca, y no pasa a tus otros aparatos.
- Lo borrado va a la Papelera, y se puede deshacer durante unos segundos.
- Otra app o una web pueden abrir Instant con `instant://`, pero solo enseñan la selección: capturar o grabar lo decides tú.
- Tapar no transforma el contenido, lo sustituye: no se puede recuperar desde la imagen exportada. El original sigue en el historial hasta que lo borres.

## Límites

- «No guardar esta captura» no vale para los vídeos: se escriben en el disco mientras se graban.
- La captura larga funciona en vertical y necesita que te desplaces despacio.
- Los datos que se tapan solos dependen de la lectura del texto: revísalos antes de compartir.
- El vídeo H.264 llega a 4096 píxeles por lado, y el HEVC, a 8192.
- La interfaz solo está en español.

## Desarrollo

- `./build.sh` compila y deja la app en `.build/Instant.app` (firma ad hoc, sin instalar).
- `./instalar.sh` firma esa app con «Mi certificado», la comprueba, la copia a `/Applications` y la abre. macOS pide la contraseña al firmar. Si ya había un Instant, le pide que se cierre como con ⌘Q (nunca lo fuerza), lo aparta en `anteriores/` y abre el nuevo. Historial, ajustes y permisos se conservan.
- `./probar.sh` pasa las pruebas del núcleo. `Instant --demo CARPETA --autoprueba` prueba la interfaz, y `--autoprueba-video`, las grabaciones. `--clics` hace clic en todos los botones de todas las ventanas, sin enseñarlas. `--editor PARTE` prueba los botones de la ventana, el zoom, el dibujo y la fluidez del editor (`ventana`, `zoom-portatil`, `zoom-externa`, `herramientas`, `fluidez`). `--medir-video normal` mide el consumo.
- `./capturar.sh` rehace las imágenes de `capturas-demo/`.

Con `--demo` todo es inventado: la pantalla sale de `Nucleo/Demo.swift`, y el portapapeles, la Papelera, las preferencias y el historial son aparte. No pide permisos.

## Partes

- `Nucleo`: unión de capturas largas, selección, documento del editor, pintado, exportación, texto, historial y direcciones. Sin ventanas.
- `Instant`: la interfaz. `Coordinador` lleva cada captura desde que se pide hasta la miniatura.
- `FuenteCaptura` es de donde salen las imágenes: `FuenteReal` (ScreenCaptureKit) o `FuenteDemo`. Las grabaciones usan `FuenteVideo`: `FuenteVideoReal` o `FuenteVideoDemo`.

## Inicio

Al abrir la app sale `VistaInicio`, con todos los tipos, Programar, el atajo, las recientes y el historial como sección. Las mismas opciones están en el menú Capturar, en el icono de la barra de menús y en el Dock. Se esconde antes de capturar y, por si acaso, también queda fuera de la imagen. Si se cancela, vuelve.

- **Programar.** 3, 5, 8, 10 o de 1 a 3600 segundos. Primero se elige qué capturar y después corre la cuenta, para poder abrir menús. Color y Medir miran una imagen congelada, así que en ellos va antes la cuenta. Esc cancela desde cualquier app, con una tecla global que solo existe mientras corre la cuenta.
- **Atajos.** ⌃⌘X y ⌃⇧⌘S, por tecla física. Se registran en exclusiva, porque macOS solo avisa de un choque de esa forma. `--demo X --probar-atajo 0` prueba el registro de verdad con una combinación que nadie usa.
- **Cabeceras.** `Cabecera` y `Desplazable`: el contenido se difumina antes de llegar a los botones de la ventana.

## Grabar

`Grabador` recibe fotogramas y sonido, descuenta las pausas y escribe un `.mov` por fragmentos de un segundo. `SesionVideo` lleva la grabación en pantalla y `Escena` dibuja la cámara, los clics y los atajos.

- **Recuperación.** El `.mov` vive en `Instant.noindex/Grabando/`, bloqueado mientras se usa. Al abrir la app, los que nadie usa se terminan y pasan al historial. Un cierre brusco pierde como mucho el último par de segundos.
- **Recortar** vuelve a codificar: lo recortado no queda dentro del archivo nuevo. Sin recorte, el MP4 sale sin perder calidad.
- **Atajos.** Solo se enseñan combinaciones con ⌘ o ⌃ y teclas especiales, nunca texto corriente. Con un campo seguro activo no se enseña nada.
- **Permisos.** Micrófono, cámara y «Monitorización de entrada» se piden al encender su opción, después de explicarlos. Si se retiran, la opción se apaga.
- Las ventanas de Instant no salen en las grabaciones.

## Archivos

`Privado` crea carpetas 0700 y archivos 0600, y al abrir corrige los de versiones anteriores sin leerlos. La carpeta acaba en `.noindex` porque es lo que Spotlight respeta en macOS 27. En `Instant` queda un enlace, para que una versión antigua siga encontrando el historial. La caducidad se mira al abrir y al guardar; lo fijado o abierto espera.

## Tapar

Desenfocar y pixelar no transforman lo que hay debajo: pintan un mosaico inventado con el color de alrededor. Las pruebas comprueban que dos secretos distintos dan el mismo archivo, byte a byte.

## Leer texto

macOS prepara el modelo de lectura precisa la primera vez que cada app lo usa en cada versión del sistema, y tarda cerca de un minuto. `Lector.preparar` lo hace una vez en segundo plano, a los 5 segundos de abrir. Si aun así alguien se adelanta, se enseña una lectura rápida y se cambia por la precisa cuando llega, sin pisar lo que haya editado.

## Direcciones

`instant://inicio`, `area`, `ventana`, `pantalla`, `larga`, `texto`, `color`, `medir`, `grabar` (con `?espera=5`, hasta 3600), `repetir`, `historial?buscar=…`, `ajustes`. Solo abren la interfaz: ninguna captura ni borra por sí sola.

## Licencia

[PolyForm Noncommercial 1.0.0](LICENSE.md): puedes usarlo, modificarlo y compartirlo, pero no con fines comerciales.

Required Notice: Copyright t0ji00
