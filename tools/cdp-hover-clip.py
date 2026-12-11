"""Record a short hover in/out clip of one element through CDP screencast
frames (forced :hover, no real input). Writes numbered PNG frames.

Usage: python cdp-hover-clip.py <title-substring> <css-selector> <out-dir>
"""
import base64
import json
import os
import sys
import time
import urllib.request

import websocket

PORT = int(os.environ.get("STEAM_CDP_PORT", "8080"))


def main() -> int:
    title, selector, out = sys.argv[1:4]
    os.makedirs(out, exist_ok=True)
    targets = json.load(urllib.request.urlopen(f"http://127.0.0.1:{PORT}/json", timeout=5))
    target = next(t for t in targets if title.lower() in t["title"].lower())
    ws = websocket.create_connection(target["webSocketDebuggerUrl"], timeout=20, suppress_origin=True)
    n = [0]

    def call(method, **params):
        n[0] += 1
        ws.send(json.dumps({"id": n[0], "method": method, "params": params}))
        while True:
            msg = json.loads(ws.recv())
            if msg.get("id") == n[0]:
                return msg.get("result", {})

    call("DOM.enable")
    call("CSS.enable")
    root = call("DOM.getDocument", depth=0)["root"]["nodeId"]
    node = call("DOM.querySelector", nodeId=root, selector=selector)["nodeId"]
    box = call("DOM.getBoxModel", nodeId=node)["model"]["border"]
    xs, ys = box[0::2], box[1::2]
    clip = {"x": min(xs) - 6, "y": min(ys) - 6, "width": max(xs) - min(xs) + 12,
            "height": max(ys) - min(ys) + 12, "scale": 1}
    frame = 0
    plan = [([], 0.4), (["hover"], 0.9), ([], 0.8)]
    for state, secs in plan:
        call("CSS.forcePseudoState", nodeId=node, forcedPseudoClasses=state)
        end = time.time() + secs
        while time.time() < end:
            data = call("Page.captureScreenshot", format="png", clip=clip)["data"]
            with open(os.path.join(out, f"f{frame:04d}.png"), "wb") as f:
                f.write(base64.b64decode(data))
            frame += 1
    call("CSS.forcePseudoState", nodeId=node, forcedPseudoClasses=[])
    ws.close()
    print(frame, "frames")
    return 0


if __name__ == "__main__":
    sys.exit(main())
