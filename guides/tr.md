# Mod geliştiricileri için rehber: örnek modlar

[English](en.md) · [Español](es.md) · [Русский](ru.md) · [简体中文](zh_CN.md) · [繁體中文](zh_TW.md) · [Português (Brasil)](pt_BR.md) · [日本語](ja.md) · [한국어](ko.md) · [Deutsch](de.md) · [Français](fr.md) · [Italiano](it.md) · **Türkçe**

Yükleyici iki örnek modla gelir, ikisi de **kapalı**. Ana menüde **MODLAR**'ı aç, birinde **AÇ**'a bas ve HOOD'u yeniden başlat.

## Örnek modları kur

Yükleyiciyle birlikte `HOOD\mods\hello_hood` ve `HOOD\mods\ejemplo_hood` klasörlerine kurulu gelirler ama **kapalıdırlar**.

1. HOOD'u aç ve ana menüde **MODLAR**'a gir (ya da **F10**'a bas).
2. Hello HOOD veya Ejemplo HOOD'da **AÇ**'a bas.
3. HOOD'u yeniden başlat.

Onları sildiysen, yükleyici zip'indeki `mods\hello_hood` ve `mods\ejemplo_hood` klasörlerini tekrar `HOOD\mods\` içine kopyala.

## Hello HOOD

Olabilecek en küçük mod. Oyunun autoload'larını ve her sahne değişimini günlüğe yazar (`%APPDATA%\Godot\app_userdata\HOOD\logs\hood_modloader.log`). `mods/hello_hood/main.gd` dosyasını oku: yaklaşık 20 satır.

## Ejemplo HOOD

API'nin her parçasını kullanan, kolay okunan tek bir dosya (`mods/ejemplo_hood/main.gd`):

| Ne ekler | Nasıl |
|---|---|
| Sokak SMG'si (tabancanın otomatik sürümü) | `hood.items.derive` |
| Galeride Sedan Cohete | `hood.vehicles.derive`, `hood.vehicles.add_to_dealer` |
| Telefon uygulaması EJEMPLO | `hood.phone.add_app` |
| Kendi hedefleri olan "Modlu" görevi | `hood.quests.add_condition`, `hood.quests.add` |
| Haritada turuncu platform | `hood.world.add_block` |
| Yerel pencere, HUD etiketi, mesajlar | `hood.ui.window`, `hood.ui.add_hud`, `hood.ui.toast` |
| MODLAR penceresinde AYARLAR düğmesi | `_mod_settings(box, hood)` |

**Dene:** Ejemplo HOOD'u aç, oyuna başla, telefonu aç ve EJEMPLO uygulamasını kullan. "Modlu" görevi sana gerisini gösterir.

## Kendi modunu yap

Örneklerden birini kopyala, klasörün adını ve `mod.json` içindeki `id`'yi değiştir. Oyun açılırken yükleyici `_mod_init(hood, mod)` fonksiyonunu çağırır.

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

## Modunu çevir

Metinlerini İngilizce yaz ve `hood.t("...")` ile göster. `lang/` klasörüne her dil için bir dosya ekle; anahtar İngilizce metin olsun:

```json
{ "Hello from my mod!": "Modumdan merhaba!" }
```

HOOD'un dilleri: `ru es zh_CN zh_TW pt_BR ja ko de fr it tr`. MODLAR penceresindeki metinler (ad, açıklama) da aynı şekilde çevrilir. Eksik metinler İngilizce kalır.

## Mod Guard

Her mod çalışmadan önce kontrol edilir. Modunun alışılmadık bir şeye (internet, program çalıştırmak, oyun verisi dışındaki dosyalar…) ihtiyacı varsa bunu `mod.json` içindeki `"permissions"` alanına yaz. Oyuncu yine de MODLAR penceresinde izin vermek zorundadır. Veri kaydetmek için `user://hood_mods/<senin_modun>/` kullan: bu asla uyarı vermez.

## Daha fazlası

API'nin tam başvurusu: [MODDING.md](../../MODDING.md) (İspanyolca) ve [README.md](../../README.md) (İngilizce ve İspanyolca).
