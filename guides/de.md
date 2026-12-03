# Leitfaden für Mod-Entwickler: die Beispiel-Mods

[English](en.md) · [Español](es.md) · [Русский](ru.md) · [简体中文](zh_CN.md) · [繁體中文](zh_TW.md) · [Português (Brasil)](pt_BR.md) · [日本語](ja.md) · [한국어](ko.md) · **Deutsch** · [Français](fr.md) · [Italiano](it.md) · [Türkçe](tr.md)

Der Loader bringt zwei Beispiel-Mods mit, beide **aus**. Öffne **MODS** im Hauptmenü, drücke bei einem **AKTIVIEREN** und starte HOOD neu.

## Beispiel-Mods installieren

Sie sind mit dem Loader schon installiert, in `HOOD\mods\hello_hood` und `HOOD\mods\ejemplo_hood`, aber **aus**.

1. Starte HOOD und öffne **MODS** im Hauptmenü (oder drücke **F10**).
2. Drück bei Hello HOOD oder Ejemplo HOOD auf **AKTIVIEREN**.
3. Starte HOOD neu.

Hast du sie gelöscht, kopiere die Ordner `mods\hello_hood` und `mods\ejemplo_hood` aus dem Loader-Zip wieder nach `HOOD\mods\`.

## Hello HOOD

Der kleinste mögliche Mod. Er schreibt die Autoloads des Spiels und jeden Szenenwechsel ins Log (`%APPDATA%\Godot\app_userdata\HOOD\logs\hood_modloader.log`). Lies `mods/hello_hood/main.gd`: etwa 20 Zeilen.

## Ejemplo HOOD

Eine gut lesbare Datei (`mods/ejemplo_hood/main.gd`), die jeden Teil der API nutzt:

| Was er hinzufügt | Wie |
|---|---|
| Straßen-MP (vollautomatische Pistolen-Variante) | `hood.items.derive` |
| Sedan Cohete beim Autohändler | `hood.vehicles.derive`, `hood.vehicles.add_to_dealer` |
| Handy-App EJEMPLO | `hood.phone.add_app` |
| Mission „Gemoddet“ mit eigenen Zielen | `hood.quests.add_condition`, `hood.quests.add` |
| Orange Plattform auf der Karte | `hood.world.add_block` |
| Natives Fenster, HUD-Schild, Meldungen | `hood.ui.window`, `hood.ui.add_hud`, `hood.ui.toast` |
| EINSTELLUNGEN-Knopf im MODS-Fenster | `_mod_settings(box, hood)` |

**Probier es aus:** Aktiviere Ejemplo HOOD, starte ein Spiel, öffne das Handy und nutze die EJEMPLO-App. Die Mission „Gemoddet“ führt dich durch den Rest.

## Bau deinen eigenen Mod

Kopiere eines der Beispiele, benenne den Ordner um und ändere die `id` in `mod.json`. Der Loader ruft beim Spielstart `_mod_init(hood, mod)` auf.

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

## Übersetze deinen Mod

Schreib deine Texte auf Englisch und zeig sie mit `hood.t("...")` an. Leg pro Sprache eine Datei in `lang/` ab, mit dem englischen Text als Schlüssel:

```json
{ "Hello from my mod!": "Hallo aus meinem Mod!" }
```

HOODs Sprachen: `ru es zh_CN zh_TW pt_BR ja ko de fr it tr`. Texte im MODS-Fenster (Name, Beschreibung) werden genauso übersetzt. Fehlende Texte bleiben Englisch.

## Mod Guard

Jeder Mod wird geprüft, bevor er läuft. Braucht deiner etwas Ungewöhnliches (Internet, Programme starten, Dateien außerhalb der Spieldaten…), trag es unter `"permissions"` in `mod.json` ein. Spieler müssen es trotzdem im MODS-Fenster erlauben. Für eigene Daten nimm `user://hood_mods/<dein_mod>/`: das löst nie eine Warnung aus.

## Mehr

Vollständige API-Referenz: [MODDING.md](../../MODDING.md) (Spanisch) und [README.md](../../README.md) (Englisch und Spanisch).
