# Verificación y diagnóstico

## Pruebas automáticas

Ejecuta `swift test` y `./scripts/build-app.sh` desde la raíz. Las pruebas generan coordenadas y un patrón de color para Vision. La salida de eventos se intercepta antes de enviarla al sistema. La compilación revisa la firma local del paquete. GitHub Actions ejecuta ambos pasos para cada pull request y cada cambio en main.

Si GitHub indica que no pudo asignar un equipo y la lista de pasos está vacía, las pruebas siguen pendientes. Comparte el enlace de la ejecución y los resultados locales en el pull request. Quien mantenga el repositorio puede reintentar el mismo commit. Si se ejecutó algún paso, revisa el primero que falló y elimina datos personales antes de compartir el registro.

Estas pruebas comprueban orientación, transiciones, temporización, permisos simulados, límites de pantalla y cancelación. Las pruebas gráficas usan patrones de color y una ventana de prueba fuera de la pantalla. Se omiten si falta una sesión gráfica o un dispositivo Metal. La tasa de reconocimiento de una mano real y la respuesta de cada aplicación requieren una prueba física.

Al ocultar la app o retirar la ventana, la prueba comprueba que el visor se desmonte y libere el fotograma. El compositor de macOS puede conservar una superficie hasta el siguiente dibujo. En seis ciclos se comprueba que no se acumulen imágenes y que todas estén disponibles al volver.

El barrido de pinzas prueba 100 instantes de inicio a 12, 15, 20, 24 y 30 fps para diez duraciones. Se espera un clic por pinza breve y una pareja de inicio y fin de arrastre para la pinza de medio segundo. Las pruebas de pérdida de mano, cambios de app y liberación tardía con desplazamiento se comprueban por separado.

Una secuencia sintética de 30 fotogramas por segundo recorre el mismo planificador que la cámara. Comprueba que cada perfil conserva el clic, el arrastre y el zoom en ambos sentidos con la ventana visible, oculta y bajo presión térmica. En las pruebas de ventana oculta se comprueba también que el visor no conserve imágenes.

En una sesión gráfica de macOS, ejecuta `./scripts/test-practice.sh` para probar la interfaz del laboratorio. Abre una ventana temporal y dirige los eventos del ratón solo a esa ventana. Verifica los seis ejercicios, un arrastre fallido con reintento y la cámara apagada. No mueve el puntero físico ni requiere Accesibilidad. Devuelve un código de error si falta alguna comprobación. La integración continua ejecuta por separado las pruebas que funcionan sin escritorio.

## Prueba de diez segundos sin control del sistema

Pulsa **Probar 10 s** en la ventana. También puedes cerrar la app con ⌘Q y abrirla en modo de diagnóstico desde la raíz.

```sh
open 'dist/Stark Solutions.app' --args --camera-check
```

Autoriza la cámara si macOS lo solicita. Muestra primero una mano abierta y luego solo el índice extendido. El control permanece bloqueado. Al cabo de diez segundos de vista previa se apaga la cámara. La app cuenta los fotogramas procesados, los que contienen una mano completa y los que muestran un gesto reconocido. Un gesto sostenido puede contarse en varios fotogramas. **Rendimiento** conserva las cifras de la prueba en memoria y las distingue de las lecturas en vivo. Puedes cancelar con **Apagar cámara**. Si no se concede acceso a tiempo, la prueba caduca.

| Síntoma | Comprobación |
| --- | --- |
| El script detecta iCloud o falla la verificación de firma | Ejecuta `./scripts/build-app.sh ~/Applications`. Algunas carpetas sincronizadas añaden metadatos al paquete. El script evita instalar en iCloud, verifica la copia final en destinos locales e intenta restaurar la versión anterior si falla. |
| No aparece video | Abre la tapa. Comprueba Cámara en Ajustes del Sistema → Privacidad y seguridad. Cierra otras apps de videollamada si la cámara está ocupada. |
| Hay imagen pero faltan puntos | Ilumina la mano de frente, evita el contraluz y muestra también la muñeca. Aleja la mano si se cortan los dedos. |
| El control se pausa | Evita que entre otra mano en el encuadre. Revisa los fps y la carga del sistema. El control exige imágenes recientes. |
| La pinza no hace clic | Apunta antes de juntar los dedos y mantén los otros tres doblados. Con los otros tres extendidos se activa el zoom. |
| El gesto se reconoce pero el zoom no responde | Prueba los atajos de zoom en la app que tiene el foco. Algunas apps solo admiten gestos de trackpad nativos. |
| Falta Accesibilidad después de recompilar | Cierra la app. Comprueba que la copia autorizada sea la que vas a abrir y vuelve a conceder acceso a esa copia si hace falta. |
| El atajo de emergencia está ocupado | Revisa las funciones rápidas de teclado y cualquier utilidad que use Control + Opción + Esc. El control queda desactivado mientras el atajo no esté disponible. |
| La pinza dejó de arrastrar | Revisa Ajustes → Acciones y el perfil de la aplicación. El arrastre solo está habilitado si la pinza breve está asignada a Clic. |
| No se acepta una señal | Prueba una postura distinta de las guardadas, muestra la muñeca y sostén todos los dedos visibles y quietos. Para repetir, muestra un descanso diferente durante 0,35 s. |
| El segundo monitor desapareció | Al desconectarlo, el destino vuelve a Principal. Comprueba la selección y vuelve a activar el control solo cuando estés listo. |
| La potencia indica una raya | Espera una segunda muestra. En equipos que no ofrecen el contador de energía del proceso, la cifra seguirá sin estar disponible. |

