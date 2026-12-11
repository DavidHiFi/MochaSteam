"""Evaluate JavaScript in a Steam CEF page over the debug port, with no window.

Usage: python cdp-eval.py <title-substring> <js-file-or-expression>
"""
import json
import os
import sys
import urllib.request

import websocket

PORT = int(os.environ.get("STEAM_CDP_PORT", "8080"))


def main() -> int:
    title, src = sys.argv[1], sys.argv[2]
    expr = open(src, encoding="utf-8").read() if os.path.isfile(src) else src
    targets = json.load(urllib.request.urlopen(f"http://127.0.0.1:{PORT}/json", timeout=5))
    target = next((t for t in targets if title.lower() in t["title"].lower()), None)
    if not target:
        print("no target matching", title)
        return 2
    ws = websocket.create_connection(target["webSocketDebuggerUrl"], timeout=20, suppress_origin=True)
    try:
        ws.send(json.dumps({"id": 1, "method": "Runtime.evaluate",
                            "params": {"expression": expr, "awaitPromise": True, "returnByValue": True}}))
        while True:
            msg = json.loads(ws.recv())
            if msg.get("id") == 1:
                break
    finally:
        ws.close()
    result = msg.get("result", {})
    if "exceptionDetails" in result:
        print("EXCEPTION:", json.dumps(result["exceptionDetails"])[:2000])
        return 1
    value = result.get("result", {}).get("value")
    print(value if isinstance(value, str) else json.dumps(value, indent=1))
    return 0


if __name__ == "__main__":
    sys.exit(main())
