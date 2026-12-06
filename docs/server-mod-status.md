<!-- coderabbit-ai-generated:v1 -->

# Estado de mods del servidor

El framework reutiliza los manifiestos `mod.json` y la carga de mods existentes del ModLoader. En un servidor dedicado, `hood.server.mods()` devuelve una copia del estado actual de cada mod descubierto:

```gdscript
func _mod_init(hood, _mod):
    for mod in hood.server.mods():
        hood.log_info("%s v%s: %s" % [mod.id, mod.version, mod.state])
```

Cada entrada contiene `id`, `version`, `enabled` y `state`. `discovered` significa que aún no se ha registrado otro estado; no implica que el mod haya arrancado. La consulta cambia conforme avanza la carga y también muestra los errores existentes del loader. En una partida que no sea servidor dedicado devuelve una lista vacía. No incluye rutas ni expone los manifiestos modificables.

<!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:8678fbe77644d04424ba040880e6f407aaf7de0da2f6a50f8ca0ca9330dcc7c7 -->

`dependencies` en el manifiesto existente es una lista de IDs, sin restricciones de versión. El loader ordena las dependencias antes de sus dependientes y excluye de las etapas ordenadas los mods con dependencias ausentes o inválidas, así como sus dependientes. Los ciclos y los mods bloqueados por ciclos se indican como tales. Los mods deshabilitados, bloqueados o que no arrancan también pueden impedir el inicio de sus dependientes. La prioridad influye en el orden entre mods sin dependencias pendientes. Algunos paquetes se montan durante el descubrimiento, antes de comprobar las dependencias; esta comprobación no proporciona aislamiento.

<!-- /coderabbit-ai-generated:v1 -->

Esta consulta no inicia ni detiene mods y no es el gestor de recursos aislados previsto para la fase 3. Los scripts GDScript y los formatos compatibles existentes se ejecutan con los permisos del proceso; Mod Guard no es un aislamiento. No se ejecutan automáticamente los ZIP descargados por el navegador. Para completar la fase hacen falta un ejecutor con aislamiento verificable, un ciclo de vida de recursos y pruebas en HOOD con clientes reales.
