tap=$1

ip link del "$tap" 2>/dev/null || true
