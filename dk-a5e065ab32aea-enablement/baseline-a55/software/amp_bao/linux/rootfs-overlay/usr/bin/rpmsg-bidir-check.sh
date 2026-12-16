#!/bin/sh
# rpmsg-bidir-check.sh -- bidirectional rpmsg smoke test.
#
# Sends N pings into /dev/rpmsg0 (the rpmsg-raw cdev exposed by Linux
# bao-rproc + virtio_rpmsg_bus + rpmsg_chrdev), then captures the next
# couple of FreeRTOS heartbeat lines and asserts that the heartbeat's
# 'rx=' counter advanced by N. Heartbeat format (from
# main_rpmsg_console.c, prvProducerTask):
#
#   [FRT] hb uptime=Xs tx=N txfail=K rx=M last="..."
#
# Exit 0 = pass (rx delta == N), 1 = fail (delta wrong, no heartbeat
# in window, or /dev/rpmsg0 missing/busy). The reader runs `cat` in the
# background and is killed after WINDOW_S, so this script always returns
# in bounded time even if the FreeRTOS guest has stopped emitting
# heartbeats. The script does not depend on the BusyBox `timeout` applet.
#
# The rpmsg_char driver (drivers/rpmsg/rpmsg_char.c) allows only ONE
# open() per endpoint -- a second open returns EBUSY. So the background
# reader and the ping writer share a single file descriptor:
# exec 3<>"/dev/rpmsg0" opens once, cat reads via <&3, echo writes via >&3.
# Stop any other `cat /dev/rpmsg0` before running this script.
#
# Usage: rpmsg-bidir-check.sh [N]   (default 3)

set -u

N="${1:-3}"
DEV=/dev/rpmsg0
WINDOW_S=35           # > 3 * 10 s heartbeat period; gives 2-3 hb samples
LOGF=/tmp/rpmsg-bidir-check.log

if [ ! -c "$DEV" ]; then
    echo "FAIL: $DEV not present (is bao-rproc attached?)" >&2
    exit 1
fi

# Open the device once. The reader and writer share this fd.
exec 3<>"$DEV"

# Drain anything already pending in the rpmsg queue -- otherwise an old
# heartbeat captured before we sent any pings would skew the rx-delta.
cat <&3 >/dev/null 2>&1 &
DRAIN_PID=$!
sleep 1
kill "$DRAIN_PID" 2>/dev/null
wait "$DRAIN_PID" 2>/dev/null

# Reader: capture WINDOW_S of heartbeat traffic.
cat <&3 > "$LOGF" 2>&1 &
READER_PID=$!

# Let one heartbeat land that we can use as the BEFORE sample.
sleep 12

# Sample BEFORE rx counter (last heartbeat seen so far).
RX_BEFORE=$(awk '/^\[FRT\] hb / {
    for (i=1;i<=NF;i++) if (substr($i,1,3)=="rx=") { sub("rx=","",$i); v=$i }
} END { if (v=="") { print "MISSING" } else { print v } }' "$LOGF")

if [ "$RX_BEFORE" = "MISSING" ]; then
    kill "$READER_PID" 2>/dev/null
    wait "$READER_PID" 2>/dev/null
    exec 3>&-
    echo "FAIL: no heartbeat captured in first 12 s -- FreeRTOS hung?" >&2
    cat "$LOGF" >&2
    exit 1
fi

i=0
while [ "$i" -lt "$N" ]; do
    i=$((i + 1))
    echo "ping_$i" >&3
done

# Keep reading for the rest of WINDOW_S so we get the AFTER heartbeat(s).
sleep $((WINDOW_S - 12))
kill "$READER_PID" 2>/dev/null
wait "$READER_PID" 2>/dev/null
exec 3>&-

RX_AFTER=$(awk '/^\[FRT\] hb / {
    for (i=1;i<=NF;i++) if (substr($i,1,3)=="rx=") { sub("rx=","",$i); v=$i }
} END { if (v=="") { print "MISSING" } else { print v } }' "$LOGF")

if [ "$RX_AFTER" = "MISSING" ]; then
    echo "FAIL: no heartbeat captured after pings" >&2
    cat "$LOGF" >&2
    exit 1
fi

DELTA=$(( RX_AFTER - RX_BEFORE ))
echo "rx_before=$RX_BEFORE rx_after=$RX_AFTER delta=$DELTA expected=$N"
echo "--- heartbeat log ($LOGF) ---"
grep -E '^\[FRT\] hb ' "$LOGF" || true
echo "--- end ---"

if [ "$DELTA" -eq "$N" ]; then
    echo "PASS"
    exit 0
fi

echo "FAIL: rx delta $DELTA != expected $N" >&2
exit 1
