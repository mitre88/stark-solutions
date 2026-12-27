# Verificación y diagnóstico

## Pruebas automáticas

Ejecuta `swift test` y `./scripts/build-app.sh` desde la raíz. Las pruebas generan coordenadas y un patrón de color para Vision. La salida de eventos se intercepta antes de enviarla al sistema. La compilación revisa la firma local del paquete. GitHub Actions ejecuta ambos pasos para cada pull request y cada cambio en main.

Estas pruebas comprueban orientación, transiciones, temporización, permisos simulados, límites de pantalla y cancelación. La tasa de reconocimiento de una mano real y la respuesta de cada aplicación requieren una prueba física.

Una secuencia sintética de 30 fotogramas por segundo recorre el mismo planificador que la cámara. Comprueba que cada perfil conserva el clic, el arrastre y el zoom en ambos sentidos con la ventana visible, oculta y bajo presión térmica. En las pruebas de ventana oculta se comprueba también que el visor no conserve imágenes.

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

## Comprobación manual para cambios

1. Con la cámara apagada, recorre los seis gestos. Prueba también denegar Cámara y volver a iniciar desde Ajustes.
2. En vista previa, repite cada gesto tres veces con cada mano por separado. Verifica el sentido de los movimientos y que no se envíen eventos. Anota aciertos, falsos positivos, iluminación y fps.
3. En un documento vacío, activa el control de forma explícita. Comprueba puntero, clic y arrastre. Retira la mano en mitad de un arrastre y confirma que el botón se libera.
4. Desplaza una página de prueba y verifica el zoom donde los atajos funcionen. Comprueba navegación en una pestaña con historial sin formularios pendientes.
5. Muestra dos manos y verifica la pausa. Reactiva y pulsa Control + Opción + Esc desde otra aplicación. Comprueba que la cámara se apague y que no se reanude el control al abrir de nuevo.
6. Minimiza la ventana cuando solo está activa la vista previa. Comprueba que la cámara se apague y siga apagada al volver. Repite con el control activo y la opción de segundo plano habilitada. La cámara debería seguir encendida mientras se detecta la mano. Deja de mostrarla durante cinco segundos y verifica el apagado.
7. Cambia el perfil mientras practicas y comprueba el límite indicado en **Rendimiento**. Las cifras pueden tardar un segundo en actualizarse. Valida el perfil y la opción de segundo plano tras cerrar y reabrir la app.
8. Reporta resultados por escrito en [Issues](https://github.com/mitre88/stark-solutions/issues/new/choose). Evita imágenes, videos y registros personales. Para incidentes de privacidad usa [el canal privado](../SECURITY.md).
