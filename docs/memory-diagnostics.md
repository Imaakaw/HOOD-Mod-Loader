<!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:86538695ead19596e1b59eb5b12853ea8e5a1c46f919ac3269cc3c34806c3985 -->

# Diagnóstico de memoria en HOOD

Esta captura observa el proceso que ya está abierto y no modifica HOOD ni sus partidas. Sirve para estudiar el aumento de memoria; no demuestra por sí sola que exista una fuga ni identifica la función que la provoca.

## Captura del juego original en Windows

1. Abre una instalación de HOOD sin el ModLoader y reproduce la situación reportada. Anota la versión del juego, si juegas solo o en servidor, la zona y la acción que repites.
2. En PowerShell, consulta el identificador del juego:

   ```powershell
   Get-Process -Name HOOD | Select-Object Id, ProcessName
   ```

   Si hay varios procesos, identifica el correcto y usa su `Id`.
3. Desde la raíz de este repositorio, sustituye `1234` por ese identificador y ejecuta:

   ```powershell
   powershell.exe -NoProfile -File ".\tools\measure_game_memory.ps1" -ProcessId 1234 -OutputPath "$env:USERPROFILE\HOOD-memoria-original.csv"
   ```

   Toma una muestra cada 30 segundos durante 30 minutos. Puedes seguir jugando y detener la captura con Ctrl+C. El archivo se guarda después de cada muestra. Si el nombre ya existe, elige otro para conservar la captura anterior.
4. Después del tiempo inicial de carga, repite una actividad concreta y anota sus horas. Si es posible, haz otra captura con el ModLoader bajo las mismas condiciones, con otro nombre de archivo. Comparte los CSV y tus notas; no envíes archivos del juego ni código descompilado.

## Cómo leer el CSV

`private_bytes` es la memoria privada comprometida que informa el proceso en Windows; `working_set_bytes` es la memoria residente. `virtual_bytes` es el espacio virtual reservado y comprometido, no RAM usada. Los campos de handles e hilos ayudan a detectar recursos que crecen, y `elapsed_ms` indica el tiempo desde el inicio de la captura.

Una subida inicial, la caché o la memoria retenida para reutilizar pueden ser normales. Una subida sostenida durante ciclos equivalentes, sin estabilizarse después de volver a la misma situación, justifica investigar. Para encontrar la causa hacen falta el escenario reproducible y, si están disponibles, datos del profiler o un informe del desarrollador.

## Prueba de la herramienta

Con PowerShell 7 y Python 3 disponibles, `python3 tests/server_framework/memory_capture_test.py /ruta/a/pwsh` prueba la captura usando procesos temporales propios. La compatibilidad con Windows PowerShell 5.1 y la medición de HOOD real siguen pendientes de comprobar en Windows.


<!-- /coderabbit-ai-generated:v1 -->