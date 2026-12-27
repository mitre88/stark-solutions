# Interfaz y accesibilidad

La versión 0.3 abre con fondo blanco, barra lateral gris y acento azul. En **Ajustes → General** puedes elegir Claro, Oscuro o Translúcido. Si activas **Reducir transparencia** en macOS, la opción translúcida usa superficies sólidas.

![Laboratorio en modo oscuro, con la cámara apagada](practice-dark.png)

## Orientarse en la ventana

- **Barra superior.** El icono y el texto distinguen cámara apagada, inicio, prueba, vista previa y control activo. El atajo de parada se mantiene visible cuando la Mac acepta gestos.
- **Guía.** Los seis gestos tienen tres pasos ilustrados y una explicación en texto. La barra lateral y las instrucciones cambian si se reasigna la pinza o un deslizamiento. El perfil de la aplicación activa tiene prioridad. Con el zoom a dos manos habilitado puedes alternar entre las ilustraciones de una y dos manos.
- **Laboratorio.** La práctica muestra el ejercicio, el objetivo, una tira con el nombre y el estado de los seis pasos y una indicación para el método de entrada activo. Las herramientas de calibración y aprendizaje piden confirmación antes de guardar.
- **Ajustes.** General, Movimiento, Acciones y Por aplicación comparten controles nativos. Los paneles permiten desplazamiento vertical en ventanas pequeñas. Entrar en ajustes detiene la captura.
- **Rendimiento.** Puedes abrirlo desde cualquier sección con el botón de la barra izquierda o ⌘,. Al pasar el puntero por una lectura aparece su explicación. Una raya representa un dato pendiente o no disponible.
- **Vista previa.** Las articulaciones se superponen al video en espejo. Los dedos que hacen la pinza destacan por tamaño. La segunda mano usa un trazo ámbar y el texto indica si se aceptó el par. Si faltan puntos, la guía pide mostrar los dedos y la muñeca.
- **Indicador flotante.** Se activa en General y solo se muestra durante el control. Indica el gesto o acción y cómo detenerlo. No intercepta clics ni cambia la aplicación activa.

## Paleta sRGB

| Función | Claro | Oscuro |
| --- | --- | --- |
| Fondo | `#FFFFFF` | `#141C2B` |
| Barra lateral y lecturas | `#F5F7FA` | `#1B263A` |
| Separadores | `#DCE2EB` | `#354764` |
| Texto principal | `#182335` | `#F4F7FF` |
| Texto secundario | `#526079` | `#BBC8E3` |
| Acción y selección | `#125CDA` | `#125CDA` |
| Texto azul | `#0B4AB9` | `#93C5FF` |
| Superficie azul | `#EAF2FF` | `#203B65` |
| Avisos que requieren intervención | `#94330E` | `#FFB793` |

La tipografía es la del sistema. Las cifras en directo tienen ancho fijo para que su actualización no mueva el texto contiguo. La [paleta y los botones](../Sources/StarkSolutions/Palette.swift) son compartidos. La guía usa [trazos vectoriales](../Sources/StarkSolutions/GestureDiagram.swift) y se redibuja al cambiar de paso. No mantiene una animación en bucle.

## Al contribuir

1. Comprueba la ventana a 930 × 632 y 1056 × 704 puntos. Revisa mensajes largos, cambios de perfil, cámara denegada y segunda mano. Prueba los tres estilos, con la transparencia del sistema permitida y reducida.
2. Conserva el acceso desde teclado y etiquetas para VoiceOver. Los botones de paso indican su posición y selección. Toda ilustración debe tener instrucciones equivalentes en texto. Cada ejercicio debe identificar la acción en curso sin depender solo del color.
3. Comprueba que los controles de apagado y el estado estén visibles en la ventana mínima. No pidas permisos desde un panel informativo.
4. Adjunta solo vistas con la cámara apagada o datos generados para pruebas. Omite nombres de aplicaciones personales, perfiles reales, información de pantallas y puntos de manos reales.

[Laboratorio](laboratory.md) · [Rendimiento](performance.md) · [Verificación](verification.md)
