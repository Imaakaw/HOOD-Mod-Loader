<!-- coderabbit-ai-generated:v1 -->

# Inspector de escena

En HOOD abre **MODS → INSPECTOR DE ESCENA**. Introduce al menos dos caracteres del nombre, la clase o la ruta y pulsa **BUSCAR**. Selecciona un resultado para consultar su ruta, clase, script, grupos, número de hijos, estado de procesamiento y posición si es un nodo 2D o 3D.

El inspector consulta el árbol de escena activo. La escena puede cambiar durante la búsqueda; si un nodo desaparece, vuelve a buscar. La búsqueda avanza por partes para reducir el trabajo en cada fotograma, se detiene al cerrar la ventana y limita el recorrido a 20.000 nodos y los resultados a 200; cuando alcanza un límite lo indica en pantalla.

Esta herramienta no modifica nodos, no ejecuta métodos ni lee propiedades personalizadas de scripts. Las pruebas locales usan un árbol de Godot de prueba; la interfaz y su comportamiento en HOOD siguen pendientes de verificar.
