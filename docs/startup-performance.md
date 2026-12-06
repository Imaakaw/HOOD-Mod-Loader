<!-- coderabbit-ai-generated:v1 -->

# Medir el arranque y el rendimiento de HOOD

En Steam, abre **HOOD → Propiedades → General → Opciones de lanzamiento** y añade `--profile-mods`. En `%APPDATA%/Godot/app_userdata/HOOD/logs/hood_modloader.log`, las líneas `startup profile` indican el tiempo de detección y comprobación de mods, montaje y parches, verificación de parches e inicio síncrono de cada mod. El total de la fase temprana incluye el descubrimiento de mods. Esos tiempos no incluyen la carga del mundo de HOOD ni el trabajo que el mod programe para más tarde.

Para medir impacto durante la partida, compara varias ejecuciones con la misma versión, carpeta de guardado de prueba, zona y configuración gráfica: primero el ModLoader con todos los mods de terceros desactivados; después activa únicamente el mod que quieras medir. Registra por separado el tiempo al menú, el tiempo hasta poder jugar y los FPS o tirones en la misma ruta. Usa una copia de la partida al cambiar mods. Las cargas iniciales y las posteriores deben compararse por separado, porque reutilizan cachés distintas.

La precarga del ModLoader espera 1,5 s después de que el mundo esté listo y luego inicia un recurso de fondo a la vez. `--no-preload` desactiva solo esa precarga adicional; puede aumentar los tirones cuando aparecen modelos por primera vez. Las comprobaciones de Mod Guard y el orden de dependencias se mantienen con estas opciones.
