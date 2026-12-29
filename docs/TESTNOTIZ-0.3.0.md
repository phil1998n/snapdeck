# SnapDeck 0.3.0 Build 10

> Historische Notizen zu Build 10. Die aktuelle [Anleitung](BEDIENUNG.md) und die [Installationsschritte](INSTALLATION.md) beziehen sich auf Build 13.

## Zuschneiden im Editor

1. **C** öffnet den Rahmen um das aktuell sichtbare Bild. Ziehe eine der vier Ecken oder eine Kante. Das Drittelraster hilft beim Ausrichten. Der abgedunkelte Rand zeigt, welcher Bereich wegfällt.
2. Ziehe innerhalb des verkleinerten Rahmens, um ihn zu verschieben. Mit den Pfeiltasten lässt er sich pixelweise bewegen.
3. Über die Maßanzeige kannst du Position und Größe in Pixeln eingeben. X und Y beginnen links oben im aufrecht angezeigten Bild. Die Werte beziehen sich auf das Bild vor der Ausgabeskalierung und ohne Zusatzrand. Eine abweichende Ausgabegröße ist separat ausgewiesen.
4. **Anwenden** oder Return bestätigt den Zuschnitt als einen Bearbeitungsschritt. **Abbrechen** oder Esc verwirft den Entwurf. Die Vorschau verändert die gespeicherten Bilddaten erst beim Anwenden. Während der Auswahl bleibt die Bildausgabe gesperrt. Bestätigte Masken liegen im Export weiterhin über dem Inhalt.

## Aufnahme

- **Berechtigungen** zeigt den Status der Bildschirmaufnahme, einen direkten Link, die Datenschutzübersicht und die Möglichkeit zur erneuten Prüfung. SnapDeck prüft die Freigabe bei Rückkehr. Import und Editor sind ohne Bildschirmaufnahme nutzbar.
- **Manuelles Scrollen** funktioniert wie in Build 9. Wähle über ⌥⇧4 einen ruhigen Bereich und bestätige das Zielfenster, falls eine Aufforderung erscheint. Warte auf **Teilbilder · 1**. Scrolle ungefähr eine halbe Auswahlhöhe und fordere über **Nächstes Bild** oder den Kurzbefehl jedes weitere Bild an. **Abschließen** legt das Ergebnis ins Deck. Zum Ausprobieren gibt es die [lokale Scrollprobe](Scrollprobe.html).
- Die App sendet keine Scrollereignisse an andere Programme. Sie benötigt dafür weder Bedienungshilfen noch Eingabeüberwachung.

## Anmeldung

Wähle unter **Allgemein → Autostart** eine der drei Optionen.

| Option | Verhalten |
| --- | --- |
| Aus | Voreinstellung. Das Ausschalten meldet die Anmeldehilfe wieder ab. |
| Jede Anmeldung | Nach der Anmeldung startet SnapDeck in der Menüleiste, sofern es noch nicht läuft. |
| Nach Hochfahren | Die erste Anmeldung nach dem nächsten Systemstart startet SnapDeck. Bei erneuter Anmeldung während derselben Systemlaufzeit beendet sich die Anmeldehilfe ohne erneuten App-Start. |

Die Anmeldung bleibt erforderlich. Es gibt keinen Dienst vor der Anmeldung und keine automatische Benutzeranmeldung. Die Auswahl registriert über ServiceManagement eine eingebettete Hilfe für den aktuellen Benutzer. macOS kann dafür eine Bestätigung verlangen. Über **Anmeldeobjekte öffnen** erreichst du dann die passende Seite. Beim Aktivieren der Startoption nach dem Hochfahren zählt der aktuelle Systemstart bereits als erledigt. Die Hilfe vergleicht den lokalen Kernel-Startzeitpunkt. Kann sie ihn beim Anmelden nicht lesen, lässt sie die App geschlossen. Manuelle Starts bleiben möglich. Die Wiederherstellung geöffneter Apps durch macOS ist davon unabhängig.

Lege die App vor dem Aktivieren an ihrem gewünschten dauerhaften Ort ab. Bei einem Versions- oder Standortwechsel das Anmeldeobjekt vor dem Wechsel ausschalten und danach bei Bedarf wieder einrichten.

## Deck und Links

Das Deck verwendet ab macOS 26 natives Glas, auf älteren Versionen Systemmaterial. Bei reduzierter Transparenz bleiben die Flächen deckend. Die Auffächerung dauert weiterhin 125 ms. **Über** enthält anklickbare Links zu [pniebler.de](https://pniebler.de) und [GitHub](https://github.com/phil1998n/snapdeck). Die App öffnet den Browser nur auf ausdrücklichen Klick.

## Über SnapDeck

Die Projektseite zeigt die aktuelle Version aus dem App-Paket, Philipp Niebler als Entwickler und den Hinweis auf die GNU GPL v3.0. Die [Datenschutzinformationen](../PRIVACY.md), die [Credits](../CREDITS.md) und die [Lizenz](../LICENSE) sind als lokale Texte enthalten. Die Schaltflächen zum Lesen öffnen diese Texte auch offline. Für die Links auf das private GitHub-Projekt kann eine Anmeldung nötig sein.

## Testgrenzen

Die automatisierten Proben nutzen eigene Bilddaten, abgelöste Ansichten, simulierte Anmeldungen und eine lokale Testseite. Die beiden Selbsttests starten weder die normale Menüleisten-App noch die Anmeldehilfe im Betriebsmodus. Die echte Registrierung, Abmeldung und Anmeldung, Systemdialoge, der Start per Finder, der Live-Glaseffekt sowie reale Maus-, Zoom- und Bildschirmtests stehen für diese Version aus.
