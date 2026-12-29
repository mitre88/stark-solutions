# Rendimiento y uso en segundo plano

En la barra izquierda selecciona **Rendimiento** o pulsa **⌘,**. Para revisar la app sin mover el puntero, pulsa **Probar 10 s**. Coloca una mano frente a la cámara, apunta y haz una pinza. Al terminar se apaga la cámara. Los resultados quedan en memoria hasta el siguiente inicio de cámara o hasta que salgas de la app.

![Panel de rendimiento de Stark Solutions](performance.png)

## Cómo leer el panel

| Lectura | Qué mide |
| --- | --- |
| Seguimiento | Fotogramas analizados que llegan a la app por segundo. Los perfiles limitan el trabajo de Vision independientemente del ritmo físico de la cámara. |
| Latencia | Mediana del tiempo entre la captura y la entrega del resultado en la cola principal. Al pasar el puntero sobre la cifra se muestra el percentil 95. El refresco de la pantalla y la respuesta de la app que recibe el gesto quedan fuera. |
| CPU de la app | Segundos de CPU del proceso divididos por tiempo transcurrido. Un 100 % equivale a un núcleo ocupado. Varios hilos pueden sumar más. |
| Potencia | Potencia media atribuida al proceso según el contador de energía de macOS. La diferencia en nanojulios dividida por los segundos y por 1 000 000 da milivatios. Una raya indica que falta una lectura válida. El consumo total de la Mac y el de la batería incluyen más componentes. |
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

**Si necesitas dejar la cámara apagada al minimizar**, desmarca **Mantener el control al ocultar la ventana**. Mostrar la ventana de nuevo nunca reinicia una captura detenida. El perfil de rendimiento y esta preferencia se guardan en la Mac, junto con tus otros ajustes. El estado de control nunca se guarda.

Con control activo, retirar la mano cancela el gesto en curso. Al cabo de cinco segundos sin una mano completa o de un minuto sin acciones, se pausa el control. Si la ventana está oculta, cualquier pausa también apaga la cámara. El modo de bajo consumo de macOS limita el análisis a 15 fps y la presión térmica elevada lo limita a 12 fps. El estado térmico crítico detiene la sesión hasta que inicies otra.

Tras completar la calibración o capturar una señal, la cámara se apaga mientras decides si quieres guardar el resultado. Las sesiones de aprendizaje, prueba de señales y calibración tienen un límite de 45 segundos de muestras.

### Medir el reposo de la app

Abre la guía sin encender la cámara. En Monitor de Actividad localiza el proceso `StarkSolutions` y compara su tiempo acumulado de CPU antes y después de un minuto sin interacción. Anota si la ventana estaba visible. Si hay varias instancias, comprueba que ambas lecturas correspondan al mismo PID.

En una comprobación local de la app 0.2.0 compilada para Apple M5, dos lecturas de `ps` separadas por 51 segundos mostraron el mismo tiempo de CPU acumulado de 1,48 s y 0,0 % de CPU instantánea. La cámara estaba apagada. La resolución del contador era de una centésima de segundo. Esta observación describe una sesión en reposo y no mide el consumo del control oculto ni el gasto de batería.

## Comparación del analizador de 0.4.0 con 0.3.0

Con el visor visible y luz normal, preparar cada resultado tomó **4,35 ms de mediana**, un 23,0 % menos que los 5,65 ms de la versión anterior. El tiempo de CPU por análisis bajó un 38,3 % y el pico de memoria del proceso pasó de 59 a 40 MiB. El cambio evita crear una imagen en espejo en cada fotograma. El visor refleja la superficie compartida al dibujarla. Con luz escasa o intensa, Vision y el visor comparten la misma corrección de exposición.

Cada celda muestra 0.3.0 → 0.4.0. Los valores entre paréntesis indican el mínimo y el máximo de las ocho medianas de tiempo de cada versión. La última columna cuenta los pares donde 0.4.0 tardó menos.

| Equilibrado | Tiempo por análisis en ms (rango) | P95 en ms | CPU por análisis en ms | Pico de RAM en MiB | Pares más rápidos |
| --- | --- | ---: | ---: | ---: | ---: |
| Luz normal | 5,65 (3,83–9,12) → 4,35 (3,20–5,66) | 7,44 → 6,42 | 3,67 → 2,27 | 59 → 40 | 7 de 8 |
| Luz escasa | 6,55 (5,13–13,88) → 4,44 (3,39–9,30) | 9,10 → 6,20 | 4,26 → 2,38 | 61 → 52 | 8 de 8 |
| Luz intensa | 5,92 (4,15–8,15) → 4,66 (2,85–5,35) | 8,10 → 5,92 | 3,74 → 2,41 | 61 → 52,5 | 7 de 8 |
| Ventana oculta | 4,18 (2,97–5,73) → 4,31 (2,81–4,83) | 5,37 → 5,37 | 2,22 → 2,21 | 40 → 40 | 5 de 8 |

