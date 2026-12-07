# 模組開發者指南：範例模組

[English](en.md) · [Español](es.md) · [Русский](ru.md) · [简体中文](zh_CN.md) · **繁體中文** · [Português (Brasil)](pt_BR.md) · [日本語](ja.md) · [한국어](ko.md) · [Deutsch](de.md) · [Français](fr.md) · [Italiano](it.md) · [Türkçe](tr.md)

載入器附有兩個範例模組，預設**關閉**。在主選單開啟**模組**，按下其中一個的**啟用**，然後重新啟動 HOOD。

## 安裝範例模組

它們已隨載入器一起安裝在 `HOOD\mods\hello_hood` 和 `HOOD\mods\ejemplo_hood`，但處於**關閉**狀態。

1. 啟動 HOOD，在主選單開啟**模組**（或按 **F10**）。
2. 在 Hello HOOD 或 Ejemplo HOOD 上按下**啟用**。
3. 重新啟動 HOOD。

如果你刪掉了它們，從載入器的壓縮檔裡把 `mods\hello_hood` 和 `mods\ejemplo_hood` 資料夾複製回 `HOOD\mods\`。

## Hello HOOD

最小的模組。它把遊戲的自動載入項目和每次場景切換寫進記錄檔（`%APPDATA%\Godot\app_userdata\HOOD\logs\hood_modloader.log`）。看看 `mods/hello_hood/main.gd`：大約 20 行。

## Ejemplo HOOD

一個易讀的檔案（`mods/ejemplo_hood/main.gd`），用到了 API 的所有部分：

| 新增了什麼 | 怎麼做 |
|---|---|
| 街頭衝鋒槍（手槍的全自動版本） | `hood.items.derive` |
| 車商的 Sedan Cohete | `hood.vehicles.derive`, `hood.vehicles.add_to_dealer` |
| 手機應用程式 EJEMPLO | `hood.phone.add_app` |
| 有自訂目標的任務「已加模組」 | `hood.quests.add_condition`, `hood.quests.add` |
| 地圖上的橘色平台 | `hood.world.add_block` |
| 原生視窗、HUD 標籤、提示訊息 | `hood.ui.window`, `hood.ui.add_hud`, `hood.ui.toast` |
| 模組視窗裡的設定按鈕 | `_mod_settings(box, hood)` |

**試試看：** 啟用 Ejemplo HOOD，開始遊戲，打開手機並使用 EJEMPLO 應用程式。「已加模組」任務會帶你完成其餘部分。

## 製作你自己的模組

複製一個範例，重新命名資料夾並修改 `mod.json` 裡的 `id`。遊戲啟動時載入器會呼叫 `_mod_init(hood, mod)`。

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

## 翻譯你的模組

用英文寫文字，並用 `hood.t("...")` 顯示。在 `lang/` 裡為每種語言放一個檔案，以英文文字作為鍵：

```json
{ "Hello from my mod!": "來自我的模組的問候！" }
```

HOOD 支援的語言：`ru es zh_CN zh_TW pt_BR ja ko de fr it tr`。模組視窗裡的文字（名稱、描述）也用同樣方式翻譯。缺少的文字維持英文。

## Mod Guard

每個模組在執行前都會被檢查。如果你的模組需要特殊功能（連網、執行程式、存取遊戲資料以外的檔案……），請寫在 `mod.json` 的 `"permissions"` 中。玩家仍需在模組視窗中允許。儲存資料請用 `user://hood_mods/<你的模組>/`：這永遠不會觸發警告。

## 更多

完整 API 參考：[MODDING.md](../../MODDING.md)（西班牙文）和 [README.md](../../README.md)（英文和西班牙文）。
