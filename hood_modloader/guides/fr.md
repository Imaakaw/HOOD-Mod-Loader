# Guide pour les créateurs de mods : les mods d'exemple

[English](en.md) · [Español](es.md) · [Русский](ru.md) · [简体中文](zh_CN.md) · [繁體中文](zh_TW.md) · [Português (Brasil)](pt_BR.md) · [日本語](ja.md) · [한국어](ko.md) · [Deutsch](de.md) · **Français** · [Italiano](it.md) · [Türkçe](tr.md)

Le loader est livré avec deux mods d'exemple, **désactivés**. Ouvre **MODS** dans le menu principal, appuie sur **ACTIVER** sur l'un d'eux et redémarre HOOD.

## Installer les mods d'exemple

Ils sont déjà installés avec le loader, dans `HOOD\mods\hello_hood` et `HOOD\mods\ejemplo_hood`, mais **désactivés**.

1. Lance HOOD et ouvre **MODS** dans le menu principal (ou appuie sur **F10**).
2. Appuie sur **ACTIVER** pour Hello HOOD ou Ejemplo HOOD.
3. Redémarre HOOD.

Si tu les as supprimés, recopie les dossiers `mods\hello_hood` et `mods\ejemplo_hood` du zip du loader dans `HOOD\mods\`.

## Hello HOOD

Le plus petit mod possible. Il écrit dans le journal les autoloads du jeu et chaque changement de scène (`%APPDATA%\Godot\app_userdata\HOOD\logs\hood_modloader.log`). Lis `mods/hello_hood/main.gd` : une vingtaine de lignes.

## Ejemplo HOOD

Un seul fichier lisible (`mods/ejemplo_hood/main.gd`) qui utilise chaque partie de l'API :

| Ce qu'il ajoute | Comment |
|---|---|
| SMG de rue (variante automatique du pistolet) | `hood.items.derive` |
| Sedan Cohete chez le concessionnaire | `hood.vehicles.derive`, `hood.vehicles.add_to_dealer` |
| Appli de téléphone EJEMPLO | `hood.phone.add_app` |
| Mission « Moddé » avec ses propres objectifs | `hood.quests.add_condition`, `hood.quests.add` |
| Plateforme orange sur la carte | `hood.world.add_block` |
| Fenêtre native, étiquette dans le HUD, messages | `hood.ui.window`, `hood.ui.add_hud`, `hood.ui.toast` |
| Bouton RÉGLAGES dans la fenêtre MODS | `_mod_settings(box, hood)` |

**Essaie :** active Ejemplo HOOD, lance une partie, ouvre le téléphone et utilise l'appli EJEMPLO. La mission « Moddé » te guide pour la suite.

## Crée ton propre mod

Copie l'un des exemples, renomme le dossier et change l'`id` dans `mod.json`. Le loader appelle `_mod_init(hood, mod)` au démarrage du jeu.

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

## Traduis ton mod

Écris tes textes en anglais et affiche-les avec `hood.t("...")`. Ajoute un fichier par langue dans `lang/`, avec le texte anglais comme clé :

```json
{ "Hello from my mod!": "Bonjour depuis mon mod !" }
```

Langues de HOOD : `ru es zh_CN zh_TW pt_BR ja ko de fr it tr`. Les textes de la fenêtre MODS (nom, description) se traduisent de la même façon. Ce qui manque reste en anglais.

## Mod Guard

Chaque mod est vérifié avant de s'exécuter. Si le tien a besoin de quelque chose d'inhabituel (internet, lancer des programmes, fichiers hors des données du jeu…), indique-le dans `"permissions"` de `mod.json`. Le joueur devra quand même l'autoriser dans la fenêtre MODS. Pour sauvegarder des données, utilise `user://hood_mods/<ton_mod>/` : ça ne déclenche jamais d'alerte.

## Plus

Référence complète de l'API : [MODDING.md](../../MODDING.md) (espagnol) et [README.md](../../README.md) (anglais et espagnol).
