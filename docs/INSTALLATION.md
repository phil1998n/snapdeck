# SnapDeck 1.0.0 · Build 11 · RC1

Privater Prüfkandidat für Apple Silicon ab macOS 14. Bitte vor dem Wechsel offene Aufnahmen speichern, SnapDeck beenden und die vorherige App als Rückfallmöglichkeit behalten. Ein aktives Anmeldeobjekt vor einem dauerhaften Austausch in SnapDeck abschalten. Die Testkopie und die alte App verwenden dieselbe Kennung. Beide nie gleichzeitig starten.

## ZIP prüfen und starten

1. ZIP und zugehörige SHA-256-Datei im selben Ordner ablegen. Dort im Terminal `shasum -a 256 -c SnapDeck-1.0.0-Build11-RC1-arm64.zip.sha256` ausführen. Bei Abweichung abbrechen. Die Prüfsumme erkennt Übertragungsfehler. Sie belegt keine Herausgeberidentität, wenn beide Dateien aus derselben ungesicherten Quelle stammen.
2. ZIP mit dem Finder entpacken. SnapDeck.app an einen dauerhaften Ort wie „Programme“ verschieben. Vorhandene Installationen vorher gesondert sichern. Optional im Zielordner `codesign --verify --deep --strict --verbose=2 SnapDeck.app` prüfen.
3. Per Doppelklick starten. Diese lokale Ausgabe ist ad hoc mit Hardened Runtime signiert. Sie trägt keine Developer ID und hat keine Apple-Notarisierung. macOS kann den Start blockieren.
4. Nur bei persönlich verifizierter Herkunft und Integrität und ausschließlich bei der Warnung über einen unbekannten Entwickler oder fehlende Prüfung kann nach dem ersten Startversuch unter **Systemeinstellungen → Datenschutz & Sicherheit → Dennoch öffnen** eine Ausnahme für genau diese App angeboten werden. Bei Schadsoftware-, Manipulations- oder Beschädigungswarnung, unsicherer Herkunft oder gesperrter Ausnahme abbrechen. Gatekeeper und Quarantäne unverändert lassen. [Anleitung von Apple](https://support.apple.com/de-de/102445)
5. SnapDeck erscheint in der Menüleiste. Unter **Über** Version 1.0.0 und Build 11 prüfen. Import und Editor funktionieren ohne Bildschirmfreigabe. Bildschirmaufnahme erst für eine gewollte Aufnahme über macOS erlauben. Die erste Speicherung kann die erneute Auswahl des lokalen Zielordners erfordern. Autostart ist optional.

## Vor der Weitergabe

Eine Schwärzung verdeckt das Bild im gerenderten Export. Das bearbeitbare Original bleibt für Rückgängig im Speicher. Bereits kopierte, gezogene oder gespeicherte Bilder ändern sich dadurch nicht. Scrollserien werden manuell bewegt. Vor dem Teilen Ausgabe auf Vollständigkeit, eingeblendete Fenster und vertrauliche Inhalte prüfen.

Quellcode unter GNU GPL Version 3, ausschließlich diese Version. Lizenz, Datenschutz und Credits sind im App-Paket enthalten. Für die spätere Veröffentlichung sind der passende Quellstand und die separat geprüften Grafikrechte erforderlich.