**En segundo plano el resultado fue mixto.** Ambas versiones generaron cero vistas previas. La mediana de tiempo subió un 3,0 % y el tiempo de CPU por análisis apenas cambió. Cinco pares mejoraron en tiempo y tres empeoraron. La carga de la Mac varió durante la prueba. Se conservaron todos los resultados, incluido un P95 de 35,4 ms con luz escasa en la versión nueva.

### Cómo repetir la comparación

En un clon con el commit `5e0cbb3`, ejecuta `./scripts/profile.sh 3 4 compare` dos veces. El script compila los dos analizadores con el mismo planificador y alterna el orden de las versiones en cada ronda. Cada proceso precalienta Vision con diez imágenes y recibe 90 entradas sintéticas YUV de 1280 × 720 a 30 Hz. Se alternan cuatro superficies de entrada y se conservan las dos últimas vistas previas mientras se prepara la siguiente. Esta comparación reemplaza el ensayo preliminar con una única superficie estática.

Cuando el análisis se retrasa, la prueba se alarga para conservar el trabajo. Se verifican 72 análisis con 72 imágenes de visor por proceso visible y 60 análisis sin imágenes en segundo plano. El modo habitual sin `compare` sigue descartando entradas tardías.

En una Mac con Apple M5, 16 GB, macOS 27.3.1 y Swift 6.4.4, los dos ensayos sumaron 32 pares. Para cada proceso se divide `1000 × cpuSeconds` entre `analyses`. La tabla agrupa por escenario y versión y toma la mediana de cada métrica. Los porcentajes comparan esas medianas antes de redondear. La energía del proceso por análisis se obtiene al dividir `energyMJ` entre `analyses`. Con luz normal su mediana pasó de 2,86 a 1,65 mJ.

La medición cubre Vision y la preparación de la vista previa. Quedan fuera la cámara física, la composición de la ventana, el refresco de pantalla y la respuesta de otras apps. Este patrón sintético no permite medir la precisión de detección de una mano ni el consumo de batería de la Mac.

[Primer ensayo](benchmarks/p2-arm64.jsonl) · [Segundo ensayo](benchmarks/p2-arm64-repeat.jsonl) · [Código de la prueba](../scripts/Profile.swift)

### Perfiles de 0.4.0 en tiempo real

En el mismo equipo, `./scripts/profile.sh 6 4` generó cuatro rondas de seis segundos por escenario. Esta modalidad reutiliza una imagen YUV, libera el resultado después de cada análisis y omite entradas tardías. La memoria y los tiempos pueden diferir del ensayo de cuatro superficies. Se incluyen las versiones históricas que compila el script. La tabla muestra medianas y el rango de CPU de cada escenario.

| Escenario | Análisis/s | Vistas previas en 6 s | CPU de un núcleo en % (rango) | Potencia en mW | Pico de RAM en MiB | Tiempo por análisis en ms |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 0.1.0 | 29,98 | 180 | 14,16 (11,48–15,36) | 73,5 | 55 | 7,26 |
| 0.2.0 | 23,99 | 144 | 9,82 (8,54–10,16) | 51,5 | 51 | 7,35 |
| Equilibrado | 23,98 | 144 | 5,45 (5,00–5,58) | 46 | 36 | 3,90 |
| Control oculto | 19,98 | 0 | 4,98 (4,66–5,04) | 31,5 | 36 | 5,21 |
| Espera de mano | 9,99 | 60 | 2,56 (2,34–2,81) | 15,5 | 36 | 5,44 |
| Ahorro | 14,99 | 90 | 3,31 (2,62–4,35) | 22 | 36 | 3,74 |
| Fluido | 29,98 | 180 | 6,87 (5,70–7,57) | 54 | 36 | 4,30 |

[28 mediciones en tiempo real](benchmarks/0.4.0-arm64.jsonl)

## Resultados de la versión 0.3.0

En una MacBook con Apple M5 se hicieron dos ensayos independientes de cuatro rondas cada uno. Cada proceso calentó Vision con diez imágenes y recibió seis segundos de un patrón YUV sintético de 1280 × 720 a 30 Hz. Se invirtió el orden de los escenarios en cada ronda par. La tabla resume las medianas de ocho procesos por fila. Los intervalos entre paréntesis indican el mínimo y el máximo de CPU.

