#!/usr/bin/env python3
# Minimal DNS server for tests: answers TXT queries for `_dmarc.<domain>` with a DMARC record
# requesting reports at `rua@<domain>`, and everything else with NXDOMAIN. Never leaves the container.
import socket
import struct

sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
sock.bind(('127.0.0.1', 53))

while True:
    query, addr = sock.recvfrom(512)
    pos = 12
    labels = []
    while query[pos] != 0:
        labels.append(query[pos + 1:pos + 1 + query[pos]].decode())
        pos += query[pos] + 1
    qname = '.'.join(labels)
    qtype = struct.unpack('!H', query[pos + 1:pos + 3])[0]
    question = query[12:pos + 5]

    if qtype == 16 and labels[0] == '_dmarc':
        txt = f'v=DMARC1; p=none; rua=mailto:rua@{qname[len("_dmarc."):]}'.encode()
        answer = b'\xc0\x0c' + struct.pack('!HHIH', 16, 1, 60, len(txt) + 1) + bytes([len(txt)]) + txt
        header = query[:2] + struct.pack('!HHHHH', 0x8180, 1, 1, 0, 0)
    else:
        answer = b''
        header = query[:2] + struct.pack('!HHHHH', 0x8183, 1, 0, 0, 0)
    sock.sendto(header + question + answer, addr)
