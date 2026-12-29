# Mitwirkende und Lizenzen · SnapDeck 1.0.0

## Idee und Entwicklung

Philipp Niebler · Copyright © 2026 Philipp Niebler

Der SnapDeck-Quellcode steht unter der GNU General Public License, Version 3, ausschließlich dieser Version (SPDX GPL-3.0-only). Der vollständige englische Text steht in LICENSE und in der App. Das Programm wird ohne Gewährleistung bereitgestellt, soweit das geltende Recht dies zulässt. Einzelheiten stehen in den Abschnitten 15 und 16 der Lizenz. Der Lizenztext selbst stammt von der Free Software Foundation, Inc.

## Komponenten und Werkzeuge

SnapDeck und die Anmeldehilfe teilen sich das lokale Swift-Modul LoginPolicy. Es sind keine externen Git-Projekte, Swift-Paketabhängigkeiten, fremden Binärbibliotheken oder eingebetteten Frameworks eingebunden. Der Paketmanager und die Tests gehören zur Entwicklungsumgebung.

Swift und Swift Package Manager 6.4.4 sowie Swift Testing aus dieser Toolchain stammen von Apple und den Mitwirkenden des Swift-Projekts. Für die Werkzeuge gelten die Lizenzhinweise der jeweiligen Projekte (Apache License 2.0 mit den jeweils ausgewiesenen Ausnahmen). Die Swift-Laufzeit kommt vom System.

https://github.com/swiftlang/swift
https://github.com/swiftlang/swift-package-manager
https://github.com/swiftlang/swift-testing

## Apple-Systembestandteile

Für macOS 14 und neuer. Die jeweiligen Versionen und Nutzungsbedingungen hängen vom installierten macOS ab. Verwendet werden SwiftUI, AppKit, Foundation, Combine, Carbon HIToolbox, ScreenCaptureKit, Core Graphics, Core Text, Image I/O, Accelerate, Vision, Uniform Type Identifiers, Service Management und Darwin. Weitere Systemanbindungen umfassen Core Foundation, QuartzCore, libSystem, die Objective-C-Laufzeit und Swift-Systemmodule. Diese Komponenten stammen aus dem Betriebssystem. Es werden keine Kopien ihrer Frameworks mitgeliefert.

https://developer.apple.com/documentation/
https://www.apple.com/legal/sla/

## Schrift, Symbole und Gestaltung

Die Oberfläche verwendet die macOS-Systemschrift der San-Francisco-Familie und Systemziffern mit fester Breite. Die Lizenzansicht nutzt die nichtproportionale Systemschrift. SF Symbols liefert die Bedienzeichen. Diese Systemressourcen stammen von Apple Inc. und werden über die System-APIs bezogen. Der Editor fordert bei fehlender hervorgehobener Systemschrift ersatzweise Helvetica Bold an.

Metadaten des geprüften macOS 27.3.1. SFNS 22.0d5e1 und SFNSMono 22.0d3e3 von Apple Inc. Helvetica Bold 22.0d2e1 mit den Hinweisen © 1990–2006 Apple Computer Inc., © 1981 Linotype AG und © 1990–91 Type Solutions Inc. Andere Systeme können andere Versionen bereitstellen.

https://developer.apple.com/fonts/
https://developer.apple.com/sf-symbols/

SnapDeck verteilt keine Apple-Schriftdateien oder SF-Symbolbibliotheken. Das App- und Menüleistenbild der lokalen Testausgabe kommt aus separat bereitgestellten Projektmedien. Die reine Quellfassung verwendet ohne diese Dateien Systemsymbole als Ersatz. Die Quellcodelizenz erteilt keine zusätzlichen Rechte an diesen Medien, Systembestandteilen oder Marken.

# Credits and licenses · SnapDeck 1.0.0

## Concept and development

Philipp Niebler · Copyright © 2026 Philipp Niebler

SnapDeck source code is licensed under the GNU General Public License, version 3 only (SPDX GPL-3.0-only). The full English text is in LICENSE and in the app. The program comes without warranty to the extent permitted by applicable law. See sections 15 and 16 of the license. The license text is by the Free Software Foundation, Inc.

## Components and tools

SnapDeck and its login helper share the local LoginPolicy Swift module. There are no external Git projects, Swift package dependencies, third-party binaries or embedded frameworks. Package management and testing are development tools.

Swift and Swift Package Manager 6.4.4 and Swift Testing from that toolchain are by Apple and the Swift project contributors. Each tool's own license notices apply (Apache License 2.0 with the exceptions specified by each project). The Swift runtime is provided by the system.

https://github.com/swiftlang/swift
https://github.com/swiftlang/swift-package-manager
https://github.com/swiftlang/swift-testing

## Apple system components

For macOS 14 and later. Versions and terms depend on the installed system. SnapDeck uses SwiftUI, AppKit, Foundation, Combine, Carbon HIToolbox, ScreenCaptureKit, Core Graphics, Core Text, Image I/O, Accelerate, Vision, Uniform Type Identifiers, Service Management and Darwin. Additional system links include Core Foundation, QuartzCore, libSystem, the Objective-C runtime and Swift overlays. These components are part of the operating system. No copies of their frameworks are shipped.

https://developer.apple.com/documentation/
https://www.apple.com/legal/sla/

## Fonts, symbols and artwork

The interface uses the macOS San Francisco system family and monospaced digits. The license reader uses the system monospaced font. Controls use SF Symbols. These Apple Inc. resources are accessed through system APIs. If the emphasized system font is unavailable, the editor requests Helvetica Bold.

Metadata on the tested macOS 27.3.1 system. SFNS 22.0d5e1 and SFNSMono 22.0d3e3 by Apple Inc. Helvetica Bold 22.0d2e1 credits © 1990–2006 Apple Computer Inc., © 1981 Linotype AG and © 1990–91 Type Solutions Inc. Versions may differ on other systems.

https://developer.apple.com/fonts/
https://developer.apple.com/sf-symbols/

SnapDeck does not redistribute Apple font files or SF symbol libraries. Local test builds use separately supplied project artwork for the app and menu bar. Source builds fall back to system icons without those files. The source code license grants no additional rights to artwork, system components or trademarks.