| Escenario | Análisis/s | Vistas previas en 6 s | CPU de un núcleo | Potencia del proceso | Pico de RAM | Mediana por análisis |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 0.1.0 original | 22,10 | 133 | 20,40 % (10,42–29,04) | 72 mW | 74,5 MiB | 22,70 ms |
| 0.2.0 Equilibrado | 20,20 | 123 | 15,62 % (8,71–22,59) | 64 mW | 61,5 MiB | 19,46 ms |
| 0.3.0 Equilibrado | 23,32 | 140 | 18,10 % (13,70–20,59) | 68,5 mW | 62 MiB | 12,83 ms |
| Equilibrado con control oculto | 19,07 | 0 | 10,60 % (9,28–11,40) | 40 mW | 42 MiB | 9,55 ms |
| Equilibrado en espera de mano | 9,99 | 60 | 9,08 % (6,66–9,70) | 31,5 mW | 58,5 MiB | 14,78 ms |
| Ahorro | 14,74 | 88,5 | 12,35 % (11,43–14,52) | 45 mW | 58,5 MiB | 24,37 ms |
| Fluido | 28,49 | 172 | 23,38 % (3,81–27,67) | 90 mW | 63 MiB | 12,93 ms |

Con Equilibrado, la mediana de CPU del analizador fue **41,4 % menor al ocultar la ventana** frente a la misma versión visible. En los ocho casos ocultos se generaron cero imágenes de vista previa. La diferencia combina menos análisis por segundo y la eliminación del dibujo. La reducción por ensayo fue del 41,6 % y del 40,8 %.

La carga externa cambió durante las pruebas. En una ronda de Fluido se analizaron apenas 4,15 fotogramas/s con un percentil 95 de 527 ms. Se conservaron todos los datos, incluidos esos extremos. Un valor bajo de CPU también puede indicar que el proceso consiguió analizar pocas imágenes. El perfil visible 0.3 procesó más fotogramas y usó más CPU que el 0.2 en esta muestra. La variabilidad impide atribuir toda la diferencia a una versión.

La prueba mide el planificador, Vision y la preparación de vistas previas. Excluye la cámara física, una mano real, la ventana y la entrega de comandos. Los mW corresponden al proceso de prueba. Estas cifras no predicen la autonomía ni la precisión del reconocimiento.

Para reproducir el ensayo en un clon completo, ejecuta `./scripts/profile.sh 6 4` dos veces. Cada línea JSON corresponde a un proceso. Calcula `100 × cpuSeconds / seconds` y `analyses / seconds` antes de agrupar por `mode`. Compara las medianas de `hidden` y `balanced` con `100 × (1 − oculta / visible)`. El guion compila también los analizadores de [0.1](https://github.com/mitre88/stark-solutions/commit/1e1bee05bd6530b6f42add14314321bb29896930) y [0.2](https://github.com/mitre88/stark-solutions/commit/f8090ca4da90a75d6cd4b6aaa3d3eff08d0bfe01) si esos commits existen localmente.

[28 mediciones del primer ensayo](benchmarks/0.3.0-arm64.jsonl) · [28 mediciones del segundo](benchmarks/0.3.0-arm64-repeat.jsonl) · [Código](../scripts/Profile.swift) · [Planificador](../Sources/StarkSolutions/Performance.swift)

## Referencia histórica de la versión 0.2.0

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

Para repetir la prueba histórica, usa una copia de [0.2.0](https://github.com/mitre88/stark-solutions/tree/f8090ca4da90a75d6cd4b6aaa3d3eff08d0bfe01) con el historial completo. No requiere permisos de Cámara ni de Accesibilidad.

```sh
./scripts/profile.sh 8 4
```

El primer número indica segundos por escenario y el segundo, rondas. Se emite una línea JSON por proceso. Para la referencia se compila el analizador original del commit [1e1bee0](https://github.com/mitre88/stark-solutions/commit/1e1bee05bd6530b6f42add14314321bb29896930) del historial local. Si falta en un clon superficial, el ensayo continúa con la versión actual.

Para verificar la comparación, calcula `100 × cpuSeconds / seconds` en cada fila y toma la mediana por escenario. La reducción relativa se calcula con `100 × (1 − mediana nueva / mediana original)`. Los datos crudos y el código permiten comprobar el efecto de la carga del equipo.

[24 mediciones originales](benchmarks/0.2.0-arm64.jsonl) · [Código del ensayo](../scripts/Profile.swift) · [Política de rendimiento](../Sources/StarkSolutions/Performance.swift) · [Pruebas con la cámara integrada](verification.md)
