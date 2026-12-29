# SnapDeck 1.0.0 · Build 13

## Direct

Für Apple Silicon ab macOS 14. Vor dem Austausch offene Bilder sichern, bei Bedarf den Autostart deaktivieren und die App beenden. Die bisherige Version als Rückfallkopie aufbewahren. Beide Versionen verwenden dieselbe Kennung.

1. Das DMG und die zugehörige SHA-256-Datei im selben Verzeichnis ablegen. Mit `shasum -a 256 -c SnapDeck-1.0.0-Build13-arm64.dmg.sha256` prüfen. Bei Abweichung abbrechen.
2. DMG öffnen, SnapDeck auf „Programme“ ziehen und das Volume auswerfen. SnapDeck aus „Programme“ öffnen. Bei einer Warnung von macOS die Schutzmechanismen aktiviert lassen und die Herkunft prüfen.
3. **Zugriff anfragen** oder **Später** wählen. Über **Einstellungen → Berechtigungen → Einrichtung öffnen** lässt sich die Anleitung erneut aufrufen. [Zur Bedienung](BEDIENUNG.md)

## Aus den Quellen bauen

Im Projektverzeichnis auf einem Apple-Silicon-Mac mit vollem Xcode, macOS-SDK und Python 3. Getestete Toolchain für Build 13 war Xcode 27.3. Das Projekt hat keine externen Paketabhängigkeiten.

```sh
bash Scripts/build-direct.sh
swift test --disable-xctest --enable-swift-testing --no-parallel -j 2
```

Der erste Befehl erzeugt in einem eigenen Unterordner von `.build` die App mit lokaler Ad-hoc-Signatur. Er installiert und startet sie nicht. Die lokalen Builds enthalten keine Vertriebssignatur oder Apple-Tickets. Ohne eigene Grafiken verwendet die Menüleiste ein Systemsymbol. Für eine eigene Gestaltung vor dem Build die Dateien `SnapDeck.icns`, `MenuBarTemplate.png`, `MenuBarTemplate@2x.png` und `MenuBarTemplate@3x.png` unter `Brand/` bereitstellen. Die separaten Markenressourcen des Herausgebers sind im Quellpaket nicht enthalten.

Bei einem Build mit eigenem Icon erzeugt `/usr/bin/python3 -B Scripts/DMG/make-dmg.py PFAD/SnapDeck.app SnapDeck.dmg` ein lokales, schreibgeschütztes DMG. Das Werkzeug benötigt ein freies Volume namens SnapDeck und hängt ausschließlich das eigene Image zum Erstellen und Prüfen ein. Der Quellcode steht unter [GPL-3.0-only](../LICENSE). [Credits](../CREDITS.md) und [Datenschutz](../PRIVACY.md).
