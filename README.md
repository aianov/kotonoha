<div align="center">

<img src="Opaline/Assets.xcassets/AppIconOpaline.appiconset/Icon-1024.png" width="128" alt="">

# Kotonoha ことのは

**Нативный клиент YouTube для iPhone, чтобы учить японский и корейский через русский**

</div>

Смотришь обычный YouTube, а под видео и поверх него в полноэкранном режиме идут субтитры с подсказками, переводом и разбором каждого слова. Русский нейронный голос читает перевод поверх видео.

Основан на [Opaline](https://github.com/verback2308/Opaline), нативном клиенте YouTube на UIKit. Всё, что связано с изучением языков, лежит в `Opaline/Features/Study`.

## Что умеет

**Японский**
* фуригана над кандзи и ромадзи под словами
* тап по слову открывает словарь JMdict с русскими значениями, разбор формы глагола и карточки кандзи
* разбор всей фразы по словам

**Корейский**
* ханча над словами китайского происхождения
* романизация по произношению, а не по написанию (먹는다 → meongneunda)
* словарь krdict с русскими определениями и японскими эквивалентами
* при тапе отрезаются частицы и окончания, неправильные глаголы приводятся к словарной форме (더워요 → 덥다)

**Общее**
* перевод каждой фразы на русский
* русская озвучка поверх видео, читает ровно то, что написано на плашке, ускоряется если отстаёт и не обрывает фразы
* плашка в полноэкранном режиме двигается, меняет размер и прозрачность, кнопки к прошлой и следующей фразе
* субтитры всего видео списком с переходом по тапу
* сохранённые слова и карточки для повторения
* несколько аккаунтов Google
* язык изучения меняется в настройках, видео с субтитрами только на другом языке переключает его само

Платные API и ключи не нужны. Перевод идёт через открытый веб переводчик Google, при сбое через Apple Translation на устройстве. Голоса берутся из сервиса чтения вслух Microsoft Edge, при сбое используются голоса Apple.

## Сборка

Нужны Mac с Xcode 26 и iPhone на iOS 26. Хватит бесплатного аккаунта Apple, только тогда приложение придётся переустанавливать раз в 7 дней.

```bash
git clone https://github.com/aianov/kotonoha.git
cd kotonoha
cp Config/Local.xcconfig.example Config/Local.xcconfig
```

В `Config/Local.xcconfig` впиши свой `PRODUCT_BUNDLE_IDENTIFIER` (любой, например `com.yourname.kotonoha`) и `DEVELOPMENT_TEAM` (Xcode → Settings → Accounts). Потом открой `Opaline.xcodeproj`, выбери схему Opaline и свой iPhone и нажми Run. Словари уже лежат в репозитории.

Вход в Google делается кодом на google.com/device, пароль в приложение не вводится.

Для установки из терминала есть `tools/install_iphone.sh`, настройки для него в `tools/local.env.example`.

## Как добавить язык

Каждый язык это отдельный модуль в `Opaline/Features/Study/Languages`. Чтобы добавить новый

1. создай папку языка и опиши в ней протокол `StudyLanguage` (разбор строки, поиск в словаре, подсказки над словами, романизация, голоса)
2. положи словарь в `Data` внутри папки
3. добавь язык в `StudyLanguages.all` в `StudyLanguage.swift`

Плеер, плашка, перевод, озвучка и настройки общие для всех языков.

## Пересборка словарей

Исходники словарей в репозиторий не входят. Японские JSON (`jmdict-eng`, `jmdict-rus`, `kanjidic2-en`) скачай из релизов [jmdict-simplified](https://github.com/scriptin/jmdict-simplified/releases) в `data/raw/ja`, корейские XML из [korean-dict-nikl-krdict](https://github.com/spellcheck-ko/korean-dict-nikl-krdict) в `data/raw/ko`.

```bash
python3 tools/build_ja_dict.py
```

```bash
python3 tools/build_ko_dict.py
```

## Лицензии

* код приложения распространяется по GPL 3, как и Opaline, текст в [LICENSE](LICENSE)
* [JMdict и KANJIDIC2](https://www.edrdg.org/edrdg/licence.html) © Electronic Dictionary Research and Development Group, CC BY-SA 4.0
* [한국어기초사전](https://krdict.korean.go.kr) © Национальный институт корейского языка, CC BY-SA 2.0 KR

Личный учебный проект, никак не связан с YouTube и Google.
