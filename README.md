# SnapDeck

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/media/readme-header-dark.png">
  <source media="(prefers-color-scheme: light)" srcset="docs/media/readme-header-light.png">
  <img alt="SnapDeck – Screenshots aufnehmen, stapeln, zuschneiden und markieren" src="docs/media/readme-header-light.png">
</picture>

**Screenshots, die sich stapeln.**

SnapDeck ist eine native Screenshot-App für den Mac. Nimm einen Bereich, ein Fenster oder den Bildschirm auf, bearbeite das Ergebnis und teile es, wenn du möchtest. Alles bleibt dabei zunächst lokal auf deinem Mac.

**Apple Silicon · macOS 14+ · Deutsch / English · GPL-3.0-only**

Deutsch · [English](README.en.md)

> SnapDeck 1.0.0 befindet sich in der Release-Vorbereitung. Es gibt noch keinen öffentlichen Download.

## Das kann SnapDeck

- **Aufnehmen:** Bereich, Fenster oder ganzer Bildschirm. Scrollende Inhalte manuell in mehreren Teilbildern erfassen und zusammenfügen.
- **Stapel:** Aufnahmen landen im kleinen schwebenden Deck, das sich beim Überfahren nach oben öffnet. Direkt kopieren, anheften, per Drag-and-drop als PNG ablegen, speichern oder entfernen.
- **Zuschneiden:** Acht Griffe, verschiebbarer Rahmen und genaue Pixelwerte. Änderungen lassen sich rückgängig machen.
- **Markieren und schwärzen:** Pfeile, Linien, Formen, Text, Marker und Nummern. Deckende schwarze Masken im gerenderten Export.
- **Text und QR:** Texterkennung und QR-Erkennung erfolgen lokal auf dem Gerät. Erkannte Links werden nicht automatisch geöffnet.
- **Werkzeuge:** Farbpipette, Pixelmessung, Zoom, Größenänderung, Drehung, Hintergrund und Schatten sowie GIF-Erstellung aus mehreren Aufnahmen.
- **Bibliothek:** Ein optionaler temporärer Cache hält Aufnahmen bis zu einer Stunde im Arbeitsspeicher. Bewusst gesicherte Dateien bleiben bestehen.

![SnapDeck: Markieren und Schwärzen, Stapeln, Kurzbefehle und präzises Zuschneiden](docs/media/readme-features-de.png)

*Gestaltete Funktionsübersicht aus SnapDeck-Offscreen-Renderings mit fiktiven Beispielinhalten.*

## Schnellstart

Bei der Direktinstallation öffnest du das DMG, ziehst SnapDeck auf den Ordner **Programme** und öffnest die App von dort. Bei einer Installation über den App Store entfällt dieser Schritt.

1. Wähle beim ersten Start **Zugriff anfragen** oder **Später**. Die Anleitung zur Bildschirmaufnahme findest du jederzeit unter **Einstellungen → Berechtigungen → Einrichtung öffnen**. Lokale Dateien kannst du ohne Bildschirmfreigabe bearbeiten.
2. Wähle in der Menüleiste **Bereich aufnehmen** oder nutze `⌥⇧1`. Die Sprache stellst du unter **Einstellungen → Allgemein** ein.
3. Aufnahmen erscheinen im Deck. Klicke ins Bild für den Editor oder verwende die Aktionen zum Kopieren, Sichern und Ablegen.
4. Sichere wichtige Aufnahmen vor dem Beenden. Ungesicherte Aufnahmen und Bearbeitungen lassen sich nach dem Beenden nicht wiederherstellen.

| Standard-Kurzbefehl | Funktion |
| --- | --- |
| `⌥⇧1` / `2` / `3` | Bereich / Fenster / Bildschirm aufnehmen |
| `⌥⇧4` | Manuelle Scrollaufnahme |
| `⌥⇧5` / `6` / `7` | Text und QR / Messen / Farbe |
| `⌥⇧D` / `B` | Deck auffächern / Bibliothek öffnen |

Die globalen Kurzbefehle sind anpassbar. [Ausführliche Bedienung](docs/BEDIENUNG.md)

## Lokal und privat

SnapDeck benötigt kein Konto und besitzt weder Telemetrie noch einen eigenen Upload- oder Cloud-Dienst. Der optionale Cache ist standardmäßig aus; bei Aktivierung gilt eine Stunde ab Aufnahme. SnapDeck kann nicht alle Synchronisationsdienste erkennen. Prüfe deshalb, wohin du exportierst oder kopierst. Eine Schwärzung ist im Export deckend, während die Originalpixel für Rückgängig im Arbeitsspeicher verbleiben können. Prüfe jede exportierte Datei vor dem Teilen.

[Datenschutz](PRIVACY.md) · [Mitwirkende und Lizenzen](CREDITS.md)

## Entwicklung und Support

Native Swift-, AppKit- und SwiftUI-App. Die Entwicklung erfolgt für Apple-Silicon-Macs; es gibt keine Intel-Version. Getrennte Archive für den Direktbezug und den geplanten Mac App Store werden geprüft. Die Anleitung zur öffentlichen Installation und zum reproduzierbaren Build folgt mit dem freigegebenen Release.

Fragen oder einen Fehler melden? Eine genaue Beschreibung der Schritte, die SnapDeck-Version und macOS-Version helfen. Bitte keine vertraulichen Screenshots, Passwörter oder privaten Pfade senden.

**Philipp Niebler** · [Website](https://pniebler.de) · [dev@pniebler.de](mailto:dev@pniebler.de)

Der Quellcode steht unter der [GNU General Public License Version 3](LICENSE), ausschließlich diese Version (GPL-3.0-only).
