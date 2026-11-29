#!/usr/bin/env python3
"""
E5 Benchmark — Chrome CDP Tracing (UpdateLayoutTree / RecalcStyle / ParseAuthorStyleSheet / ParseHTML / Layout)
and Renderer Process Memory (RSS + macOS footprint) with JavaScript DISABLED.

Zero external Python dependencies (stdlib RFC6455 WebSocket client + http.server).
"""

import base64
import hashlib
import http.server
import json
import os
import re
import socket
import socketserver
import struct
import subprocess
import tempfile
import threading
import time
import urllib.request

CHROME = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"


class SimpleWS:
    """Minimal RFC6455 client for local Chrome DevTools Protocol."""

    def __init__(self, ws_url):
        m = re.match(r"ws://([^:/]+):(\d+)(/.*)", ws_url)
        host, port, path = m.group(1), int(m.group(2)), m.group(3)
        self.sock = socket.create_connection((host, port), timeout=60)
        key = base64.b64encode(os.urandom(16)).decode()
        req = (
            f"GET {path} HTTP/1.1\r\n"
            f"Host: {host}:{port}\r\n"
            f"Upgrade: websocket\r\n"
            f"Connection: Upgrade\r\n"
            f"Sec-WebSocket-Key: {key}\r\n"
            f"Sec-WebSocket-Version: 13\r\n\r\n"
        )
        self.sock.sendall(req.encode())
        buf = b""
        while b"\r\n\r\n" not in buf:
            chunk = self.sock.recv(4096)
            if not chunk:
                raise RuntimeError("WS handshake closed")
            buf += chunk
        self.buf = buf.split(b"\r\n\r\n", 1)[1]
        self.next_id = 1

    def _recv_exact(self, n):
        while len(self.buf) < n:
            chunk = self.sock.recv(65536)
            if not chunk:
                raise RuntimeError("WS EOF")
            self.buf += chunk
        out = self.buf[:n]
        self.buf = self.buf[n:]
        return out

    def send_text(self, text):
        payload = text.encode("utf-8")
        mask = os.urandom(4)
        header = bytearray([0x81])
        n = len(payload)
        if n < 126:
            header.append(0x80 | n)
        elif n < 65536:
            header.append(0x80 | 126)
            header.extend(struct.pack("!H", n))
        else:
            header.append(0x80 | 127)
            header.extend(struct.pack("!Q", n))
        header.extend(mask)
        masked = bytes(b ^ mask[i & 3] for i, b in enumerate(payload))
        self.sock.sendall(bytes(header) + masked)

    def recv_msg(self):
        chunks = []
        while True:
            b1, b2 = self._recv_exact(2)
            fin = (b1 & 0x80) != 0
            opcode = b1 & 0x0F
            masked = (b2 & 0x80) != 0
            length = b2 & 0x7F
            if length == 126:
                length = struct.unpack("!H", self._recv_exact(2))[0]
            elif length == 127:
                length = struct.unpack("!Q", self._recv_exact(8))[0]
            mask = self._recv_exact(4) if masked else None
            data = self._recv_exact(length)
            if mask:
                data = bytes(b ^ mask[i & 3] for i, b in enumerate(data))
            if opcode == 8:
                return None
            if opcode == 9:  # ping -> pong
                continue
            chunks.append(data)
            if fin:
                return b"".join(chunks).decode("utf-8", errors="replace")

    def call(self, method, params=None, on_event=None):
        cid = self.next_id
        self.next_id += 1
        msg = {"id": cid, "method": method}
        if params is not None:
            msg["params"] = params
        self.send_text(json.dumps(msg))
        while True:
            raw = self.recv_msg()
            if raw is None:
                raise RuntimeError("WS closed waiting for response")
            obj = json.loads(raw)
            if obj.get("id") == cid:
                if "error" in obj:
                    raise RuntimeError(f"CDP error on {method}: {obj['error']}")
                return obj.get("result", {})
            elif on_event and "method" in obj:
                on_event(obj)

    def close(self):
        try:
            self.sock.close()
        except Exception:
            pass


def prepare_html_and_css(html_path, css_paths):
    raw_html = open(html_path, "r", encoding="utf-8", errors="replace").read()
    clean = re.sub(r"<script\b[^>]*>.*?</script>", "", raw_html, flags=re.I | re.S)
    clean = re.sub(r"<link\b[^>]*stylesheet[^>]*>", "", clean, flags=re.I)
    css_tags = "".join(f'<link rel="stylesheet" href="/css/{i}.css">' for i in range(len(css_paths)))
    if re.search(r"</head>", clean, re.I):
        clean = re.sub(r"</head>", lambda _: css_tags + "</head>", clean, count=1, flags=re.I)
    else:
        clean = css_tags + clean
    css_bytes = [open(p, "rb").read() for p in css_paths]
    return clean.encode("utf-8"), css_bytes


