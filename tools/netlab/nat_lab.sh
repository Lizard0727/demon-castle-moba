#!/usr/bin/env bash
# NAT lab: emulates two home networks behind real Linux NAT routers (network namespaces + iptables) and runs the
# room-code ladder between them, with the relay / signaling / STUN servers on a fake "internet".
# Needs root, iproute2, iptables, node >= 18 and the Godot binary. Usage:
#   sudo tools/netlab/nat_lab.sh [GODOT_BIN] [matrix|one HOST_NAT CLIENT_NAT [lab|lab_norelay]]
# NAT kinds:  cone   = MASQUERADE (Linux: endpoint-independent mapping, port preserving; port-restricted filtering)
#             sym    = MASQUERADE --random-fully (new random port per destination = symmetric NAT, like many CGNATs)
#             udpblk = cone + all forwarded UDP dropped (UDP-blocking firewall / some corporate & campus networks)
#             lossy  = cone + 5 % random UDP loss on the internet link (iptables statistic; tc netem unavailable here)
# Topology:  [hh 192.168.1.10] -- rh (NAT, wan 10.10.1.2) --\
#                                                            inet (10.99.0.1: relay, STUN x2, signaling)
#            [cc 192.168.2.10] -- rc (NAT, wan 10.10.2.2) --/
set -u
GODOT=${1:-/tmp/godot-bin/Godot_v4.7.2-stable_linux.x86_64}
MODE=${2:-matrix}
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
DIR=/tmp/net_relay_test
SRV=10.99.0.1   # one service address on inet's loopback: a 0.0.0.0-bound UDP server on a multi-homed box would
                # otherwise answer from the interface address, which a port-restricted NAT drops
WS=9000; STUN=3478; STUN2=3479; RELAY=8787
NS="inet rh rc hh cc"

cleanup() {
  for n in $NS; do ip netns pids $n 2>/dev/null | xargs -r kill 2>/dev/null; done
  sleep 0.3
  for n in $NS; do ip netns del $n 2>/dev/null; done
}

LINKN=0
link() {  # link NS_A IF_A NS_B IF_B  (temp names: the root namespace may already own eth0 / lan)
  LINKN=$((LINKN + 1)); local ta=nlA$LINKN tb=nlB$LINKN
  ip link add $ta type veth peer name $tb
  ip link set $ta netns $1; ip link set $tb netns $3
  ip -n $1 link set $ta name $2; ip -n $3 link set $tb name $4
  ip -n $1 link set $2 up; ip -n $3 link set $4 up
}

setup() {  # setup HOST_NAT CLIENT_NAT
  cleanup
  for n in $NS; do ip netns add $n; ip -n $n link set lo up; done
  link inet i_h rh wan; link inet i_c rc wan
  link rh lan hh eth0; link rc lan cc eth0
  ip -n inet addr add 10.10.1.1/24 dev i_h; ip -n inet addr add 10.10.2.1/24 dev i_c
  ip -n rh addr add 10.10.1.2/24 dev wan; ip -n rh addr add 192.168.1.1/24 dev lan; ip -n rh route add default via 10.10.1.1
  ip -n rc addr add 10.10.2.2/24 dev wan; ip -n rc addr add 192.168.2.1/24 dev lan; ip -n rc route add default via 10.10.2.1
  ip -n hh addr add 192.168.1.10/24 dev eth0; ip -n hh route add default via 192.168.1.1
  ip -n cc addr add 192.168.2.10/24 dev eth0; ip -n cc route add default via 192.168.2.1
  ip -n inet addr add $SRV/32 dev lo
  ip -n inet route change 10.10.1.0/24 dev i_h src $SRV; ip -n inet route change 10.10.2.0/24 dev i_c src $SRV
  for n in inet rh rc; do ip netns exec $n sysctl -qw net.ipv4.ip_forward=1; done
  nat rh $1; nat rc $2
}

nat() {  # nat ROUTER KIND
  local r=$1 k=$2
  ip netns exec $r iptables -P FORWARD DROP
  # like real routers: unsolicited packets to the WAN address are dropped in INPUT, so no conntrack entry is confirmed
  # (otherwise an early punch creates a local entry that clashes with the later outgoing mapping and MASQUERADE re-maps the port)
  ip netns exec $r iptables -A INPUT -i wan -m conntrack --ctstate NEW -j DROP
  ip netns exec $r iptables -A FORWARD -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT
  ip netns exec $r iptables -A FORWARD -i lan -j ACCEPT
  if [ "$k" = sym ]; then
    ip netns exec $r iptables -t nat -A POSTROUTING -o wan -j MASQUERADE --random-fully
  else
    ip netns exec $r iptables -t nat -A POSTROUTING -o wan -j MASQUERADE
  fi
  if [ "$k" = udpblk ]; then ip netns exec $r iptables -I FORWARD -p udp -j DROP; fi
  if [ "$k" = lossy ]; then ip netns exec inet iptables -I FORWARD -p udp -m statistic --mode random --probability 0.05 -j DROP; fi
}

run_case() {  # run_case HOST_NAT CLIENT_NAT SCENARIO -> prints one result line
  setup $1 $2
  rm -rf $DIR; mkdir -p $DIR
  ip netns exec inet node "$ROOT/tools/relay/server.js" --port=$RELAY --host=0.0.0.0 --stun=$STUN2 --quiet >/dev/null 2>&1 &
  ip netns exec inet "$GODOT" --headless --path "$ROOT" --script res://tools/dev_signaling_server.gd -- --ws=$WS --stun=$STUN --bind=0.0.0.0 >$DIR/stub.log 2>&1 &
  sleep 1.5
  local common="--script res://tests/integration/net_relay_test.gd -- --ws=$WS --stun=$STUN --stun2=$STUN2 --relay=$RELAY --srv=$SRV"
  ip netns exec hh "$GODOT" --headless --path "$ROOT" --log-file $DIR/host.log $common --role=host --scenario=lab >/dev/null 2>&1 &
  for i in $(seq 1 100); do [ -f $DIR/code ] && break; sleep 0.2; done
  local t0=$(date +%s.%N)
  timeout ${LAB_TIMEOUT:-30} ip netns exec cc "$GODOT" --headless --path "$ROOT" --log-file $DIR/client.log $common --role=client --scenario=$3 >/dev/null 2>&1
  touch $DIR/stop; sleep 1
  local m; m=$(cat $DIR/client_$3.method 2>/dev/null || echo "no result")
  printf "%-7s %-7s %-12s %s\n" "$1" "$2" "$3" "$m"
  mkdir -p /tmp/netlab_results; cp $DIR/client_$3.diag /tmp/netlab_results/$1_$2_$3.diag 2>/dev/null
  cleanup
}

trap cleanup EXIT
if [ "$MODE" = one ]; then
  run_case "$3" "$4" "${5:-lab}"
else
  echo "host    client  scenario     method|seconds|client NAT|failure"
  for pair in "cone cone" "cone sym" "sym cone" "sym sym" "cone udpblk" "lossy lossy"; do
    for sc in lab_norelay lab; do run_case $pair $sc; done
  done
fi
