# 模组开发者指南：示例模组

[English](en.md) · [Español](es.md) · [Русский](ru.md) · **简体中文** · [繁體中文](zh_TW.md) · [Português (Brasil)](pt_BR.md) · [日本語](ja.md) · [한국어](ko.md) · [Deutsch](de.md) · [Français](fr.md) · [Italiano](it.md) · [Türkçe](tr.md)

加载器自带两个示例模组，默认**关闭**。在主菜单打开**模组**，点击其中一个的**启用**，然后重启 HOOD。

## 安装示例模组

它们已随加载器一起安装在 `HOOD\mods\hello_hood` 和 `HOOD\mods\ejemplo_hood`，但处于**关闭**状态。

1. 启动 HOOD，在主菜单打开**模组**（或按 **F10**）。
2. 在 Hello HOOD 或 Ejemplo HOOD 上点击**启用**。
3. 重启 HOOD。

如果你删掉了它们，从加载器的压缩包里把 `mods\hello_hood` 和 `mods\ejemplo_hood` 文件夹复制回 `HOOD\mods\`。

## Hello HOOD

最小的模组。它把游戏的自动加载项和每次场景切换写进日志（`%APPDATA%\Godot\app_userdata\HOOD\logs\hood_modloader.log`）。看看 `mods/hello_hood/main.gd`：大约 20 行。

## Ejemplo HOOD

一个易读的文件（`mods/ejemplo_hood/main.gd`），用到了 API 的所有部分：

| 添加了什么 | 怎么做 |
|---|---|
| 街头冲锋枪（手枪的全自动版本） | `hood.items.derive` |
| 经销商处的 Sedan Cohete | `hood.vehicles.derive`, `hood.vehicles.add_to_dealer` |
| 手机应用 EJEMPLO | `hood.phone.add_app` |
| 带自定义目标的任务“已加模组” | `hood.quests.add_condition`, `hood.quests.add` |
| 地图上的橙色平台 | `hood.world.add_block` |
| 原生窗口、HUD 标签、提示消息 | `hood.ui.window`, `hood.ui.add_hud`, `hood.ui.toast` |
| 模组窗口里的设置按钮 | `_mod_settings(box, hood)` |

**试试看：** 启用 Ejemplo HOOD，开始游戏，打开手机并使用 EJEMPLO 应用。“已加模组”任务会带你完成其余部分。

## 制作你自己的模组

复制一个示例，重命名文件夹并修改 `mod.json` 里的 `id`。游戏启动时加载器会调用 `_mod_init(hood, mod)`。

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

## 翻译你的模组

用英文写文本，并用 `hood.t("...")` 显示。在 `lang/` 里为每种语言放一个文件，以英文文本作为键：

```json
{ "Hello from my mod!": "来自我的模组的问候！" }
```

HOOD 支持的语言：`ru es zh_CN zh_TW pt_BR ja ko de fr it tr`。模组窗口里的文本（名称、描述）也用同样方式翻译。缺少的文本保持英文。

## Mod Guard

每个模组在运行前都会被检查。如果你的模组需要特殊功能（联网、运行程序、访问游戏数据以外的文件……），请写在 `mod.json` 的 `"permissions"` 中。玩家仍需在模组窗口中允许。保存数据请用 `user://hood_mods/<你的模组>/`：这永远不会触发警告。

## 更多

完整 API 参考：[MODDING.md](../../MODDING.md)（西班牙语）和 [README.md](../../README.md)（英语和西班牙语）。