## Comprobación manual para cambios

1. Con la cámara apagada, recorre los seis gestos. Prueba también denegar Cámara y volver a iniciar desde Ajustes.
2. En vista previa, repite cada gesto tres veces con cada mano por separado. Verifica el sentido de los movimientos y que no se envíen eventos. Anota aciertos, falsos positivos, iluminación y fps.
3. En un documento vacío, activa el control de forma explícita. Comprueba puntero, clic y arrastre. Retira la mano en mitad de un arrastre y confirma que el botón se libera.
4. Desplaza una página de prueba y verifica el zoom donde los atajos funcionen. Comprueba navegación en una pestaña con historial sin formularios pendientes.
5. Con el zoom a dos manos desactivado, muestra dos manos y verifica la pausa. Reactiva y pulsa Control + Opción + Esc desde otra aplicación. Comprueba que la cámara se apague y que no se reanude el control al abrir de nuevo.
6. Minimiza la ventana cuando solo está activa la vista previa. Comprueba que la cámara se apague y siga apagada al volver. Repite con el control activo y la opción de segundo plano habilitada. La cámara debería seguir encendida mientras se detecta la mano. Deja de mostrarla durante cinco segundos y verifica el apagado.
7. Cambia el perfil mientras practicas y comprueba el límite indicado en **Rendimiento**. Las cifras pueden tardar un segundo en actualizarse. Valida el perfil y la opción de segundo plano tras cerrar y reabrir la app.
8. Reporta resultados por escrito en [Issues](https://github.com/mitre88/stark-solutions/issues/new/choose). Evita imágenes, videos y registros personales. Para incidentes de privacidad usa [el canal privado](../SECURITY.md).

## Verificar el laboratorio y las preferencias de 0.3

1. Recorre los [seis ejercicios](laboratory.md) primero con el trackpad y después con la mano. Suelta la ficha fuera de la meta y comprueba que puedas reintentar. Ningún ejercicio debe mover el cursor del sistema mediante la cámara.
2. Calibra cada mano y cancela un intento intermedio. Tras completar la pinza debe apagarse la cámara. Guarda un solo ajuste, reinicia la app y comprueba que solo ese lado conserva el alcance. Prueba **Restablecer**.
3. Enseña una postura y descarta el primer borrador. Guarda la siguiente y prueba otra demasiado similar. Comprueba la detección en **Probar señales** y elimina una señal desde la lista. El aprendizaje no debe pedir Accesibilidad.
4. Activa el zoom a dos manos. Muestra dos pinzas, sepáralas y acércalas sin abrirlas. Comprueba las dos trazas y el zoom en vista previa. En una prueba autorizada de control, interrumpe una pinza y verifica la pausa sin clic.
5. Asigna Presentaciones a una app de prueba. Usa una presentación vacía. Comprueba que cambiar de app descarta una pinza pendiente, que se aplica el perfil correcto y que la guía explica cuándo el arrastre está desactivado. Elimina el perfil y confirma que vuelvan las acciones generales.
6. Si tienes un monitor adicional, selecciónalo, comprueba las cuatro esquinas y verifica la pausa al desconectarlo. Prueba el indicador flotante y los tres estilos. Al iniciar sesión desde una instalación configurada voluntariamente para abrirse, la cámara y el control deben permanecer apagados.
7. Anota por separado las pruebas físicas, las simuladas y las que no pudiste ejecutar. Para probar brillo, sonido o multimedia, verifica primero que el equipo admite esas teclas y recupera tus valores iniciales al terminar.

## Clics y navegación

1. Prueba una y dos pinzas rápidas sobre una palabra en un documento de prueba. Repite cambiando de app entre pinzas. El primer clic en el nuevo destino debe ser sencillo.
2. Asigna **Doble clic** y **Clic secundario** a los deslizamientos. Comprueba la etiqueta en vista previa antes de activar el control. En el documento, verifica selección y menú contextual. Devuelve los gestos a sus asignaciones iniciales.
3. En Safari y Chrome con un teclado donde los corchetes necesiten modificadores, abre dos páginas en la misma pestaña y otra pestaña de control. Con el foco fuera del campo de dirección, comprueba que los deslizamientos cambien de página en la misma pestaña. Repite con una distribución donde los corchetes sean directos.
4. Con los corchetes en Mayúsculas u Opción, prueba **Atrás** en un documento desechable de TextEdit. El control debe pausarse, informar que no hay un atajo compatible y dejar intactos el texto y la selección.
