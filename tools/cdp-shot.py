"""Screenshot an element in a Steam CEF page over the debug port, optionally
with :hover forced on it. No window, no input.

Usage: python cdp-shot.py <title-substring> <css-selector> <out.png> [hover] [scale]
"""
import base64
import json
import os
import sys
import urllib.request

import websocket

PORT = int(os.environ.get("STEAM_CDP_PORT", "8080"))


class Cdp:
    def __init__(self, url):
        self.ws = websocket.create_connection(url, timeout=20, suppress_origin=True)
        self.n = 0

    def call(self, method, **params):
        self.n += 1
        self.ws.send(json.dumps({"id": self.n, "method": method, "params": params}))
        while True:
            msg = json.loads(self.ws.recv())
            if msg.get("id") == self.n:
                if "error" in msg:
                    raise RuntimeError(f"{method}: {msg['error']}")
                return msg.get("result", {})


def main() -> int:
    title, selector, out = sys.argv[1], sys.argv[2], sys.argv[3]
    hover = len(sys.argv) > 4 and sys.argv[4] == "hover"
    scale = float(sys.argv[5]) if len(sys.argv) > 5 else 1.0
    targets = json.load(urllib.request.urlopen(f"http://127.0.0.1:{PORT}/json", timeout=5))
    target = next(t for t in targets if title.lower() in t["title"].lower())
    cdp = Cdp(target["webSocketDebuggerUrl"])
    try:
        cdp.call("DOM.enable")
        cdp.call("CSS.enable")
        root = cdp.call("DOM.getDocument", depth=0)["root"]["nodeId"]
        node = cdp.call("DOM.querySelector", nodeId=root, selector=selector)["nodeId"]
        if not node:
            print("no element for", selector)
            return 2
        cdp.call("CSS.forcePseudoState", nodeId=node, forcedPseudoClasses=["hover"] if hover else [])
        box = cdp.call("DOM.getBoxModel", nodeId=node)["model"]["border"]
        xs, ys = box[0::2], box[1::2]
        pad = 6
        clip = {"x": min(xs) - pad, "y": min(ys) - pad, "width": max(xs) - min(xs) + 2 * pad,
                "height": max(ys) - min(ys) + 2 * pad, "scale": scale}
        cdp.call("Runtime.evaluate", expression="new Promise(r=>setTimeout(r,400))", awaitPromise=True)
        data = cdp.call("Page.captureScreenshot", format="png", clip=clip, captureBeyondViewport=False)["data"]
        cdp.call("CSS.forcePseudoState", nodeId=node, forcedPseudoClasses=[])
    finally:
        cdp.ws.close()
    with open(out, "wb") as f:
        f.write(base64.b64decode(data))
    print(out)
    return 0


if __name__ == "__main__":
    sys.exit(main())
