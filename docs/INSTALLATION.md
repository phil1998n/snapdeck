# SnapDeck 1.0.0 für macOS · Build 13

[Übersicht](../README.md) · [English](INSTALLATION.en.md) · [Bedienung](BEDIENUNG.md)

SnapDeck läuft auf Macs mit Apple Silicon ab macOS 14. Die Mac-App-Store-Fassung wartet auf Prüfung.

## Direktfassung installieren

Das signierte und notarisierte DMG sowie die Prüfsumme sind ab Veröffentlichung von [v1.0.0](https://github.com/phil1998n/snapdeck/releases/tag/v1.0.0) verfügbar.

**[DMG herunterladen](https://github.com/phil1998n/snapdeck/releases/download/v1.0.0/SnapDeck-1.0.0-Build13-arm64.dmg)** · [SHA-256-Prüfsumme](https://github.com/phil1998n/snapdeck/releases/download/v1.0.0/SnapDeck-1.0.0-Build13-arm64.dmg.sha256)

1. Speichere beide Dateien im selben Ordner und führe dort `shasum -a 256 -c SnapDeck-1.0.0-Build13-arm64.dmg.sha256` aus. Brich bei einer Abweichung ab.
2. Sichere offene Aufnahmen. Deaktiviere vor einem Austausch den Autostart und beende die laufende App.
3. Öffne das DMG. Ziehe SnapDeck auf den Ordner **Programme** und wirf das Volume aus. Starte die App aus **Programme**. Lass bei einer Warnung die Schutzfunktionen von macOS aktiviert und prüfe die Herkunft.
4. Wähle **Zugriff anfragen** für die Bildschirmaufnahme oder **Später** zum Bearbeiten lokaler Bilder. Über **Einstellungen → Berechtigungen → Einrichtung öffnen** gelangst du erneut zur Anleitung.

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

[Datenschutz](../PRIVACY.md) · [Mitwirkende](../CREDITS.md) · [GPL-3.0-only](../LICENSE)
