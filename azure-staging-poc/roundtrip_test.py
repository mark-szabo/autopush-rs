#!/usr/bin/env python3
"""End-to-end push round-trip check for the autopush-rs POC.

Speaks the autopush WebSocket protocol directly (no poetry / repo test deps):
  1. open WS to autoconnect, `hello` (webpush), `register` a channel
  2. POST a message to the returned push endpoint (autoendpoint)
  3. confirm the message is delivered back over the WS, ack it

Usage:
  roundtrip_test.py [--ws ws://localhost:8080] [--expect-endpoint-host HOST]
Exit code 0 on success, non-zero on any failure.
"""
import argparse
import asyncio
import base64
import json
import sys
import uuid
from urllib.parse import urlparse

import httpx
import websockets

BODY = b"hello-from-poc-roundtrip"


def b64url_nopad(b: bytes) -> str:
    return base64.urlsafe_b64encode(b).rstrip(b"=").decode()


async def recv_until(ws, want_type, timeout=10):
    """Read frames until one with messageType == want_type (skip pings/others)."""
    while True:
        raw = await asyncio.wait_for(ws.recv(), timeout)
        msg = json.loads(raw)
        if msg.get("messageType") == want_type:
            return msg
        print(f"   (skipping frame: {msg.get('messageType')})")


async def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--ws", default="ws://localhost:8080")
    ap.add_argument("--expect-endpoint-host", default=None,
                    help="assert the returned push endpoint uses this host")
    args = ap.parse_args()

    chid = str(uuid.uuid4())
    print(f"1. connecting WS {args.ws}")
    async with websockets.connect(args.ws, open_timeout=10) as ws:
        await ws.send(json.dumps({"messageType": "hello", "use_webpush": True}))
        hello = await recv_until(ws, "hello")
        assert hello.get("status") == 200, f"hello failed: {hello}"
        print(f"   hello OK  uaid={hello['uaid']}")

        await ws.send(json.dumps({"messageType": "register", "channelID": chid}))
        reg = await recv_until(ws, "register")
        assert reg.get("status") == 200, f"register failed: {reg}"
        endpoint = reg["pushEndpoint"]
        print(f"2. registered channel; pushEndpoint = {endpoint}")

        host = urlparse(endpoint).hostname
        if args.expect_endpoint_host:
            assert host == args.expect_endpoint_host, (
                f"endpoint host {host!r} != expected {args.expect_endpoint_host!r}")
            print(f"   endpoint host matches expected: {host}")

        # POST a webpush message to the endpoint (server just relays the body).
        headers = {
            "TTL": "60",
            "Content-Type": "application/octet-stream",
            "Content-Encoding": "aesgcm",
            "Encryption": "salt=DGv6ra1nlYgDztZBKLOdEg",
            "Crypto-Key": 'keyid="a1"; dh="JcqK-OLkJZlJ3sJJWstJCA"',
        }
        print("3. POSTing message to endpoint")
        async with httpx.AsyncClient() as c:
            resp = await c.post(endpoint, content=BODY, headers=headers, timeout=30)
        assert resp.status_code == 201, f"POST got {resp.status_code}: {resp.text}"
        print(f"   POST accepted (201); Location={resp.headers.get('Location')}")

        print("4. waiting for delivery over WS")
        notif = await recv_until(ws, "notification")
        got = base64.urlsafe_b64decode(notif["data"] + "==")
        assert got == BODY, f"payload mismatch: {got!r} != {BODY!r}"
        print(f"   delivered! channelID={notif['channelID']} data={got!r}")

        await ws.send(json.dumps({"messageType": "ack",
                                  "updates": [{"channelID": notif["channelID"],
                                               "version": notif["version"]}]}))
        print("5. acked. ROUND-TRIP OK ✅")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(asyncio.run(main()))
    except Exception as e:
        print(f"ROUND-TRIP FAILED ❌: {type(e).__name__}: {e}")
        sys.exit(1)
