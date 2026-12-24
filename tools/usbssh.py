#!/usr/bin/env python3
"""SSH ProxyCommand: connect stdio to a TCP port on the USB-attached iPad via usbmuxd."""
import os, plistlib, select, socket, struct, sys

port = int(sys.argv[1]) if len(sys.argv) > 1 else 22


def request(sock, message):
    body = plistlib.dumps({"ClientVersionString": "usbssh", "ProgName": "usbssh", **message})
    sock.sendall(struct.pack("<IIII", 16 + len(body), 1, 8, 1) + body)
    size = struct.unpack("<IIII", read(sock, 16))[0]
    return plistlib.loads(read(sock, size - 16))


def read(sock, count):
    data = b""
    while len(data) < count:
        chunk = sock.recv(count - len(data))
        if not chunk:
            sys.exit("usbmuxd closed the connection")
        data += chunk
    return data


sock = socket.socket(socket.AF_UNIX)
sock.connect("/var/run/usbmuxd")
devices = [d for d in request(sock, {"MessageType": "ListDevices"})["DeviceList"]
           if d["Properties"].get("ConnectionType") == "USB"]
if not devices:
    sys.exit("No iPad found over USB")
result = request(sock, {"MessageType": "Connect", "DeviceID": devices[0]["DeviceID"],
                        "PortNumber": socket.htons(port)})
if result.get("Number") != 0:
    sys.exit(f"Could not reach port {port} on the iPad (usbmuxd error {result.get('Number')})")

while True:
    for ready in select.select([sock, 0], [], [])[0]:
        data = sock.recv(65536) if ready is sock else os.read(0, 65536)
        if not data:
            sys.exit(0)
        if ready is sock:
            view = memoryview(data)
            while view:
                view = view[os.write(1, view):]
        else:
            sock.sendall(data)
