# SnapDeck

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/media/readme-header-dark.png">
  <source media="(prefers-color-scheme: light)" srcset="docs/media/readme-header-light.png">
  <img alt="SnapDeck – Screenshots aufnehmen, stapeln, zuschneiden und markieren" src="docs/media/readme-header-light.png">
</picture>

**Screenshots, die sich stapeln.**

SnapDeck ist eine native Screenshot-App für den Mac. Nimm einen Bereich, ein Fenster oder den Bildschirm auf, bearbeite das Ergebnis und teile es, wenn du möchtest. Alles bleibt dabei zunächst lokal auf deinem Mac.

**Apple Silicon · macOS 14+ · Deutsch / English · GPL-3.0-only**

Deutsch · [English](README.en.md) · [Website](https://pniebler.de) · [Installation und Build](docs/INSTALLATION.md)

## SnapDeck 1.0.1 für macOS · Build 14

In [v1.0.1](https://github.com/phil1998n/snapdeck/releases/tag/v1.0.1) bleibt die Aktionsleiste der Ersteinrichtung auch auf kleinen Bildschirmen sichtbar.

**[DMG herunterladen](https://github.com/phil1998n/snapdeck/releases/download/v1.0.1/SnapDeck-1.0.1-Build14-arm64.dmg)** · [SHA-256-Prüfsumme](https://github.com/phil1998n/snapdeck/releases/download/v1.0.1/SnapDeck-1.0.1-Build14-arm64.dmg.sha256)

Die Mac-App-Store-Fassung wartet auf Prüfung.

**[▶ Produktvideo auf YouTube ansehen](https://youtu.be/G861DdfhxL0)** · [Stumme Vorschau · 24 s · MP4](docs/media/snapdeck-de.mp4?raw=true)

## Das kann SnapDeck

- **Aufnehmen:** Bereich, Fenster oder ganzer Bildschirm. Scrollende Inhalte manuell in mehreren Teilbildern erfassen und zusammenfügen.
- **Stapel:** Aufnahmen landen im kleinen schwebenden Deck, das sich beim Überfahren nach oben öffnet. Direkt kopieren, anheften, per Drag-and-drop als PNG ablegen, speichern oder entfernen.
- **Zuschneiden:** Acht Griffe, verschiebbarer Rahmen und genaue Pixelwerte. Änderungen lassen sich rückgängig machen.
- **Markieren und schwärzen:** Pfeile, Linien, Formen, Text, Marker und Nummern. Deckende schwarze Masken im gerenderten Export.
- **Text und QR:** Texterkennung und QR-Erkennung erfolgen lokal auf dem Gerät. Erkannte Links werden nicht automatisch geöffnet.
- **Werkzeuge:** Farbpipette, Pixelmessung, Zoom, Größenänderung, Drehung, Hintergrund und Schatten sowie GIF-Erstellung aus mehreren Aufnahmen.
- **Bibliothek:** Ein optionaler temporärer Cache hält Aufnahmen bis zu einer Stunde im Arbeitsspeicher. Bewusst gesicherte Dateien bleiben bestehen.

[![SnapDeck-Video auf YouTube öffnen. Vorschau mit Markierungen, Deck, Kurzbefehlen und Zuschnitt.](docs/media/readme-features-de.png)](https://youtu.be/G861DdfhxL0)

*Ein Klick auf die Vorschau öffnet das deutsche Produktvideo auf YouTube. Die Abbildungen zeigen fiktive Beispieldaten.*

## Schnellstart

Nach der [Installation oder dem lokalen Build](docs/INSTALLATION.md) findest du SnapDeck in der Menüleiste.

1. Wähle beim ersten Start **Zugriff anfragen** oder **Später**. Die Anleitung zur Bildschirmaufnahme findest du jederzeit unter **Einstellungen → Berechtigungen → Einrichtung öffnen**. Lokale Dateien kannst du ohne Bildschirmfreigabe bearbeiten.
2. Klicke in der Menüleiste auf SnapDeck und wähle **Bereich**. Ziehe einen Rahmen auf und bestätige mit Return. Mit `⌥⇧1` genügt es, die Maustaste nach der Auswahl loszulassen.
3. Aufnahmen erscheinen im Deck. Klicke ins Bild für den Editor oder verwende die Aktionen zum Kopieren, Sichern und Ablegen.
4. Sichere wichtige Aufnahmen vor dem Beenden. Ungesicherte Aufnahmen und Bearbeitungen lassen sich nach dem Beenden nicht wiederherstellen.

### Einrichtung und Menüleiste

<p>
  <img src="docs/media/setup-de.png" width="57%" alt="SnapDeck fragt nach Zugriff auf den Bildschirm">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/media/menu-de-dark.png">
    <img src="docs/media/menu-de-light.png" width="34%" alt="Die vier Aufnahmemodi und Werkzeuge im Menü">
  </picture>
</p>

Einrichtung aus Build 14 und Menü aus Build 13 mit Beispieldaten. Die Sprache wechselst du unter **Einstellungen → Allgemein**.

| Standard-Kurzbefehl | Funktion |
| --- | --- |
| `⌥⇧1` / `2` / `3` | Bereich / Fenster / Bildschirm aufnehmen |
| `⌥⇧4` | Manuelle Scrollaufnahme |
| `⌥⇧5` / `6` / `7` | Text und QR / Messen / Farbe |
| `⌥⇧D` / `B` | Deck auffächern / Bibliothek öffnen |

Die globalen Kurzbefehle sind anpassbar. [Ausführliche Bedienung](docs/BEDIENUNG.md)

## Lokal und privat

SnapDeck benötigt kein Konto und besitzt weder Telemetrie noch einen eigenen Upload- oder Cloud-Dienst. Der optionale Cache ist standardmäßig aus. Bei Aktivierung gilt eine Stunde ab Aufnahme. SnapDeck kann nicht alle Synchronisationsdienste erkennen. Prüfe deshalb, wohin du exportierst oder kopierst. Eine Schwärzung ist im Export deckend, während die Originalpixel für Rückgängig im Arbeitsspeicher verbleiben können. Prüfe jede exportierte Datei vor dem Teilen.

[Datenschutz](PRIVACY.md) · [Mitwirkende und Lizenzen](CREDITS.md)

## Entwicklung und Support

Die Direktfassung nutzt Swift, AppKit und SwiftUI. Für den lokalen Build brauchst du einen Apple-Silicon-Mac mit Xcode und Python 3. Es gibt keine externen Paketabhängigkeiten.

```sh
bash Scripts/build-direct.sh
```

[Build, Tests und DMG](docs/INSTALLATION.md) · [Grafiken und Medien](docs/ARTWORK.md)

Fragen oder einen Fehler melden? Eine genaue Beschreibung der Schritte, die SnapDeck-Version und macOS-Version helfen. Bitte keine vertraulichen Screenshots, Passwörter oder privaten Pfade senden.

**Philipp Niebler** · [Website](https://pniebler.de) · [dev@pniebler.de](mailto:dev@pniebler.de)

Der Quellcode steht unter der [GNU General Public License Version 3](LICENSE), ausschließlich diese Version (GPL-3.0-only).
