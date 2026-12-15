# Payout-Shop fuer CC: Tweaked

Ein Advanced Computer steuert den oeffentlichen Shopmonitor und den Adminmonitor hinter der Wand. Der Shop verkauft Lagerartikel gegen Bankguthaben, legt sie in eine Ausgabetruhe und meldet das neue Guthaben an die bestehende Casino-Rangliste. Die Bank-ID ist auf **6829** voreingestellt.

## Dein vorhandener Aufbau

In `shop_config.lua` sind das Lager `top` (Binnie-Maschine), die Ausgabetruhe `minecraft:ironchest_crystal_698`, der Shopmonitor `monitor_238`, der Adminmonitor `right`, das Laufwerk `drive_83`, der Lautsprecher `speaker_55` und das Bankmodem `left` eingetragen. `casino_1` ist weiterhin eine Beispiel-ATM-Kennung.

Plethora behandelt `top` als Anschluss **am Computer**, die Transferziele aber aus Sicht des **Lagers**. Die Verbindung zur Crystal Chest ist deshalb noch nicht durch den Namen allein bewiesen. Vor einer Abbuchung prueft der Shop bei Plethora, ob die Ausgabetruhe unter ihrem eingestellten Namen in den Transferzielen des Lagers erscheint. Falls nicht, wird der Kauf ohne Abbuchung abgelehnt. Die Binnie-Maschine und die Crystal Chest koennen jeweils mit einem aktivierten Wired Modem an dasselbe Kabelnetz angeschlossen werden; falls das Lager dadurch einen Netzwerknamen erhaelt, diesen unter `stocks` anstelle von `top` eintragen. Bankserver **und Ranglistencomputer** muessen fuer ihre Rednet-Nachrichten ueber das eingestellte Modem `left` erreichbar sein.

Zur Diagnose am Computer `lua` eingeben, dann `print(textutils.serialize(peripheral.getMethods('top')))` und `print(textutils.serialize(peripheral.call('top', 'getTransferLocations')))` ausfuehren. Letzteres muss `minecraft:ironchest_crystal_698` enthalten; `exit()` verlaesst Lua. Die Binnie-Maschine muss die Inventarmethoden `list`, `size`, `getItemMeta` und `pushItems` bereitstellen. Diese Pruefung veraendert keine Items.

## Tekkit SMP und CC:Tweaked 1.89

