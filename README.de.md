# Steam Update All Button

**Ein Klick startet alle wartenden Steam-Updates.**

Steam schiebt Updates für Spiele, die du länger nicht gespielt hast, auf *Geplant*, manchmal mehr
als eine Woche lang. Um sie zu starten, muss man jedes einzeln anklicken (was den laufenden
Download unterbricht) oder einzeln in die Warteschlange ziehen. Dieses Tool ergänzt den fehlenden
Button.

![Der Button neben dem Einstellungen-Zahnrad auf Steams Download-Seite](docs/screenshot.png)

*English: [README.md](README.md)*

## Was der Button macht

Auf der Download-Seite erscheint direkt links neben dem Einstellungen-Zahnrad ein Button mit Steams
Download-Symbol, in gleicher Größe und Optik. Ein Klick:

1. schiebt alles aus **Geplant** und **Nicht in der Warteschlange** hinten an die
   Download-Warteschlange, in Steams eigener Reihenfolge. Das funktioniert wie Drag & Drop, der
   **laufende Download wird nicht unterbrochen**;
2. setzt pausierte Downloads fort.

Fährst du mit der Maus über den Button, zeigt ein Tooltip im Steam-Stil die Anzahl der wartenden
Updates. Die Texte folgen Steams Sprache (Deutsch oder Englisch).

## Voraussetzungen

- Windows 10 oder 11
- Steam-Desktop-Client

## Installation

1. Die aktuelle ZIP-Datei unter [Releases](../../releases) herunterladen und entpacken.
2. **`Install.cmd`** doppelklicken. Fragt Windows, ob eine Datei aus dem Internet ausgeführt
   werden soll, bestätigen.
3. Auf Nachfrage Steam einmal neu starten lassen.

Der Button erscheint wenige Sekunden nach dem Steam-Start auf der Download-Seite.

## Deinstallation

**Einstellungen › Apps › Installierte Apps › Steam Update All Button › Deinstallieren**, oder
`Uninstall.cmd` doppelklicken. Das entfernt Button, Hintergrund-Helfer, Autostart-Aufgabe,
Schalter-Datei und Programmordner.

**Aktualisieren:** Die neue ZIP-Datei entpacken und `Install.cmd` erneut ausführen. Die alte
Version wird dabei ersetzt.

## Wie es funktioniert

Steams Oberfläche ist eine Webseite in einem eingebauten Chromium. Steam hat dafür eine
Entwickler-Schnittstelle, die es aktiviert, sobald im Steam-Ordner die leere Datei
`.cef-enable-remote-debugging` liegt. Sie ist nur unter `127.0.0.1:8080` erreichbar.

- `src/SteamUpdateAllButton.ps1` läuft unsichtbar im Hintergrund. Alle 10 Sekunden prüft es, ob
  Steam läuft und der Button geladen ist; falls nicht, lädt es `src/update-all-button.js` über
  diese Schnittstelle in Steam. Die CPU-Last liegt bei etwa 0,05 % eines Kerns.
- Eine Aufgabe *Steam Update All Button* in der Windows-Aufgabenplanung (dein Benutzer, keine
  Administratorrechte) startet den Helfer bei der Anmeldung. Außerdem prüft sie jede Minute, ob er
  noch läuft, und startet ihn neu, falls er gestoppt ist. Solange er läuft, tut diese Prüfung
  nichts.
- `src/update-all-button.js` fügt den Button ein und ruft dieselbe interne Funktion auf, die Steam
  beim Drag & Drop benutzt (`SteamClient.Downloads.SetQueueIndex`).

Außer der leeren Schalter-Datei werden keine Steam-Dateien verändert. Es wird nichts ins Internet
gesendet.

## Sicherheit und Fairness

- **Lokaler Zugriff:** Solange die Entwickler-Schnittstelle aktiv ist, kann jedes Programm auf
  deinem PC die Steam-Oberfläche fernsteuern. Von anderen Geräten aus ist sie nicht erreichbar.
  Die Deinstallation schaltet sie wieder ab (wirksam ab dem nächsten Steam-Start).
- **Spiele / VAC:** Verändert wird nur die Oberfläche des Steam-Clients, keine Spiele und keine
  Spieldateien. Mit VAC hat das nichts zu tun. Valve unterstützt Oberflächen-Mods aber nicht
  offiziell.
- Kein offizielles Valve-Produkt. Nutzung auf eigene Gefahr.

## Fehlerbehebung

- **Kein Button:** Steam komplett beenden (*Steam › Beenden*) und neu starten. Das Protokoll liegt
  unter `%LOCALAPPDATA%\SteamUpdateAllButton\helper.log`.
- **Button an anderer Stelle:** Nach einem Steam-Client-Update weicht der Button eventuell neben
  die Überschrift *Geplant* aus. Er funktioniert dort weiter. Bitte ein Issue anlegen.
- **Port 8080 belegt:** Steams Entwickler-Schnittstelle braucht Port 8080. Belegt ein anderes
  Programm diesen Port, startet sie nicht.
- **Aufgabenplanung zeigt `0x800710E0` als letztes Ergebnis:** Das ist normal. Die minütliche
  Prüfung hat den Helfer bereits laufend vorgefunden und keinen zweiten gestartet.

## Kommandozeile

```powershell
# Dasselbe wie ein Klick auf den Button
& "$env:LOCALAPPDATA\SteamUpdateAllButton\SteamUpdateAllButton.ps1" -RunNow
```

Weitere Schalter: `-Install`, `-Uninstall`, `-Once` (Button einmalig laden, zum Testen).

## Lizenz

[MIT](LICENSE)
