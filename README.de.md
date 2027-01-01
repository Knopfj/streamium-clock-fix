# streamium-clock-fix

Hält die Standby-Uhr des Internetradios **Philips NP2900** (Streamium) richtig, allein über den OpenWrt-Router. Am Radio wird nichts verändert.

[English version](README.md)

## Das Problem

Nach dem Einstecken stimmt die Uhr. Danach geht sie jeden Tag einige Sekunden nach, nach Wochen sind es Minuten. Es sieht aus, als hätte Philips den Zeitdienst abgeschaltet. Das stimmt nicht (Stand Januar 2027).

## Die Ursache

Das Radio holt die Zeit per HTTP von `ecd.dc1.philips.com`, nicht per NTP.

1. **Es fragt selten:** nur, wenn es sich ganz neu im Netz anmeldet (DHCP-Discover). Eine normale Verlängerung der Adresse genügt nicht.
2. **Es fragt an der falschen Stelle:** Es merkt sich die Serveradresse vom Einschalten, obwohl sie wechselt.

## Die Lösung

- Der Router nennt dem Radio eine feste Platzhalter-Adresse und leitet sie zur aktuellen Adresse des Servers weiter.
- Das Radio bekommt seine Adresse nur für 4 Stunden. Zwischen 0 und 6 Uhr beantwortet der Router keine Verlängerung. Das Radio meldet sich neu an und stellt die Uhr.

## Einrichten

Voraussetzung: OpenWrt ab 22.03 als DHCP- und DNS-Server, richtige Zeitzone.

```sh
scp -O install.sh root@192.168.1.1:/tmp/
ssh root@192.168.1.1
sh /tmp/install.sh 00:11:22:33:44:55 192.168.1.50   # MAC und IP des Radios
```

Danach das Radio **10 Sekunden vom Strom trennen**. Entfernen: `sh /tmp/install.sh remove`, danach das Radio wieder kurz vom Strom trennen.

Prüfen, Grenzen und weitere Hinweise stehen in der [englischen Fassung](README.md).
