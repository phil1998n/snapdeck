# Grafiken und Medien · Artwork and media

[Deutsch](../README.md) · [English](../README.en.md) · [Credits](../CREDITS.md)

Der [Quellcode](../LICENSE) steht unter GPL-3.0-only. Für die gesondert bereitgestellten SnapDeck-Grafiken, die Medien in dieser Dokumentation und die Marke erteilt die Quellcodelizenz keine zusätzlichen Rechte. Die Namen und Inhalte der Beispieldaten sind fiktiv.

The [source code](../LICENSE) is licensed under GPL-3.0-only. The code license grants no additional rights to the separately supplied SnapDeck artwork, documentation media or trademarks. Demo content and names are fictional.

| Motiv / Artwork | Bearbeitbare Vorlage / Editable original | Build |
| --- | --- | --- |
| App-Icon / App icon | [SVG](../Artwork/SnapDeck-Icon.svg) | [SnapDeck.icns](../Artwork/SnapDeck.icns) |
| Menüleiste / Menu bar | [SVG](../Artwork/MenuBarTemplate.svg) | [1×](../Artwork/MenuBarTemplate.png) · [2×](../Artwork/MenuBarTemplate@2x.png) · [3×](../Artwork/MenuBarTemplate@3x.png) |

Das Skript für die Direktfassung liest die Grafiken zuerst aus einem eigenen Ordner `Brand/`, dann aus `Artwork/`. Ohne beide Ordner lässt sich die App mit Systemsymbolen bauen. Das DMG-Werkzeug benötigt ein App-Icon.

The Direct build script uses a local `Brand/` override first, then `Artwork/`. The app also builds with system icons when both directories are absent. The DMG tool requires an app icon.

Die Ansichten der Ersteinrichtung und des Menüs stammen aus den Oberflächentests von Build 14 bzw. Build 13. Die Kurzfilme kombinieren gestaltete Retina-Motive mit Ausschnitten der SnapDeck-Produktanimation. Sie enthalten keine Tonspur.

The setup and menu images come from the UI tests for Build 14 and Build 13, respectively. The silent short videos combine Retina illustrations with excerpts from the SnapDeck product animation.
