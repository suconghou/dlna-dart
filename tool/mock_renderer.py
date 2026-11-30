#!/usr/bin/env python3
"""Minimal UPnP MediaRenderer that answers M-SEARCH but does not advertise."""

from __future__ import annotations

import argparse
import http.server
import socket
import struct
import sys
import threading
from typing import Tuple

DEVICE_XML = """<?xml version="1.0"?>
<root xmlns="urn:schemas-upnp-org:device-1-0">
  <device>
    <deviceType>urn:schemas-upnp-org:device:MediaRenderer:1</deviceType>
    <friendlyName>Netns Test Speaker</friendlyName>
    <UDN>uuid:netns-test-speaker</UDN>
    <serviceList>
      <service>
        <serviceType>urn:schemas-upnp-org:service:AVTransport:1</serviceType>
        <serviceId>urn:upnp-org:serviceId:AVTransport</serviceId>
        <controlURL>/ctl/AVTransport</controlURL>
      </service>
    </serviceList>
  </device>
</root>
"""

SSDP_GROUP = "239.255.255.250"
SSDP_PORT = 1900


def ssdp_response(location: str, st: str) -> bytes:
    return (
        "HTTP/1.1 200 OK\r\n"
        "CACHE-CONTROL: max-age=1800\r\n"
        "EXT:\r\n"
        f"LOCATION: {location}\r\n"
        "SERVER: Linux/1.0 UPnP/1.0 mock-renderer/1.0\r\n"
        f"ST: {st}\r\n"
        "USN: uuid:netns-test-speaker::urn:schemas-upnp-org:device:MediaRenderer:1\r\n"
        "\r\n"
    ).encode("utf-8")


def parse_st(message: str) -> str:
    for line in message.splitlines():
        if line.upper().startswith("ST:"):
            return line.split(":", 1)[1].strip()
    return "urn:schemas-upnp-org:device:MediaRenderer:1"


def serve_http(addr: str, port: int) -> http.server.HTTPServer:
    class Handler(http.server.BaseHTTPRequestHandler):
        def log_message(self, fmt: str, *args) -> None:  # noqa: A003
            sys.stderr.write("http " + (fmt % args) + "\n")

        def do_GET(self) -> None:  # noqa: N802
            body = DEVICE_XML.encode("utf-8")
            self.send_response(200)
            self.send_header("Content-Type", "text/xml; charset=utf-8")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def do_POST(self) -> None:  # noqa: N802
            length = int(self.headers.get("Content-Length", "0"))
            self.rfile.read(length)
            body = b"<s:Envelope></s:Envelope>"
            self.send_response(200)
            self.send_header("Content-Type", "text/xml; charset=utf-8")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

    httpd = http.server.HTTPServer((addr, port), Handler)
    thread = threading.Thread(target=httpd.serve_forever, daemon=True)
    thread.start()
    return httpd


def run_ssdp(bind_addr: str, location: str) -> None:
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM, socket.IPPROTO_UDP)
    sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    if hasattr(socket, "SO_REUSEPORT"):
        try:
            sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEPORT, 1)
        except OSError:
            pass
    sock.bind(("0.0.0.0", SSDP_PORT))
    mreq = struct.pack("4s4s", socket.inet_aton(SSDP_GROUP), socket.inet_aton(bind_addr))
    sock.setsockopt(socket.IPPROTO_IP, socket.IP_ADD_MEMBERSHIP, mreq)
    sys.stderr.write(f"ssdp listening on {bind_addr}:{SSDP_PORT}, location={location}\n")
    while True:
        data, addr = sock.recvfrom(65535)
        text = data.decode("utf-8", "replace")
        first = text.splitlines()[0] if text else ""
        sys.stderr.write(f"ssdp from {addr[0]}:{addr[1]} {first}\n")
        if not text.startswith("M-SEARCH"):
            continue
        st = parse_st(text)
        sock.sendto(ssdp_response(location, st), addr)


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--addr", required=True)
    parser.add_argument("--port", type=int, default=8000)
    args = parser.parse_args()
    location = f"http://{args.addr}:{args.port}/description.xml"
    serve_http(args.addr, args.port)
    run_ssdp(args.addr, location)


if __name__ == "__main__":
    try:
        main()
    except KeyboardInterrupt:
        pass
