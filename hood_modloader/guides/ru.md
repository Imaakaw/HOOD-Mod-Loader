# Руководство для разработчиков модов: примеры модов

[English](en.md) · [Español](es.md) · **Русский** · [简体中文](zh_CN.md) · [繁體中文](zh_TW.md) · [Português (Brasil)](pt_BR.md) · [日本語](ja.md) · [한국어](ko.md) · [Deutsch](de.md) · [Français](fr.md) · [Italiano](it.md) · [Türkçe](tr.md)

Загрузчик поставляется с двумя примерами модов, они **выключены**. Откройте **МОДЫ** в главном меню, нажмите **ВКЛЮЧИТЬ** и перезапустите HOOD.

## Установка примеров модов

Они уже установлены вместе с загрузчиком, в `HOOD\mods\hello_hood` и `HOOD\mods\ejemplo_hood`, но **выключены**.

1. Запустите HOOD и откройте **МОДЫ** в главном меню (или нажмите **F10**).
2. Нажмите **ВКЛЮЧИТЬ** у Hello HOOD или Ejemplo HOOD.
3. Перезапустите HOOD.

Если вы их удалили, скопируйте папки `mods\hello_hood` и `mods\ejemplo_hood` из архива загрузчика обратно в `HOOD\mods\`.

## Hello HOOD

Самый маленький возможный мод. Пишет в лог автозагрузки игры и каждую смену сцены (`%APPDATA%\Godot\app_userdata\HOOD\logs\hood_modloader.log`). Прочитайте `mods/hello_hood/main.gd`: около 20 строк.

## Ejemplo HOOD

Один понятный файл (`mods/ejemplo_hood/main.gd`), который использует все части API:

| Что добавляет | Как |
|---|---|
| Уличный ПП (автоматический вариант пистолета) | `hood.items.derive` |
| Sedan Cohete у автодилера | `hood.vehicles.derive`, `hood.vehicles.add_to_dealer` |
| Приложение EJEMPLO в телефоне | `hood.phone.add_app` |
| Миссия «С модами» со своими целями | `hood.quests.add_condition`, `hood.quests.add` |
| Оранжевая платформа на карте | `hood.world.add_block` |
| Родное окно, надпись на HUD, сообщения | `hood.ui.window`, `hood.ui.add_hud`, `hood.ui.toast` |
| Кнопка НАСТРОЙКИ в окне МОДЫ | `_mod_settings(box, hood)` |

**Попробуйте:** включите Ejemplo HOOD, начните игру, откройте телефон и запустите приложение EJEMPLO. Миссия «С модами» проведёт дальше.

## Сделайте свой мод

Скопируйте один из примеров, переименуйте папку и поменяйте `id` в `mod.json`. Загрузчик вызывает `_mod_init(hood, mod)` при запуске игры.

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

## Переведите свой мод

Пишите тексты на английском и показывайте их через `hood.t("...")`. Добавьте по файлу на язык в `lang/`, где ключ — английский текст:

```json
{ "Hello from my mod!": "Привет из моего мода!" }
```

Языки HOOD: `ru es zh_CN zh_TW pt_BR ja ko de fr it tr`. Тексты в окне МОДЫ (название, описание) переводятся так же. Чего нет — остаётся на английском.

## Mod Guard

Каждый мод проверяется до запуска. Если вашему нужно что-то необычное (интернет, запуск программ, файлы вне данных игры…), укажите это в `"permissions"` в `mod.json`. Игроку всё равно придётся разрешить это в окне МОДЫ. Для своих данных используйте `user://hood_mods/<ваш_мод>/`: это никогда не вызывает предупреждений.

## Ещё

Полный справочник API: [MODDING.md](../../MODDING.md) (на испанском) и [README.md](../../README.md) (английский и испанский).
