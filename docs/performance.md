# Rendimiento y uso en segundo plano

En la barra izquierda selecciona **Rendimiento** o pulsa **⌘,**. Para revisar la app sin mover el puntero, pulsa **Probar 10 s**. Coloca una mano frente a la cámara, apunta y haz una pinza. Al terminar se apaga la cámara. Los resultados quedan en memoria hasta el siguiente inicio de cámara o hasta que salgas de la app.

![Panel de rendimiento de Stark Solutions](performance.png)

## Cómo leer el panel

| Lectura | Qué mide |
| --- | --- |
| Seguimiento | Fotogramas analizados que llegan a la app por segundo. Los perfiles limitan el trabajo de Vision independientemente del ritmo físico de la cámara. |
| Latencia | Mediana del tiempo entre la captura y la entrega del resultado en la cola principal. Al pasar el puntero sobre la cifra se muestra el percentil 95. El refresco de la pantalla y la respuesta de la app que recibe el gesto quedan fuera. |
| CPU de la app | Segundos de CPU del proceso divididos por tiempo transcurrido. Un 100 % equivale a un núcleo ocupado. Varios hilos pueden sumar más. |
| Pico de RAM | Máximo de memoria residente del proceso desde que abrió la app, en MiB. Puede seguir alto después de apagar la cámara. |

Las lecturas en vivo cubren aproximadamente un segundo. La prueba resume diez segundos. Si cambias de perfil durante la prueba, el resumen abarca ambos perfiles. Los fotogramas reconocidos cuentan imágenes individuales, por lo que mantener una postura puede sumar varias detecciones.

## Qué trabaja en cada estado

| Estado | Seguimiento | Video para la interfaz |
| --- | --- | --- |
| Cámara apagada | Detenido. Sin temporizador de vigilancia. | Se descarta el último fotograma. |
| Ventana en primer plano | Hasta 15, 24 o 30 fps según el perfil. | Se muestra la imagen en espejo con las articulaciones. |
| Otra app activa y ventana todavía visible | Vista previa a 12 fps como máximo. Si hay control, se conserva el ritmo del perfil. | Hasta 12 fps. |
| Ventana oculta, minimizada o totalmente cubierta | Solo sigue el control ya activado, si la opción de segundo plano está habilitada. Límites de 15, 20 y 24 fps. | No se generan imágenes ni se actualizan estadísticas en vivo. |
| Vista previa sin una mano completa | Tras 1,5 s baja a 8 fps en Ahorro o 10 fps en los otros perfiles. Al minuto se apaga. | Sigue el ritmo reducido mientras esté visible. |

**Si necesitas dejar la cámara apagada al minimizar**, desmarca **Mantener el control al ocultar la ventana**. Mostrar la ventana de nuevo nunca reinicia una captura detenida. La app recuerda solo el perfil y esta preferencia.

Con control activo, retirar la mano cancela el gesto en curso. Al cabo de cinco segundos sin una mano completa, se pausa el control. Si la ventana está oculta, cualquier pausa también apaga la cámara. El modo de bajo consumo de macOS limita el análisis a 15 fps y la presión térmica elevada lo limita a 12 fps. El estado térmico crítico detiene la sesión hasta que inicies otra.

### Medir el reposo de la app

Abre la guía sin encender la cámara. En Monitor de Actividad localiza el proceso `StarkSolutions` y compara su tiempo acumulado de CPU antes y después de un minuto sin interacción. Anota si la ventana estaba visible. Si hay varias instancias, comprueba que ambas lecturas correspondan al mismo PID.

En una comprobación local de la app 0.2.0 compilada para Apple M5, dos lecturas de `ps` separadas por 51 segundos mostraron el mismo tiempo de CPU acumulado de 1,48 s y 0,0 % de CPU instantánea. La cámara estaba apagada. La resolución del contador era de una centésima de segundo. Esta observación describe una sesión en reposo y no mide el consumo del control oculto ni el gasto de batería.

## Comparación reproducible de la versión 0.2.0

Se ejecutaron cuatro rondas por escenario en un Mac con Apple M5 y 16 GB, macOS 27.3 y Swift 6.4. Cada proceso calentó Vision durante diez imágenes y recibió durante ocho segundos un patrón YUV sintético de 1280 × 720 a 30 Hz. El orden de los escenarios se invirtió en las rondas pares. Los datos son las medianas de cuatro procesos nuevos por fila. Los intervalos entre paréntesis indican mínimo y máximo de CPU.

| Escenario | Análisis/s | Imágenes generadas en 8 s | CPU de un núcleo | Pico de RAM | Tiempo mediano por análisis |
| --- | ---: | ---: | ---: | ---: | ---: |
| 0.1.0 original | 30,0 | 240 | 14,85 % (14,15–15,88) | 101 MiB | 5,93 ms |
| 0.2.0 Equilibrado | 24,0 | 192 | 10,73 % (10,07–12,10) | 70,5 MiB | 4,87 ms |
| Equilibrado con control oculto | 20,0 | 0 | 6,34 % (5,89–6,75) | 46 MiB | 3,46 ms |
| Equilibrado en espera de mano | 10,0 | 80 | 4,78 % (4,69–5,05) | 63,5 MiB | 5,17 ms |
| Ahorro | 15,0 | 120 | 6,98 % (6,76–7,21) | 79 MiB | 5,01 ms |
| Fluido | 29,9 | 239 | 13,81 % (13,17–14,48) | 66 MiB | 5,83 ms |

En este ensayo, la mediana de CPU frente a la versión 0.1.0 bajó un **27,7 %** con Equilibrado y un **57,3 %** con el control oculto. Parte del ahorro proviene de analizar menos fotogramas. Si prefieres un seguimiento a 30 fps, elige Fluido. El consumo varía con otras tareas de la Mac.

El ensayo aísla la planificación, Vision y la creación de imágenes. Fija la política de cada escenario, incluida la de control oculto, para poder medirla sin enviar comandos. Omite la cámara física, la ventana SwiftUI, los servicios del sistema y el movimiento de una mano real. El tiempo por análisis de esta tabla tiene un alcance menor que la latencia del panel. **Las cifras no miden vatios, autonomía ni precisión del reconocimiento.**

### Repetir el ensayo

Desde un clon con historial completo, ejecuta lo siguiente. No requiere permisos de Cámara ni de Accesibilidad.

```sh
./scripts/profile.sh 8 4
```

El primer número indica segundos por escenario y el segundo, rondas. Se emite una línea JSON por proceso. Para la referencia se compila el analizador original del commit [1e1bee0](https://github.com/mitre88/stark-solutions/commit/1e1bee05bd6530b6f42add14314321bb29896930) del historial local. Si falta en un clon superficial, el ensayo continúa con la versión actual.

Para verificar la comparación, calcula `100 × cpuSeconds / seconds` en cada fila y toma la mediana por escenario. La reducción relativa se calcula con `100 × (1 − mediana nueva / mediana original)`. Los datos crudos y el código permiten comprobar el efecto de la carga del equipo.

[24 mediciones originales](benchmarks/0.2.0-arm64.jsonl) · [Código del ensayo](../scripts/Profile.swift) · [Política de rendimiento](../Sources/StarkSolutions/Performance.swift) · [Pruebas con la cámara integrada](verification.md)
