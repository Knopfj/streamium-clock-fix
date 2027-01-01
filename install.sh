#!/bin/sh
# streamium-clock-fix: keeps the clock of a Philips NP2900 internet radio correct.
# Runs on the OpenWrt router (22.03 or newer, nftables).
#
#   sh install.sh <radio-mac> <radio-ip>    install or update
#   sh install.sh remove                    undo everything
#
# SPDX-License-Identifier: MIT

HOST=ecd.dc1.philips.com
PLACEHOLDER=192.0.2.10          # TEST-NET-1 (RFC 5737), never used on the internet
LEASE=4h                        # must be clearly shorter than the night window (0-6 h)
DIR=/etc/streamium-clock
CONF=$DIR/config
SAVED=$DIR/previous-leasetime
CRON=/etc/crontabs/root
ENTRY="/$HOST/$PLACEHOLDER"

die() { echo "Error: $*" >&2; exit 1; }

# uci section of the radio's static lease, e.g. "dhcp.cfg0a1b2c"
radio_section() {
    uci -X show dhcp | grep -i "\.mac=.*$RADIO_MAC" | head -n 1 | cut -d. -f1,2
}

if [ "$1" = remove ]; then
    [ -f $CONF ] || die "not installed"
    . $CONF
    sed -i '/streamium-clock\/update\.sh/d' $CRON
    /etc/init.d/cron restart
    uci -q del_list dhcp.@dnsmasq[0].address="$ENTRY"
    s=$(radio_section)
    if [ -n "$s" ] && [ -f $SAVED ]; then
        old=$(cat $SAVED)
        case "$old" in
            new)  uci delete "$s" ;;
            none) uci -q delete "$s.leasetime" ;;
            *)    uci set "$s.leasetime=$old" ;;
        esac
    fi
    uci commit dhcp
    /etc/init.d/dnsmasq restart
    nft delete table ip streamium_clock 2>/dev/null
    sed -i '/^\/etc\/streamium-clock$/d' /etc/sysupgrade.conf
    rm -rf $DIR /tmp/streamium-clock.state
    echo "Removed. Power-cycle the radio so that it forgets the placeholder address."
    exit 0
fi

RADIO_MAC=$(echo "$1" | tr 'A-F' 'a-f')
RADIO_IP=$2
echo "$RADIO_MAC" | grep -qE '^([0-9a-f]{2}:){5}[0-9a-f]{2}$' || die "usage: sh install.sh <radio-mac> <radio-ip>"
echo "$RADIO_IP" | grep -qE '^([0-9]{1,3}\.){3}[0-9]{1,3}$' || die "usage: sh install.sh <radio-mac> <radio-ip>"
command -v nft >/dev/null || die "nftables not found (OpenWrt 22.03 or newer needed)"
if [ -f $CONF ] && ! grep -qx "RADIO_MAC=$RADIO_MAC" $CONF; then
    die "already installed for another radio, run 'sh install.sh remove' first"
fi
s=$(radio_section)
if [ -n "$s" ]; then
    ip=$(uci -q get "$s.ip")
    [ -z "$ip" ] || [ "$ip" = "$RADIO_IP" ] || die "the router already reserves $ip for this radio, use that address"
fi

mkdir -p $DIR
printf 'RADIO_MAC=%s\nRADIO_IP=%s\n' "$RADIO_MAC" "$RADIO_IP" > $CONF

cat > $DIR/update.sh <<'SCRIPT'
#!/bin/sh
# Called by cron every 5 minutes.
# 1. Redirects the radio's time request to the server's current address.
# 2. From 0 to 6 h, ignores the radio's DHCP renewals. Its lease runs out, it logs on
#    to the network again, and only then does it ask for the time.
HOST=ecd.dc1.philips.com
PLACEHOLDER=192.0.2.10
STATE=/tmp/streamium-clock.state
. /etc/streamium-clock/config

old_ip=$(cut -d' ' -f1 $STATE 2>/dev/null)
list=""
for dns in 9.9.9.9 1.1.1.1 8.8.8.8; do
    list=$(nslookup -type=a $HOST $dns 2>/dev/null | awk '/^Name:/{f=1} f && /^Address/{print $NF}' |
           grep -E '^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$' | grep -vE '^(0|10|127|192\.0\.2|192\.168)\.')
    [ -n "$list" ] && break
done
if [ -z "$list" ]; then
    ip=$old_ip                                  # no answer: keep the last known address
elif [ -n "$old_ip" ] && echo "$list" | grep -qxF "$old_ip"; then
    ip=$old_ip                                  # still valid
else
    ip=$(echo "$list" | head -n 1)
fi
[ -n "$ip" ] || { logger -t streamium-clock "cannot resolve $HOST"; exit 1; }

mode=day
[ "$(date +%H)" -lt 6 ] && mode=night

new="$ip $mode"
[ "$new" = "$(cat $STATE 2>/dev/null)" ] && nft list table ip streamium_clock >/dev/null 2>&1 && exit 0

block=""
[ $mode = night ] && block="ip saddr $RADIO_IP udp dport 67 counter drop"
nft -f - <<RULES || { logger -t streamium-clock "loading the rules failed"; exit 1; }
table ip streamium_clock
delete table ip streamium_clock
table ip streamium_clock {
    chain prerouting {
        type nat hook prerouting priority -110; policy accept;
        ip saddr $RADIO_IP ip daddr $PLACEHOLDER tcp dport 80 counter dnat to $ip
    }
    chain input {
        type filter hook input priority -10; policy accept;
        $block
    }
}
RULES
echo "$new" > $STATE
logger -t streamium-clock "time server $ip, mode $mode"
SCRIPT
chmod +x $DIR/update.sh

# The name of the time server always resolves to the placeholder in the local network
uci -q get dhcp.@dnsmasq[0].address | grep -qF "$ENTRY" ||
    uci add_list dhcp.@dnsmasq[0].address="$ENTRY"

# Short lease for the radio only
if [ -z "$s" ]; then
    s=dhcp.$(uci add dhcp host)
    uci set "$s.name=streamium"
    uci set "$s.mac=$RADIO_MAC"
    [ -f $SAVED ] || echo new > $SAVED
fi
[ -f $SAVED ] || { old=$(uci -q get "$s.leasetime"); echo "${old:-none}" > $SAVED; }
uci set "$s.ip=$RADIO_IP"
uci set "$s.leasetime=$LEASE"
uci commit dhcp
/etc/init.d/dnsmasq restart

touch $CRON
grep -q 'streamium-clock/update\.sh' $CRON || echo "*/5 * * * * $DIR/update.sh" >> $CRON
/etc/init.d/cron enable
/etc/init.d/cron restart
grep -qx $DIR /etc/sysupgrade.conf 2>/dev/null || echo $DIR >> /etc/sysupgrade.conf

rm -f /tmp/streamium-clock.state
$DIR/update.sh
sleep 2
echo "--- Check"
echo "Time server: $(cat /tmp/streamium-clock.state 2>/dev/null || echo MISSING)"
echo "Placeholder: $(nslookup -type=a $HOST 127.0.0.1 2>/dev/null | grep -qF $PLACEHOLDER && echo ok || echo MISSING)"
echo "Lease time:  $(uci -q get "$(radio_section).leasetime" || echo MISSING)"
echo "Cron job:    $(grep -c 'streamium-clock/update\.sh' $CRON)"
echo "Now unplug the radio's power for 10 seconds, so that it picks up the placeholder address."
