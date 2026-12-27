# Interfaz y accesibilidad

La versión 0.2 utiliza una superficie blanca, una barra lateral gris y un acento azul. El objetivo es que puedas aprender un gesto sin activar la cámara y distinguir inmediatamente un ensayo del control de otras aplicaciones.

## Qué mirar

- **Barra superior.** El icono y el texto indican cámara apagada, inicio, prueba, vista previa o control activo. Durante el control se mantiene visible el atajo de parada.
- **Barra izquierda.** Hay seis gestos y un acceso a Rendimiento. El elemento seleccionado combina fondo azul, texto blanco e indicador de dirección. Cuando Vision reconoce un gesto, el panel señala la acción correspondiente.
- **Área central.** Con la cámara apagada puedes elegir cada uno de los tres pasos. Las flechas indican la dirección y los círculos marcan los dedos que intervienen. Los pasos se dibujan cuando cambias la selección. La guía no usa reproducción en bucle.
- **Vista previa.** Al iniciar la cámara, las líneas y los puntos se superponen al video en espejo. La banda inferior muestra el gesto, la tasa de análisis y la latencia. Si faltan puntos se pide mostrar la muñeca y los dedos.
- **Barra inferior.** La acción principal cambia según el estado de la sesión. Probar 10 s mantiene bloqueado el envío de eventos. Apagar cámara y el atajo de parada están disponibles durante el control.

## Paleta

| Función | sRGB |
| --- | --- |
| Fondo | `#FFFFFF` |
| Barra lateral y lecturas | `#F5F7FA` |
| Separadores | `#DCE2EB` |
| Texto principal | `#182335` |
| Texto secundario | `#526079` |
| Acción y selección | `#125CDA` |
| Texto azul sobre fondo claro | `#0B4AB9` |
| Superficie azul clara | `#EAF2FF` |
| Avisos que requieren intervención | `#94330E` |

La ventana conserva el estilo claro aunque el escritorio use modo oscuro. El texto utiliza la fuente del sistema y las cifras del panel usan dígitos monoespaciados. El panel comparte las [definiciones de color y botones](../Sources/StarkSolutions/Palette.swift) con la guía.

## Al contribuir

1. Comprueba la ventana a 930 × 632 y 1056 × 704 puntos. Revisa también avisos largos, permisos denegados, la vista previa y la escala Retina.
2. Usa controles de SwiftUI accesibles desde teclado y etiquetas para VoiceOver. Los botones de paso indican su posición y el estado seleccionado. Cada ilustración debe tener instrucciones equivalentes en texto.
3. Conserva texto legible sin depender del color. La acción principal, los mensajes y el recorrido de los dedos deben distinguirse en una captura en escala de grises.
4. Usa imágenes sintéticas o capturas con la cámara apagada. Evita incluir video real, información personal y datos de otras aplicaciones en una contribución.

La guía usa [trazos vectoriales de SwiftUI](../Sources/StarkSolutions/GestureDiagram.swift). Los dibujos sirven para enseñar la postura. La detección solo recibe articulaciones extraídas de la cámara por Vision.
