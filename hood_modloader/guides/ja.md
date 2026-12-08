# MOD開発者向けガイド：サンプルMOD

[English](en.md) · [Español](es.md) · [Русский](ru.md) · [简体中文](zh_CN.md) · [繁體中文](zh_TW.md) · [Português (Brasil)](pt_BR.md) · **日本語** · [한국어](ko.md) · [Deutsch](de.md) · [Français](fr.md) · [Italiano](it.md) · [Türkçe](tr.md)

ローダーには2つのサンプルMODが**オフ**の状態で入っています。メインメニューで**MOD**を開き、どちらかの**有効にする**を押してHOODを再起動してください。

## サンプルMODのインストール

ローダーと一緒に `HOOD\mods\hello_hood` と `HOOD\mods\ejemplo_hood` にインストール済みですが、**オフ**になっています。

1. HOODを起動し、メインメニューで**MOD**を開きます（または **F10** を押します）。
2. Hello HOOD か Ejemplo HOOD の**有効にする**を押します。
3. HOODを再起動します。

削除してしまった場合は、ローダーのzipから `mods\hello_hood` と `mods\ejemplo_hood` フォルダを `HOOD\mods\` にコピーし直してください。

## Hello HOOD

いちばん小さなMODです。ゲームのオートロードとシーンの切り替えをログに書き出します（`%APPDATA%\Godot\app_userdata\HOOD\logs\hood_modloader.log`）。`mods/hello_hood/main.gd` を読んでみてください。約20行です。

## Ejemplo HOOD

APIのすべての機能を使う、読みやすい1つのファイル（`mods/ejemplo_hood/main.gd`）：

| 追加するもの | 方法 |
|---|---|
| ストリートSMG（ピストルのフルオート版） | `hood.items.derive` |
| ディーラーの Sedan Cohete | `hood.vehicles.derive`, `hood.vehicles.add_to_dealer` |
| スマホアプリ EJEMPLO | `hood.phone.add_app` |
| 独自の目標を持つミッション「MOD導入済み」 | `hood.quests.add_condition`, `hood.quests.add` |
| マップ上のオレンジ色の台 | `hood.world.add_block` |
| ネイティブウィンドウ、HUDラベル、メッセージ | `hood.ui.window`, `hood.ui.add_hud`, `hood.ui.toast` |
| MODウィンドウの設定ボタン | `_mod_settings(box, hood)` |

**試してみよう：** Ejemplo HOOD を有効にしてゲームを始め、スマホで EJEMPLO アプリを使ってください。ミッション「MOD導入済み」が残りを案内します。

## 自分のMODを作る

サンプルの1つをコピーし、フォルダ名と `mod.json` の `id` を変えます。ゲーム起動時にローダーが `_mod_init(hood, mod)` を呼びます。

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

## MODを翻訳する

テキストは英語で書き、`hood.t("...")` で表示します。`lang/` に言語ごとのファイルを置き、英語のテキストをキーにします：

```json
{ "Hello from my mod!": "私のMODからこんにちは！" }
```

HOODの言語：`ru es zh_CN zh_TW pt_BR ja ko de fr it tr`。MODウィンドウのテキスト（名前、説明）も同じ方法で翻訳されます。足りないテキストは英語のままです。

## Mod Guard

すべてのMODは実行前にチェックされます。あなたのMODが特殊なこと（インターネット、プログラムの実行、ゲームデータ外のファイル…）を必要とするなら、`mod.json` の `"permissions"` に書いてください。それでもプレイヤーがMODウィンドウで許可する必要があります。データの保存には `user://hood_mods/<あなたのMOD>/` を使えば警告は出ません。

## さらに詳しく

APIの完全なリファレンス：[MODDING.md](../../MODDING.md)（スペイン語）と [README.md](../../README.md)（英語とスペイン語）。