def get_renderer_memory(chrome_pid):
    """Find Chrome renderer child process(es) and measure RSS + macOS phys_footprint."""
    out = subprocess.check_output(["ps", "-axo", "pid,ppid,rss,args"], text=True)
    renderers = []
    for line in out.splitlines()[1:]:
        parts = line.strip().split(None, 3)
        if len(parts) < 4:
            continue
        pid, ppid, rss_kb, args = int(parts[0]), int(parts[1]), int(parts[2]), parts[3]
        if ppid == chrome_pid and "--type=renderer" in args:
            renderers.append((pid, rss_kb))
    if not renderers:
        return 0, 0, 0
    # Pick the largest renderer (main page renderer)
    renderers.sort(key=lambda x: x[1], reverse=True)
    rpid, rss_kb = renderers[0]
    fp_bytes = 0
    try:
        fp_out = subprocess.check_output(["footprint", "-p", str(rpid)], text=True, stderr=subprocess.DEVNULL, timeout=15)
        m = re.search(r"phys_footprint:\s*([\d.]+)\s*(B|KB|KiB|MB|MiB|GB|GiB)", fp_out)
        if m:
            val = float(m.group(1))
            unit = m.group(2)
            mult = {"B": 1, "KB": 1024, "KiB": 1024, "MB": 1024**2, "MiB": 1024**2, "GB": 1024**3, "GiB": 1024**3}[unit]
            fp_bytes = int(val * mult)
    except Exception:
        pass
    return rpid, rss_kb * 1024, fp_bytes


