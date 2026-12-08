# Guida per sviluppatori di mod: le mod di esempio

[English](en.md) · [Español](es.md) · [Русский](ru.md) · [简体中文](zh_CN.md) · [繁體中文](zh_TW.md) · [Português (Brasil)](pt_BR.md) · [日本語](ja.md) · [한국어](ko.md) · [Deutsch](de.md) · [Français](fr.md) · **Italiano** · [Türkçe](tr.md)

Il loader include due mod di esempio, **disattivate**. Apri **MOD** nel menu principale, premi **ATTIVA** su una delle due e riavvia HOOD.

## Installare le mod di esempio

Sono già installate con il loader, in `HOOD\mods\hello_hood` e `HOOD\mods\ejemplo_hood`, ma **disattivate**.

1. Avvia HOOD e apri **MOD** nel menu principale (o premi **F10**).
2. Premi **ATTIVA** su Hello HOOD o Ejemplo HOOD.
3. Riavvia HOOD.

Se le hai cancellate, ricopia le cartelle `mods\hello_hood` e `mods\ejemplo_hood` dallo zip del loader in `HOOD\mods\`.

## Hello HOOD

La mod più piccola possibile. Scrive nel log gli autoload del gioco e ogni cambio di scena (`%APPDATA%\Godot\app_userdata\HOOD\logs\hood_modloader.log`). Leggi `mods/hello_hood/main.gd`: sono circa 20 righe.

## Ejemplo HOOD

Un solo file leggibile (`mods/ejemplo_hood/main.gd`) che usa ogni parte dell'API:

| Cosa aggiunge | Come |
|---|---|
| Mitraglietta da strada (variante automatica della pistola) | `hood.items.derive` |
| Sedan Cohete dal concessionario | `hood.vehicles.derive`, `hood.vehicles.add_to_dealer` |
| App EJEMPLO sul telefono | `hood.phone.add_app` |
| Missione "Moddato" con obiettivi propri | `hood.quests.add_condition`, `hood.quests.add` |
| Piattaforma arancione sulla mappa | `hood.world.add_block` |
| Finestra nativa, etichetta nell'HUD, messaggi | `hood.ui.window`, `hood.ui.add_hud`, `hood.ui.toast` |
| Pulsante IMPOSTAZIONI nella finestra MOD | `_mod_settings(box, hood)` |

**Provala:** attiva Ejemplo HOOD, inizia una partita, apri il telefono e usa l'app EJEMPLO. La missione "Moddato" ti guida nel resto.

## Crea la tua mod

Copia uno degli esempi, rinomina la cartella e cambia l'`id` in `mod.json`. Il loader chiama `_mod_init(hood, mod)` all'avvio del gioco.

```
mods/
  my_mod/
    mod.json
    main.gd
    lang/
      es.json
```

```json
{ "id": "my_mod", "name": "My Mod", "version": "1.0.0", "author": "you", "entry": "main.gd", "permissions": [] }
```

```gdscript
extends Node

func _mod_init(hood, mod: Dictionary) -> void:
    hood.ui.toast(hood.t("Hello from my mod!"))
```

## Traduci la tua mod

Scrivi i testi in inglese e mostrali con `hood.t("...")`. Aggiungi un file per lingua in `lang/`, con il testo inglese come chiave:

```json
{ "Hello from my mod!": "Ciao dalla mia mod!" }
```

Lingue di HOOD: `ru es zh_CN zh_TW pt_BR ja ko de fr it tr`. I testi della finestra MOD (nome, descrizione) si traducono allo stesso modo. Quello che manca resta in inglese.

## Mod Guard

Ogni mod viene controllata prima di partire. Se la tua ha bisogno di qualcosa di insolito (internet, eseguire programmi, file fuori dai dati del gioco…), scrivilo in `"permissions"` nel `mod.json`. Il giocatore dovrà comunque permetterlo nella finestra MOD. Per salvare dati usa `user://hood_mods/<la_tua_mod>/`: non fa mai scattare avvisi.

## Altro

Riferimento completo dell'API: [MODDING.md](../../MODDING.md) (spagnolo) e [README.md](../../README.md) (inglese e spagnolo).
