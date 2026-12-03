# 모드 개발자 가이드: 예제 모드

[English](en.md) · [Español](es.md) · [Русский](ru.md) · [简体中文](zh_CN.md) · [繁體中文](zh_TW.md) · [Português (Brasil)](pt_BR.md) · [日本語](ja.md) · **한국어** · [Deutsch](de.md) · [Français](fr.md) · [Italiano](it.md) · [Türkçe](tr.md)

로더에는 예제 모드 두 개가 **꺼진** 상태로 들어 있습니다. 메인 메뉴에서 **모드**를 열고 하나를 **활성화**한 뒤 HOOD를 다시 시작하세요.

## 예제 모드 설치

로더와 함께 `HOOD\mods\hello_hood`와 `HOOD\mods\ejemplo_hood`에 설치되어 있지만 **꺼져** 있습니다.

1. HOOD를 실행하고 메인 메뉴에서 **모드**를 엽니다 (또는 **F10**).
2. Hello HOOD나 Ejemplo HOOD에서 **활성화**를 누릅니다.
3. HOOD를 다시 시작합니다.

삭제했다면 로더 zip에서 `mods\hello_hood`와 `mods\ejemplo_hood` 폴더를 `HOOD\mods\`로 다시 복사하세요.

## Hello HOOD

가장 작은 모드입니다. 게임의 오토로드와 장면 전환을 로그에 기록합니다(`%APPDATA%\Godot\app_userdata\HOOD\logs\hood_modloader.log`). `mods/hello_hood/main.gd`를 읽어 보세요. 약 20줄입니다.

## Ejemplo HOOD

API의 모든 부분을 사용하는 읽기 쉬운 파일 하나(`mods/ejemplo_hood/main.gd`):

| 추가하는 것 | 방법 |
|---|---|
| 스트리트 SMG (권총의 자동 사격 버전) | `hood.items.derive` |
| 딜러의 Sedan Cohete | `hood.vehicles.derive`, `hood.vehicles.add_to_dealer` |
| 휴대폰 앱 EJEMPLO | `hood.phone.add_app` |
| 자체 목표가 있는 임무 "모드 적용" | `hood.quests.add_condition`, `hood.quests.add` |
| 지도 위의 주황색 발판 | `hood.world.add_block` |
| 기본 창, HUD 라벨, 메시지 | `hood.ui.window`, `hood.ui.add_hud`, `hood.ui.toast` |
| 모드 창의 설정 버튼 | `_mod_settings(box, hood)` |

**해 보기:** Ejemplo HOOD를 활성화하고 게임을 시작한 뒤 휴대폰에서 EJEMPLO 앱을 쓰세요. "모드 적용" 임무가 나머지를 안내합니다.

## 나만의 모드 만들기

예제 중 하나를 복사하고 폴더 이름과 `mod.json`의 `id`를 바꾸세요. 게임이 시작되면 로더가 `_mod_init(hood, mod)`를 호출합니다.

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

## 모드 번역하기

텍스트는 영어로 쓰고 `hood.t("...")`로 표시하세요. `lang/`에 언어별 파일을 하나씩 두고 영어 텍스트를 키로 씁니다:

```json
{ "Hello from my mod!": "내 모드에서 보내는 인사!" }
```

HOOD 언어: `ru es zh_CN zh_TW pt_BR ja ko de fr it tr`. 모드 창의 텍스트(이름, 설명)도 같은 방식으로 번역됩니다. 없는 텍스트는 영어로 남습니다.

## Mod Guard

모든 모드는 실행 전에 검사됩니다. 모드에 특별한 것(인터넷, 프로그램 실행, 게임 데이터 밖의 파일…)이 필요하면 `mod.json`의 `"permissions"`에 적으세요. 그래도 플레이어가 모드 창에서 허용해야 합니다. 데이터 저장에는 `user://hood_mods/<내_모드>/`를 쓰면 경고가 뜨지 않습니다.

## 더 보기

전체 API 참고: [MODDING.md](../../MODDING.md) (스페인어), [README.md](../../README.md) (영어와 스페인어).