def run_single(name, html_path, css_paths, runs=3):
    html_bytes, css_bytes = prepare_html_and_css(html_path, css_paths)

    class Handler(http.server.BaseHTTPRequestHandler):
        def log_message(self, fmt, *args):
            pass

        def do_GET(self):
            if self.path == "/page.html":
                self.send_response(200)
                self.send_header("Content-Type", "text/html; charset=utf-8")
                self.send_header("Content-Length", str(len(html_bytes)))
                self.end_headers()
                self.wfile.write(html_bytes)
            elif self.path.startswith("/css/"):
                idx = int(self.path.split("/")[-1].split(".")[0])
                data = css_bytes[idx]
                self.send_response(200)
                self.send_header("Content-Type", "text/css; charset=utf-8")
                self.send_header("Content-Length", str(len(data)))
                self.end_headers()
                self.wfile.write(data)
            else:
                self.send_response(404)
                self.end_headers()

    httpd = socketserver.ThreadingTCPServer(("127.0.0.1", 0), Handler)
    port = httpd.server_address[1]
    t = threading.Thread(target=httpd.serve_forever, daemon=True)
    t.start()

    run_results = []
    for run_idx in range(runs):
        with tempfile.TemporaryDirectory() as ud:
            # Pick a free port for CDP
            s = socket.socket()
            s.bind(("127.0.0.1", 0))
            cdp_port = s.getsockname()[1]
            s.close()

            proc = subprocess.Popen(
                [
                    CHROME,
                    "--headless=new",
                    "--disable-gpu",
                    "--no-sandbox",
                    f"--remote-debugging-port={cdp_port}",
                    "--blink-settings=preferredColorScheme=1",
                    "--window-size=1280,800",
                    f"--user-data-dir={ud}",
                    "about:blank",
                ],
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
            )
            try:
                # Wait for CDP /json/list
                ws_url = None
                for _ in range(100):
                    try:
                        with urllib.request.urlopen(f"http://127.0.0.1:{cdp_port}/json/list", timeout=1) as resp:
                            targets = json.loads(resp.read().decode())
                            for tg in targets:
                                if tg.get("type") == "page" and "webSocketDebuggerUrl" in tg:
                                    ws_url = tg["webSocketDebuggerUrl"]
                                    break
                        if ws_url:
                            break
                    except Exception:
                        time.sleep(0.05)
                if not ws_url:
                    raise RuntimeError("CDP did not come up")

                ws = SimpleWS(ws_url)
                ws.call("Page.enable")
                ws.call("Emulation.setScriptExecutionDisabled", {"value": True})

                events = []
                loaded = [False]
                trace_done = [False]

                def on_ev(obj):
                    m = obj.get("method")
                    if m == "Page.loadEventFired":
                        loaded[0] = True
                    elif m == "Tracing.dataCollected":
                        events.extend(obj.get("params", {}).get("value", []))
                    elif m == "Tracing.tracingComplete":
                        trace_done[0] = True

                ws.call(
                    "Tracing.start",
                    {
                        "categories": "blink,blink.style,devtools.timeline,disabled-by-default-devtools.timeline",
                        "transferMode": "ReportEvents",
                    },
                    on_event=on_ev,
                )

                ws.call("Page.navigate", {"url": f"http://127.0.0.1:{port}/page.html"}, on_event=on_ev)
                t_start = time.monotonic()
                while not loaded[0] and (time.monotonic() - t_start) < 60:
                    raw = ws.recv_msg()
                    if raw is None:
                        break
                    obj = json.loads(raw)
                    if "method" in obj:
                        on_ev(obj)

                # Wait briefly for any initial style/layout frame to commit
                time.sleep(0.25)

                # Measure renderer memory while page is loaded & idle
                rpid, rss_b, fp_b = get_renderer_memory(proc.pid)

                ws.call("Tracing.end", {}, on_event=on_ev)
                t_end = time.monotonic()
                while not trace_done[0] and (time.monotonic() - t_end) < 60:
                    raw = ws.recv_msg()
                    if raw is None:
                        break
                    obj = json.loads(raw)
                    if "method" in obj:
                        on_ev(obj)
                ws.close()

                # Aggregate trace durations by event name (microseconds -> ms)
                sums = {}
                counts = {}
                for ev in events:
                    if ev.get("ph") != "X":
                        continue
                    en = ev.get("name", "")
                    dur = ev.get("dur", 0)
                    sums[en] = sums.get(en, 0) + dur
                    counts[en] = counts.get(en, 0) + 1

                def ms(k):
                    return sums.get(k, 0) / 1000.0

                run_results.append({
                    "UpdateLayoutTree_ms": ms("UpdateLayoutTree"),
                    "UpdateLayoutTree_n": counts.get("UpdateLayoutTree", 0),
                    "RecalcStyle_ms": ms("RecalcStyle"),
                    "Document::updateStyle_ms": ms("Document::updateStyle"),
                    "StyleEngine::recalcStyle_ms": ms("StyleEngine::recalcStyle"),
                    "ParseAuthorStyleSheet_ms": ms("ParseAuthorStyleSheet"),
                    "ParseHTML_ms": ms("ParseHTML"),
                    "Layout_ms": ms("Layout"),
                    "rss_mib": rss_b / (1024 * 1024),
                    "fp_mib": fp_b / (1024 * 1024),
                    "rpid": rpid,
                    "top_style_events": sorted(
                        [(k, v / 1000.0, counts[k]) for k, v in sums.items() if "style" in k.lower() or "layout" in k.lower() or "css" in k.lower() or "parse" in k.lower()],
                        key=lambda x: x[1],
                        reverse=True,
                    )[:12],
                })
            finally:
                proc.terminate()
                try:
                    proc.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    proc.kill()

    httpd.shutdown()
    httpd.server_close()

    print(f"\n==================== E5 CHROME (JS=OFF): {name} ====================")
    for i, r in enumerate(run_results):
        print(
            f"  run {i+1}: UpdateLayoutTree={r['UpdateLayoutTree_ms']:.2f}ms (n={r['UpdateLayoutTree_n']}), "
            f"ParseAuthorStyleSheet={r['ParseAuthorStyleSheet_ms']:.2f}ms, "
            f"ParseHTML={r['ParseHTML_ms']:.2f}ms, Layout={r['Layout_ms']:.2f}ms, "
            f"Renderer RSS={r['rss_mib']:.2f} MiB, footprint={r['fp_mib']:.2f} MiB"
        )
    # Median across runs
    med = lambda k: sorted(r[k] for r in run_results)[len(run_results) // 2]
    print(f"  MEDIAN ({runs} runs):")
    print(f"    UpdateLayoutTree (style):  {med('UpdateLayoutTree_ms'):.2f} ms")
    print(f"    ParseAuthorStyleSheet:     {med('ParseAuthorStyleSheet_ms'):.2f} ms")
    print(f"    Style total (parse+recalc):{med('UpdateLayoutTree_ms') + med('ParseAuthorStyleSheet_ms'):.2f} ms")
    print(f"    ParseHTML:                 {med('ParseHTML_ms'):.2f} ms")
    print(f"    Layout:                    {med('Layout_ms'):.2f} ms")
    print(f"    Renderer RSS:              {med('rss_mib'):.2f} MiB")
    print(f"    Renderer phys_footprint:   {med('fp_mib'):.2f} MiB")
    print("  Top style/parse/layout trace events (run 1):")
    for k, v, c in run_results[0]["top_style_events"]:
        print(f"    {k:36s}: {v:8.2f} ms (n={c})")


def main():
    cases = [
        ("Wikipedia (en/HTML)", "/tmp/wiki-html/article.html", [
            "/tmp/wiki-html/wiki_0.css",
            "/tmp/wiki-html/wiki_1.css",
        ]),
        ("html.spec.whatwg.org", "/tmp/html-spec.html", [
            "/tmp/whatwg-css/standard-shared-with-dev.css",
            "/tmp/whatwg-css/standard.css",
            "/tmp/whatwg-css/spec.css",
            "/tmp/whatwg-css/styles.css",
        ]),
    ]
    for name, hp, cps in cases:
        if os.path.exists(hp):
            run_single(name, hp, cps, runs=3)


if __name__ == "__main__":
    main()
