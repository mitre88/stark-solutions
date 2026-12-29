# Stark Solutions

[![macOS](https://github.com/mitre88/stark-solutions/actions/workflows/macos.yml/badge.svg)](https://github.com/mitre88/stark-solutions/actions/workflows/macos.yml) · [English guide](docs/README.en.md) · [Contribuir](CONTRIBUTING.md) · [Licencia MIT](LICENSE)

Controla la Mac con gestos frente a la cámara integrada de tu MacBook. Apunta para mover el cursor, haz una pinza para arrastrar o separa los dedos para ampliar una página. Puedes practicar todos los gestos en la vista previa antes de dar permiso para controlar otras apps.

![Ventana de Stark Solutions con la guía de zoom y la cámara apagada](docs/studio.png)

**Versión experimental 0.3.0.** La app usa Swift y el modelo de detección de manos de Apple Vision en el dispositivo. Funciona sin cuenta, claves de API ni conexión a internet. La ventana está en español.

## Instalar desde el código

Necesitas una MacBook con macOS 14 o posterior, cámara integrada y Xcode 15 o posterior con las herramientas de línea de comandos. Abre Terminal y ejecuta lo siguiente.

```sh
git clone https://github.com/mitre88/stark-solutions.git
cd stark-solutions
./scripts/build-app.sh
open 'dist/Stark Solutions.app'
```

La compilación crea una app para la arquitectura de tu Mac, con firma local. Puedes moverla a Aplicaciones antes de otorgar permisos. Abre el paquete `.app` para que macOS lea la descripción del uso de la cámara. Si recompilas con firma local, macOS podría solicitar permisos de nuevo.

Si guardas el repositorio en iCloud, elige una carpeta local para la app. Ejecuta `./scripts/build-app.sh ~/Applications` y después `open "$HOME/Applications/Stark Solutions.app"`. El script detecta destinos de iCloud antes de reemplazar una copia anterior porque la sincronización puede invalidar la firma.

## Tu primera sesión

1. Elige un gesto en la barra izquierda. Pulsa cada uno de los tres pasos para ver cómo colocar y mover la mano antes de iniciar la cámara.
2. Pulsa **Iniciar cámara** y acepta el permiso de Cámara. Ilumina la mano de frente y deja la muñeca dentro del encuadre. La vista actúa como un espejo. Si hay retraso, cierra las tareas pesadas que ya no necesites.
3. Con **Solo vista previa**, confirma que los puntos siguen tus dedos y que la etiqueta del gesto cambia. El puntero debe permanecer quieto. Usa una sola mano.
4. Pulsa **Activar control**. En Ajustes del Sistema → Privacidad y seguridad → Accesibilidad, autoriza Stark Solutions. Regresa y vuelve a pulsar **Activar control**. Prueba primero en un documento vacío.
5. **Pausar control** conserva la vista previa. **Apagar cámara** termina la sesión. Con el control activo, **Control + Opción + Esc** apaga ambos aunque estés en otra app. El menú de Stark Solutions en la barra de macOS también permite detener la sesión.

## Gestos

| Acción | Cómo hacerla |
| --- | --- |
| Mover el puntero | Extiende solo el índice, separa el pulgar y mueve la mano. El área central de la cámara corresponde a la pantalla de destino. Puedes ajustar ese alcance en el laboratorio. |
| Clic | Primero apunta. Junta el pulgar y el índice por un instante y suelta antes de 0,36 s. Mantén la palma quieta. |
| Doble clic | Haz dos pinzas breves en el mismo punto, dentro del intervalo de doble clic de tu Mac. También puedes asignar Doble clic a un solo gesto. |
| Clic secundario | Asigna Clic secundario a un gesto en **Ajustes → Acciones** o a una postura en **Mis señales**. |
| Arrastrar | Apunta y mantén la misma pinza medio segundo. Mueve la palma y abre la pinza para soltar. |
| Desplazar | Forma una V con índice y medio. Mueve la mano vertical u horizontalmente. |
| Zoom | Forma una O con índice y pulgar, con los otros tres dedos extendidos. Espera un instante. Abre la pinza para ampliar y ciérrala para reducir. |
| Volver o avanzar | Extiende índice, medio y anular. Tras una pausa breve, desliza a la derecha para volver o a la izquierda para avanzar. Cambia de postura antes de repetir. |

El zoom funciona por pasos con los atajos de la aplicación activa (⌘+ o ⌘= y ⌘−). La frecuencia del zoom responde al recorrido de los dedos. Algunas apps solo admiten la ampliación continua del trackpad y pueden ignorar estos atajos.

La navegación usa ⌘[ y ⌘]. Si los corchetes requieren Mayúsculas u Opción, Stark usa ⌘← y ⌘→ en navegadores compatibles como Safari y Chrome. Si se necesitan esos modificadores y Stark no reconoce el navegador, pausa el control sin enviar el atajo. Prueba fuera de un campo de texto.

## Laboratorio

Abre **Laboratorio → Práctica**. Intenta tocar el círculo, hacer clic, llevar la ficha a la meta, desplazar la escala, ampliar y cambiar de página. Los gestos actúan dentro del ejercicio. No hace falta dar permiso de Accesibilidad. También puedes recorrerlo con el trackpad y la cámara apagada.

![Primer ejercicio del laboratorio con la cámara apagada](docs/practice.png)

- **Calibrar la mano** ajusta el alcance y la pinza en tres pasos. Puedes guardar un ajuste para cada mano, seleccionarlo manualmente y restablecerlo.
- **Mis señales** aprende hasta tres posturas estáticas. Prueba cada una antes de elegir este modo en la guía. Alterna cada señal con una postura de descanso.
- **Zoom a dos manos** es opcional. Actívalo en **Ajustes → Movimiento**. Haz una pinza estable con cada mano durante un instante. Sepáralas para ampliar y acércalas para reducir. Al salir del gesto se pausa el control.

[Guía de calibración, señales y ejercicios](docs/laboratory.md)

## Personalizar la Mac

| Panel de Ajustes | Opciones |
| --- | --- |
| General | Apariencia clara, oscura o translúcida. Pantalla de destino, indicador flotante e inicio de sesión opcional. |
| Movimiento | Mano, suavizado, predicción, velocidad, inercia al mantener la V, recorrido del zoom y uso de dos manos. |
| Acciones | Asigna la pinza breve, los dos deslizamientos y las dos direcciones del zoom de una mano. Incluye navegación, diapositivas, escritorios, Mission Control, cambio de app, reproducción, volumen y brillo. |
| Por aplicación | Selecciona una app abierta y guarda uno de los cuatro perfiles. Cuando otra app está activa, se aplica su perfil o se vuelve a las acciones generales. |

Las teclas de brillo, reproducción y volumen dependen del equipo y del reproductor. Los escritorios y Mission Control requieren los atajos correspondientes de macOS. Las diapositivas usan flechas de dirección. Abre la presentación antes de activar el control. Al cambiar de app, Stark Solutions intenta soltar cualquier arrastre y descarta la pinza pendiente. Al cambiar la disposición de pantallas, pausa el control.

## Rendimiento y segundo plano

Abre **Rendimiento** en la barra izquierda o pulsa **⌘,**. El panel muestra fotogramas analizados por segundo, latencia mediana, uso de CPU, potencia media del proceso cuando macOS ofrece el contador y pico de memoria. Elige un perfil según la tarea.

| Perfil | Con la mano a la vista | Control con ventana oculta | Cuándo usarlo |
| --- | ---: | ---: | --- |
| Ahorro | 15 fps | 15 fps | Para reducir trabajo mientras lees o presentas. |
| Equilibrado | 24 fps | 20 fps | Para el uso diario. Es el perfil inicial. |
| Fluido | 30 fps | 24 fps | Para seguir movimientos más rápidos. |

Son límites de análisis. El rendimiento real depende de la Mac y de su carga. La app los reduce cuando macOS ahorra batería o la temperatura sube.

- **Solo vista previa.** Al ocultar, minimizar o cubrir por completo la ventana, se apaga la cámara. Si la ventana sigue visible, el análisis baja tras 1,5 segundos sin una mano completa y se detiene al minuto.
- **Control activo.** Puedes usar otras apps con la ventana oculta. La cámara sigue encendida y el reconocimiento continúa sin generar video para la interfaz. Si prefieres detener todo, desmarca **Mantener el control al ocultar la ventana**. La app nunca reactiva la cámara por sí sola al volver.
- **Sesión terminada.** Al cerrar la ventana se detienen la cámara, el reconocimiento y el temporizador de vigilancia. El menú queda disponible para reabrir la app. Con **⌘Q** se sale del proceso.

[Mediciones y método de prueba](docs/performance.md) · [Estilo y accesibilidad](docs/design.md)

## Cámara y privacidad

- La captura utiliza la cámara integrada. No cambia automáticamente a un iPhone, cámara virtual o dispositivo externo. No solicita micrófono.
- El video y los puntos se procesan en memoria. La app no graba, transmite ni guarda imágenes, y no incluye telemetría.
- Si desaparece la mano, se cancela el gesto y se intenta soltar cualquier arrastre. El control se pausa ante dos manos fuera del modo de zoom permitido, pérdida de permisos, retraso de video, cinco segundos sin mano o un minuto sin acciones. El inicio y la reactivación requieren intervención explícita.
- Solo se guardan las preferencias, los perfiles elegidos y, si pulsas Guardar, el alcance calibrado y los descriptores numéricos de tus señales. Cada señal incluye un nombre y una acción. La app no conserva fotogramas, el esqueleto de la mano ni un historial de tus aplicaciones. Puedes borrar las señales y restablecer cada calibración en el laboratorio.
- Para probar el hardware sin enviar eventos, pulsa **Probar 10 s**. Muestra una mano y apunta. La cámara se apaga al terminar y **Rendimiento** conserva el resumen en memoria hasta la próxima sesión. [Diagnóstico y pruebas](docs/verification.md).

## Participar

Recibimos [reportes y propuestas](https://github.com/mitre88/stark-solutions/issues/new/choose) en español e inglés. También puedes hacer un fork, crear una rama y enviar un pull request a `main`. Para validar cambios usa `swift test` y `./scripts/build-app.sh`. Las pruebas automáticas no necesitan permisos de cámara ni Accesibilidad.

Son especialmente útiles las pruebas con distintas condiciones de iluminación, las mejoras de accesibilidad y los gestos con menos fatiga. Describe el resultado sin adjuntar grabaciones de personas.

[Guía para contribuir](CONTRIBUTING.md) · [Arquitectura](docs/architecture.md) · [Código de conducta](CODE_OF_CONDUCT.md) · [Reportar un problema de seguridad](SECURITY.md)
