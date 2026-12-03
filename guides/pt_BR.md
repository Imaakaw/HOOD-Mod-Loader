# Guia para desenvolvedores de mods: os mods de exemplo

[English](en.md) · [Español](es.md) · [Русский](ru.md) · [简体中文](zh_CN.md) · [繁體中文](zh_TW.md) · **Português (Brasil)** · [日本語](ja.md) · [한국어](ko.md) · [Deutsch](de.md) · [Français](fr.md) · [Italiano](it.md) · [Türkçe](tr.md)

O loader vem com dois mods de exemplo, **desativados**. Abra **MODS** no menu principal, aperte **ATIVAR** em um deles e reinicie o HOOD.

## Instalar os mods de exemplo

Eles vêm instalados com o loader, em `HOOD\mods\hello_hood` e `HOOD\mods\ejemplo_hood`, mas **desativados**.

1. Abra o HOOD e entre em **MODS** no menu principal (ou aperte **F10**).
2. Aperte **ATIVAR** no Hello HOOD ou no Ejemplo HOOD.
3. Reinicie o HOOD.

Se você apagou, copie de novo as pastas `mods\hello_hood` e `mods\ejemplo_hood` do zip do loader para `HOOD\mods\`.

## Hello HOOD

O menor mod possível. Ele escreve no log os autoloads do jogo e cada troca de cena (`%APPDATA%\Godot\app_userdata\HOOD\logs\hood_modloader.log`). Leia `mods/hello_hood/main.gd`: são umas 20 linhas.

## Ejemplo HOOD

Um único arquivo fácil de ler (`mods/ejemplo_hood/main.gd`) que usa todas as partes da API:

| O que adiciona | Como |
|---|---|
| Submetralhadora de rua (variante automática da pistola) | `hood.items.derive` |
| Sedan Cohete na concessionária | `hood.vehicles.derive`, `hood.vehicles.add_to_dealer` |
| App EJEMPLO no celular | `hood.phone.add_app` |
| Missão "Com mods" com objetivos próprios | `hood.quests.add_condition`, `hood.quests.add` |
| Plataforma laranja no mapa | `hood.world.add_block` |
| Janela nativa, etiqueta no HUD, mensagens | `hood.ui.window`, `hood.ui.add_hud`, `hood.ui.toast` |
| Botão CONFIGURAÇÕES na janela MODS | `_mod_settings(box, hood)` |

**Experimente:** ative o Ejemplo HOOD, comece um jogo, abra o celular e use o app EJEMPLO. A missão "Com mods" guia você no resto.

## Crie seu próprio mod

Copie um dos exemplos, renomeie a pasta e mude o `id` no `mod.json`. O loader chama `_mod_init(hood, mod)` quando o jogo inicia.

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

## Traduza seu mod

Escreva seus textos em inglês e mostre-os com `hood.t("...")`. Adicione um arquivo por idioma em `lang/`, com o texto em inglês como chave:

```json
{ "Hello from my mod!": "Olá do meu mod!" }
```

Idiomas do HOOD: `ru es zh_CN zh_TW pt_BR ja ko de fr it tr`. Os textos da janela MODS (nome, descrição) são traduzidos do mesmo jeito. O que faltar fica em inglês.

## Mod Guard

Cada mod é verificado antes de rodar. Se o seu precisa de algo incomum (internet, executar programas, arquivos fora dos dados do jogo…), coloque em `"permissions"` no `mod.json`. O jogador ainda precisa permitir na janela MODS. Para salvar dados use `user://hood_mods/<seu_mod>/`: isso nunca gera aviso.

## Mais

Referência completa da API: [MODDING.md](../../MODDING.md) (espanhol) e [README.md](../../README.md) (inglês e espanhol).
