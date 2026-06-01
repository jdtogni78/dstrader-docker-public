#!/usr/bin/env python3
"""
Wake-on-LAN utility - sends magic packets to wake sleeping machines.

Usage:
    wakeonlan.py MAC_ADDRESS [BROADCAST_IP]
    wakeonlan.py AA:BB:CC:DD:EE:FF
    wakeonlan.py AA:BB:CC:DD:EE:FF 192.168.1.255
"""

import socket
import sys


def send_magic_packet(mac_address: str, broadcast: str = "255.255.255.255", port: int = 9) -> None:
    """Send a Wake-on-LAN magic packet to the specified MAC address."""
    # Normalize MAC address (accept : or - as separators)
    mac = mac_address.replace(":", "").replace("-", "")

    if len(mac) != 12:
        raise ValueError(f"Invalid MAC address: {mac_address}")

    try:
        mac_bytes = bytes.fromhex(mac)
    except ValueError:
        raise ValueError(f"Invalid MAC address: {mac_address}")

    # Magic packet: 6 bytes of 0xFF followed by MAC address repeated 16 times
    magic = b'\xff' * 6 + mac_bytes * 16

    # Send via UDP broadcast
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    sock.setsockopt(socket.SOL_SOCKET, socket.SO_BROADCAST, 1)
    sock.sendto(magic, (broadcast, port))
    sock.close()

    print(f"Magic packet sent to {mac_address} via {broadcast}:{port}")


def main():
    if len(sys.argv) < 2:
        print(__doc__)
        sys.exit(1)

    mac = sys.argv[1]
    broadcast = sys.argv[2] if len(sys.argv) > 2 else "255.255.255.255"

    try:
        send_magic_packet(mac, broadcast)
    except ValueError as e:
        print(f"Error: {e}", file=sys.stderr)
        sys.exit(1)


if __name__ == "__main__":
    main()
