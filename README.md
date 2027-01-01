# streamium-clock-fix

Keeps the standby clock of a **Philips NP2900** (Streamium) internet radio correct, using only your OpenWrt router. Nothing is changed on the radio.

[Deutsche Fassung](README.de.md)

## The symptom

The clock is right after you plug the radio in. Then it falls behind by several seconds a day, and after some weeks it is minutes off. It looks as if Philips had switched off its time service. As of January 2027, it has not.

## The cause

The radio gets its time over plain HTTP from `ecd.dc1.philips.com`, not over NTP. Two habits of the radio get in the way:

1. **It rarely asks.** It requests the time only after it has logged on to the network from scratch (DHCP discover). A normal lease renewal does not count. On a stable network that can take weeks.
2. **It asks at the wrong place.** It looks up the server's address once, at power-on, and keeps it. The service runs behind a cloud load balancer whose addresses change, so later requests go nowhere.

## The fix

| Problem | What the router does |
|---|---|
| Outdated address | Answers the DNS query for the time server with a fixed placeholder (`192.0.2.10`) and redirects it to the server's current address, checked every 5 minutes |
| Rare requests | Gives the radio a 4-hour lease and ignores its renewals between midnight and 6 am. The lease runs out, the radio logs on again and asks for the time |

In the one night measured so far, this happened at 3:58 am. The remaining error was about 0.2 seconds. My radio loses about 9 seconds a day, so it is now never more than about 10 seconds slow.

## Requirements

- OpenWrt 22.03 or newer (nftables), acting as DHCP and DNS server for the radio
- The correct time zone set on the router
- The MAC and IP address of the radio. The router lists both under *Status → Overview → Active DHCP Leases*

## Install

```sh
scp -O install.sh root@192.168.1.1:/tmp/
ssh root@192.168.1.1
sh /tmp/install.sh 00:11:22:33:44:55 192.168.1.50   # MAC and IP of your radio
```

Then **unplug the radio's power for 10 seconds**, so that it picks up the placeholder address.

`udhcpc: no lease, failing` during the installation is harmless. dnsmasq is checking for other DHCP servers.

## Check

The radio reports its own clock in the `Date` header of its UPnP port. It shows local time, although it says GMT:

```sh
curl -sI -X GET http://192.168.1.50:8080/DeviceDescription.xml | grep Date; date
```

On the router, `logread | grep streamium-clock` shows the address in use, and `nft list table ip streamium_clock` shows how often the redirect was used.

Cron logs every run. To keep the system log readable, you can turn that off for all cron jobs:

```sh
uci set system.@system[0].cronloglevel='9'; uci commit system; /etc/init.d/cron restart
```

## Remove

```sh
sh /tmp/install.sh remove
```

Power-cycle the radio afterwards.

## Limits

- Tested with one NP2900 and OpenWrt 25.12.6. Other Streamium models may behave the same way. I have not checked. Reports are welcome.
- If you listen between midnight and 6 am, playback may drop out briefly once.
- It relies on Philips keeping the time service online.
- `ecd.dc1.philips.com` resolves to the placeholder for your whole network. Only the radio is redirected.

Not affiliated with Philips. Use at your own risk.

## License

[MIT](LICENSE)
