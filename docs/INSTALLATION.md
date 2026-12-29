# SnapDeck 1.0.0 für macOS

[Übersicht](../README.md) · [English](INSTALLATION.en.md) · [Bedienung](BEDIENUNG.md)

SnapDeck läuft auf Macs mit Apple Silicon ab macOS 14. Build 13 wartet im Mac App Store auf Prüfung. Für die Direktfassung gibt es noch keinen öffentlichen DMG-Download. Du kannst sie aus diesem Repository bauen.

## Lokaler Build

Öffne im Terminal den Projektordner. Du brauchst das vollständige Xcode mit macOS-SDK und Python 3. Getestet wurde mit Xcode 27.3. Es gibt keine externen Paketabhängigkeiten.

```sh
bash Scripts/build-direct.sh
```

Die letzte Zeile nennt den Pfad zu `SnapDeck.app` in einem neuen Unterordner von `.build`. Das Skript signiert die App lokal ad hoc. Es installiert oder startet sie nicht. Die lokale Kopie enthält weder eine Developer-ID-Vertriebssignatur noch ein Notarisierungsticket.

Für die Tests im selben Projektordner

```sh
swift test --disable-xctest --enable-swift-testing --no-parallel -j 2
```

Der [Grafikordner](ARTWORK.md) enthält die optionalen App- und Menüleistenbilder. Für ein eigenes Design kannst du die vier Bilddateien in einem lokalen Ordner `Brand/` ersetzen. Die Dateien in `Brand/` haben Vorrang.

## Ein lokales DMG erstellen

Setze für `APP` den vollständigen App-Pfad aus dem ersten Schritt ein. Das Skript braucht das App-Icon, den freien Volumenamen „SnapDeck“ und einen neuen Ausgabepfad. Es hängt sein eigenes Image vorübergehend ein und prüft das schreibgeschützte Ergebnis.

```sh
APP="/Pfad/zu/SnapDeck.app"
/usr/bin/python3 -B Scripts/DMG/make-dmg.py "$APP" .build/SnapDeck-local.dmg
```

## Ein veröffentlichtes DMG installieren

Diese Schritte gelten erst, wenn das offizielle DMG und die passende Prüfsummendatei verfügbar sind.

1. Speichere beide Dateien im selben Ordner und führe dort `shasum -a 256 -c SnapDeck-1.0.0-Build13-arm64.dmg.sha256` aus. Brich bei einer Abweichung ab.
2. Sichere offene Aufnahmen. Deaktiviere vor einem Austausch den Autostart und beende die laufende App.
3. Öffne das DMG. Ziehe SnapDeck auf den Ordner **Programme** und wirf das Volume aus. Starte die App aus **Programme**. Lass bei einer Warnung die Schutzfunktionen von macOS aktiviert und prüfe die Herkunft.
4. Wähle **Zugriff anfragen** für die Bildschirmaufnahme oder **Später** zum Bearbeiten lokaler Bilder. Über **Einstellungen → Berechtigungen → Einrichtung öffnen** gelangst du erneut zur Anleitung.

[Datenschutz](../PRIVACY.md) · [Mitwirkende](../CREDITS.md) · [GPL-3.0-only](../LICENSE)