Die [Tekkit-SMP-Modliste](https://www.technicpack.net/modpack/tekkit-smp/mods) nennt CC:Tweaked **1.89.2** und **Plethora Peripherals 1.2.3**. Plethora stellt in diesem Modpack bereits die benoetigte [Inventar-Schnittstelle](https://plethora.madefor.cc/methods.html) bereit. Der Shop unterstuetzt Plethoras `getItemMeta`, `list`, `size` und `pushItems` ebenso wie neuere CC:Tweaked-Inventare. Ein Modpack-Update und Lager-Turtles sind dafuer nicht erforderlich. Der konkrete Server kann abweichende Mods oder Einstellungen haben; der Aufbau muss dort getestet werden.

Als Lager kann eine **Crystal Chest von Iron Chests** verwendet werden, sofern Plethora sie ueber ein Wired Modem erkennt. Weitere kompatible grosse Truhen funktionieren ueber dieselbe Schnittstelle. Der Shop verwendet die gemeldeten Plaetze, statt eine feste Lagergroesse anzunehmen. Metadaten und NBT-Hash von Plethora unterscheiden Artikelvarianten, zum Beispiel unterschiedliche Schadenswerte. Bei sehr vielen unterschiedlichen Artikeln kann das Einlesen etwas dauern.

## Aufbau

- Ein Advanced Computer hinter der Wand, zwei getrennte Advanced Monitore und ein Diskettenlaufwerk. Beide Monitore muessen bei Textgroesse `0.5` mindestens **51 x 21 Zeichen** anzeigen. Ein Computer steuert beide Monitore; der Adminmonitor und Computer muessen fuer Kunden unzugaenglich sein.
- Mindestens ein per Wired Modem angeschlossenes Lagerinventar, z. B. eine Crystal Chest, und eine separate per Wired Modem angeschlossene **normale Ausgabetruhe**. Die Wired Modems einschalten und mit Networking Cable verbinden. Weitere Lagertruhen in `stocks` aufnehmen; damit sind auch ueber 100 verschiedene Artikel moeglich. Crystal Chests sind durchsichtig, stelle das Lager daher geschuetzt hinter der Wand auf.
- Ein Rednet-Modem zum Bankserver und zum Ranglistencomputer, optional ein Speaker. Das Diskettenlaufwerk muss erreichbar sein. Die Namen der verbundenen Geraete lassen sich am Shopcomputer mit `lua` und danach `peripheral.getNames()` anzeigen; `exit()` verlaesst die Lua-Eingabe. Alternativ `peripherals`, falls dieses Programm vorhanden ist.
- Die Ausgabetruhe fuer Kunden erreichbar aufstellen. Sie muss vor jedem neuen Kauf **vollstaendig leer** sein. Sie darf nur fuer diesen Shop verwendet werden; kein anderes Programm oder Spieler darf waehrend eines Kaufs Lager oder Ausgabetruhe veraendern.

Direkt in ein Spielerinventar kann CC:Tweaked allein keine Artikel legen. Der Shop verwendet daher die gewuenschte Ausweichloesung mit Ausgabetruhe. Die Texte auf normalen CC-Monitoren sind keine echten Minecraft-Itembilder; angezeigt werden Itemname, Preis und Bestand mit farbigen Markierungen.

## Installation

1. `shop.lua`, `shop_config.lua`, `leaderboard_client.lua` und `startup.lua` ins Hauptverzeichnis des Shopcomputers kopieren. `startup.lua` startet den Shop beim Einschalten automatisch. Bestehende Startup-Dateien vorher sichern.
2. `edit shop_config.lua` ausfuehren. Namen von beiden Monitoren, Laufwerk, Lautsprecher, Modem, Ausgabetruhe und allen Lagertruhen an den eigenen Aufbau anpassen. `atm` auf die Kennung deiner Bank setzen; `casino_1` ist nur ein Beispiel. Die Bank-ID ist 6829. Fehlt der Lautsprecher, funktioniert der Shop ohne Toene.
3. Die Artikel in die Lagertruhen legen, den Computer neu starten oder `shop` ausfuehren. Am Adminmonitor auf **AKTUALISIEREN** tippen. Artikel antippen, Preis ueber das Zahlenfeld eingeben und **OK** druecken. `100000000` entspricht 100 Millionen Dollar pro Stueck. Preis `0` entfernt den Artikel aus dem Shop. Dieselbe Item-ID mit unterschiedlichem NBT wird getrennt verwaltet.
4. Am Shopmonitor Diskette einlegen, **START** antippen und die Bank-PIN eingeben. Ein Artikel-Tipp legt ein Exemplar in den Warenkorb. Im Warenkorb entfernt ein Tipp ein Exemplar. Vor dem Kauf wird die Summe angezeigt; die Ausgabe erfolgt nach bestaetigter Bankabbuchung. Die Truhe nach dem Kauf leeren.
5. **ENDE**, Diskettenentnahme oder 120 Sekunden ohne Bedienung beendet die Sitzung und setzt Warenkorb und Shopseite zurueck. Die Wartezeit kann in der Konfiguration angepasst werden.

Die Startseite blinkt, die Tasten geben Klicktoene aus und der Kauf spielt eine von 20 Preisstufen ab. Ein hoeherer Gesamtpreis fuehrt zu einem hoeheren Ton und bei hohen Stufen zu einer kurzen Fanfare.

Wenn eine Truhe nicht gefunden wird, die Wired Modems auf beiden Truhen per Rechtsklick aktivieren und die Namen mit `peripheral.getNames()` pruefen. In der Lua-Eingabe zeigt `peripheral.getMethods("TRUHENNAME")` die Methoden. Die Lagertruhe braucht `list`, `pushItems` und `getItemMeta` (Plethora) oder `getItemDetail` (neueres CC:Tweaked); die Ausgabetruhe braucht `list` und `size`. Mit `peripheral.call("TRUHENNAME", "getTransferLocations")` laesst sich bei Plethora pruefen, ob der Name der Ausgabetruhe als Ziel erreichbar ist. Nichts dabei zwischen Inventaren verschieben.

## Bank und Rangliste

Die Implementierung nutzt das in den vorhandenen lokalen Bank- und Casino-Projekten gefundene Rednet-Protokoll `banking`: `bal` zur Anmeldung und `wit` zur Abbuchung. `wit` reduziert das Bankguthaben; es ueberweist den Betrag **nicht** auf ein separates Verkaeuferkonto. Bankserver und Shop muessen ueber Rednet verbunden sein. Die angegebenen GitHub-Repositories waren beim Erstellen nicht direkt lesbar; die installierte Bankversion muss daher vor dem Einsatz mit einem kleinen Testbetrag geprueft werden.

Nach erfolgreicher Anmeldung und nach bestaetigter Abbuchung sendet der mitgelieferte Client den Bankstand ohne PIN an die Rangliste. Ein Einkauf ist kein Spielereignis und aendert nicht die Gewinn-/Verluststatistik. Der Client speichert ausstehende Meldungen in `/leaderboard_outbox` und versucht sie erneut, wenn die Rangliste erreichbar ist. Wenn dort `trustedComputers` konfiguriert ist, muss die ID des Shopcomputers freigegeben sein. Die Anzeige zeigt den zuletzt gemeldeten Kontostand; fuer fremde Abbuchungen ausserhalb angebundener Programme erfolgt keine automatische Aktualisierung. Rednet-Nachrichten sind nicht verschluesselt oder authentifiziert.

## Offene Buchung

Vor der Abbuchung wird `/shop_open_purchase` geschrieben. Bei unklarer Bankantwort, Unterbrechung oder unvollstaendiger Ausgabe bleibt der Shop gesperrt. Er bucht **nicht automatisch erneut ab**. Diese Sperre ueberlebt Neustarts. PINs werden nicht im Kaufjournal gespeichert.

1. Den Inhalt von `/shop_open_purchase` und gegebenenfalls `.bak` beziehungsweise `.new` sichern und ansehen. Konto, Betrag, geplante Artikel und soweit bestaetigt Ausgabefortschritt sind dort hinterlegt.
2. Bankkontostand und Bankprotokoll sowie Inhalt der Ausgabetruhe und des Lagers pruefen. Bei einem Absturz waehrend eines Transfers kann der letzte gespeicherte Fortschritt vom tatsaechlichen Bestand abweichen. Fehlende Ware oder eine ggf. noetige Erstattung manuell klaeren; nicht allein aus einer fehlenden Antwort auf eine fehlgeschlagene Abbuchung schliessen.
3. Erst nach vollstaendiger Klaerung auf dem Shopcomputer alle vorhandenen Dateien `/shop_open_purchase`, `/shop_open_purchase.bak` und `/shop_open_purchase.new` entfernen und den Shop neu starten. Die Ranglistenanzeige gegebenenfalls durch eine erneute Anmeldung des Kontos aktualisieren.

## Pruefung

`tests/shop_simulation.lua` simuliert Touch-Bedienung, Anmeldung, Preisfestlegung, Hinzufuegen und Entfernen im Warenkorb, Abbuchung, Warenausgabe und Ranglistenmeldung. Mit `SHOP_PLETHORA=1` simuliert er die aeltere Plethora-Schnittstelle und getrennte NBT-Varianten; mit `SHOP_TIMEOUT=1` die Sperre bei ausbleibender Bankantwort. `SHOP_UNREACHABLE=1` prueft zusammen mit `SHOP_PLETHORA=1`, dass bei einem nicht erreichbaren Ausgabeziel keine Abbuchung erfolgt. Die Tests ersetzen keinen Praxistest im Minecraft-Aufbau; zuerst mit Testkonto und kleinen Betraegen testen.
