"""Read-only SA-MP information queries. A timeout does not prove a server is offline.

Protocol: https://open.mp/docs/tutorials/QueryMechanism
Usage: python probe_servers.py [--output server-status.json]
Only the six user-provided UDP endpoints are queried; no RCON or login requests.
"""
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timezone
from pathlib import Path
import argparse
import ipaddress
import json
import socket
import struct
import time

SERVERS = [
    (1, 'Северная', '80.66.71.10', 5125),
    (2, 'Центральная', '80.66.71.13', 5125),
    (3, 'Южная', '80.66.71.14', 5125),
    (4, 'Восточная', '80.66.71.40', 5125),
    (5, 'Западная', '80.66.71.41', 5125),
    (6, 'Измайловская', '80.66.71.42', 5125),
]


def header(host, port):
    if not 1 <= port <= 65535:
        raise ValueError('Invalid port')
    return b'SAMP' + ipaddress.IPv4Address(host).packed + struct.pack('<H', port) + b'i'


def parse_info(packet, expected_header):
    if len(packet) < 16 or packet[:11] != expected_header:
        raise ValueError('Invalid SA-MP response header')
    password, players, maximum = struct.unpack_from('<BHH', packet, 11)
    cursor = 16
    fields = {}
    for field in ('hostname', 'gamemode', 'language'):
        if cursor + 4 > len(packet):
            raise ValueError('Truncated string length')
        length, = struct.unpack_from('<I', packet, cursor)
        cursor += 4
        if length > 4096 or cursor + length > len(packet):
            raise ValueError('Invalid string length')
        raw = packet[cursor:cursor + length]
        try:
            fields[field] = raw.decode('utf-8')
        except UnicodeDecodeError:
            fields[field] = raw.decode('cp1251', errors='replace')
        cursor += length
    return dict(password=bool(password), players=players, max_players=maximum, **fields)


def probe(server, timeout=3.0, attempts=2):
    number, name, host, port = server
    result = dict(id=number, name=name, host=host, port=port)
    request = header(host, port)
    errors = []
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as sock:
        sock.settimeout(timeout)
        for _ in range(attempts):
            started = time.monotonic()
            try:
                sock.sendto(request, (host, port))
                packet, peer = sock.recvfrom(8192)
                if peer != (host, port):
                    raise ValueError('Unexpected response sender')
                info = parse_info(packet, request)
                return dict(result, status='responding', latency_ms=round((time.monotonic() - started) * 1000, 1), **info)
            except (OSError, ValueError) as exc:
                errors.append(f'{type(exc).__name__}: {exc}')
    return dict(result, status='unconfirmed', errors=errors)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--output', default='server-status.json')
    args = parser.parse_args()
    with ThreadPoolExecutor(max_workers=6) as pool:
        results = list(pool.map(probe, SERVERS))
    report = dict(checked_at_utc=datetime.now(timezone.utc).isoformat(),
                  note='UDP query result only; this does not test game login or client compatibility.',
                  servers=results)
    Path(args.output).write_text(json.dumps(report, ensure_ascii=False, indent=2), encoding='utf-8')
    for result in results:
        print(f"{result['id']:02d} {result['host']}:{result['port']} {result['status']}")


if __name__ == '__main__':
    main()
