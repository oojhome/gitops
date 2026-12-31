tap=$1
user=$2

ip link del "$tap" 2>/dev/null || true
ip tuntap add dev "$tap" mode tap user "$user"
ip link set "$tap" up
