![Forma 2.1 — three example widgets made from one Amalfi photo](docs/forma.jpg)

# Forma

**[Download for Apple Silicon · DMG](https://github.com/igornovvs/Forma/releases/download/v2.1.0/Forma-2.1.0-AppleSilicon.dmg)** · [Releases](https://github.com/igornovvs/Forma/releases) · [Русский](README.md)

Keep up to three different photos on your Mac desktop. Frame each size independently, add a caption, then quit the editor. WidgetKit keeps the saved photos on screen.

**Requirements** · Apple Silicon · macOS 14 or later · Russian interface

## Set up your first photo

1. Open the DMG, drag Forma to Applications, eject the disk image and launch Forma from Applications.
2. Select **Новый из фото** (New from photo, ⌘I). Choose a file, drag the picture to adjust its crop and save with ⌘S.
3. Open **Мои виджеты** (My widgets, ⌘O). Note the assigned number or select a layout under one of the three headings.
4. Right-click the desktop, choose **Edit Widgets → Forma**, and add the matching number in small, medium or large.

New layouts fill previously unused numbers automatically. Copies of the same number show the same layout. Add 1, 2 and 3 for three different photos. Save additional layouts and swap them in the editor.

> **First launch.** The 2.1.0 DMG contains an ad hoc signed build without Developer ID or Apple notarization. macOS may block it. Check the [release checksum](https://github.com/igornovvs/Forma/releases/tag/v2.1.0) and [Apple’s guidance](https://support.apple.com/102445). You can also [build from source](CONTRIBUTING.md).

## Editing

- **Заполнить / Вписать** sets Fill or Fit. Position and zoom are separate for each widget size.
- Adjust brightness, contrast, saturation and opacity. Add layers of text, date or time. Dates and times are fixed captions.
- **Сохранить отдельно** (⇧⌘S) makes an independent copy. **Заменить фото** followed by **Обновить** replaces a picture. ⌘E exports a PNG.

## Upgrade from 2.0

Keep widgets 1 and 2. Remove the old **Выбор фото** widget from the desktop, quit Forma and replace the app. Open ⌘O to select the layout for **Виджет 3** and add it from the macOS gallery. Existing layouts and the first two assignments are preserved.

## Troubleshooting and privacy

If a photo is missing, verify its number, save with ⌘S and request a refresh with ⌘R. **Справка → Проверить виджеты…** checks rendering inside Forma. Preview reports before sharing. Leave personal photos and paths out of public issues.

The editor keeps its own copies in `~/Pictures/Forma/Library-v2/`. No account, telemetry or network access is required. Back up this folder before moving to another Mac.

[Report an issue](https://github.com/igornovvs/Forma/issues/new/choose) · [Privacy](PRIVACY.md) · [Build and test](CONTRIBUTING.md) · [MIT license](LICENSE)
