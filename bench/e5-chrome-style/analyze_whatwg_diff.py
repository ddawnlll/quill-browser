#!/usr/bin/env python3
"""
E5 — Full (or wide-sample) html.spec.whatwg.org Chrome vs Quill computed-style comparison
with Top-10 root-cause grouping of all mismatches (excluding layout-used width/height).
"""

import collections
import html as html_mod
import os
import re
import subprocess
import sys
import tempfile
import time

CHROME = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
QUILL_DUMP = "/Users/hootie/src/quill/build/dump_styles"

PROPS = [
    ("display", "display"),
    ("position", "position"),
    ("visibility", "visibility"),
    ("white-space", "whiteSpace"),
    ("text-align", "textAlign"),
    ("color", "color"),
    ("background-color", "backgroundColor"),
    ("font-size", "fontSize"),
    ("font-weight", "fontWeight"),
    ("font-style", "fontStyle"),
    ("font-family", "fontFamily"),
    ("line-height", "lineHeight"),
    ("margin-top", "marginTop"),
    ("margin-right", "marginRight"),
    ("margin-bottom", "marginBottom"),
    ("margin-left", "marginLeft"),
    ("padding-top", "paddingTop"),
    ("padding-right", "paddingRight"),
    ("padding-bottom", "paddingBottom"),
    ("padding-left", "paddingLeft"),
    ("border-top-width", "borderTopWidth"),
    ("border-right-width", "borderRightWidth"),
    ("border-bottom-width", "borderBottomWidth"),
    ("border-left-width", "borderLeftWidth"),
    ("border-top-style", "borderTopStyle"),
    ("border-right-style", "borderRightStyle"),
    ("border-bottom-style", "borderBottomStyle"),
    ("border-left-style", "borderLeftStyle"),
    ("border-top-color", "borderTopColor"),
    ("border-right-color", "borderRightColor"),
    ("border-bottom-color", "borderBottomColor"),
    ("border-left-color", "borderLeftColor"),
]


def make_inject_js(step):
    # Direct camelCase property access on CSSStyleDeclaration is much faster than getPropertyValue()
    fields = " + '\\t' + ".join(f"cs.{camel}" for _, camel in PROPS)
    return f"""
<script id="__quill_probe">
(function() {{
  const me = document.getElementById('__quill_probe');
  if (me) me.remove();
  const els = document.querySelectorAll('*');
  const lines = [];
  for (let i = 0; i < els.length; i += {step}) {{
    const el = els[i];
    const cs = getComputedStyle(el);
    lines.push(i + '\\t' + el.tagName.toLowerCase() + '\\t' + {fields});
  }}
  const pre = document.createElement('pre');
  pre.id = '__quill_out';
  pre.textContent = lines.join('\\n');
  document.documentElement.innerHTML = '';
  document.documentElement.appendChild(pre);
}})();
</script>
"""


def norm_px(s):
    if s.endswith("px"):
        try:
            return round(float(s[:-2]), 1)
        except ValueError:
            return None
    return None


def values_match(prop, q, c):
    if q == c:
        return True
    qp = norm_px(q)
    cp = norm_px(c)
    if qp is not None and cp is not None:
        return abs(qp - cp) <= 0.5
    if "color" in prop:
        mq = re.match(r"rgba?\((\d+),\s*(\d+),\s*(\d+)(?:,\s*([\d.]+))?\)", q)
        mc = re.match(r"rgba?\((\d+),\s*(\d+),\s*(\d+)(?:,\s*([\d.]+))?\)", c)
        if mq and mc:
            rq, gq, bq = int(mq.group(1)), int(mq.group(2)), int(mq.group(3))
            rc, gc, bc = int(mc.group(1)), int(mc.group(2)), int(mc.group(3))
            aq = float(mq.group(4)) if mq.group(4) is not None else 1.0
            ac = float(mc.group(4)) if mc.group(4) is not None else 1.0
            if aq == 0.0 and ac == 0.0:
                return True
            return abs(rq - rc) <= 1 and abs(gq - gc) <= 1 and abs(bq - bc) <= 1 and abs(aq - ac) <= 0.02
    if prop == "font-family":
        nq = re.sub(r'["\']', "", q).lower().strip()
        nc = re.sub(r'["\']', "", c).lower().strip()
        return nq == nc
    return False


def classify_cause(tag, prop, qv, cv):
    if tag in ("button", "input", "select", "textarea"):
        return f"Form control UA defaults (<{tag}>: font/padding/text-align/border)"
    if tag in ("svg", "text", "tspan", "g", "path", "rect", "circle", "line", "polygon", "defs", "use", "marker"):
        return "SVG elements (display/white-space/font UA & presentation attrs)"
    if tag == "hr":
        return "<hr> UA border/color defaults (inset/gray vs author override)"
    if tag == "a" and prop == "font-weight" and cv == "800":
        return "<a> font-weight: 800 (border/shorthand or specificity in spec.css)"
    if prop == "font-weight":
        return f"font-weight mismatch (non-<a>, e.g. bolder/numerical)"
    if prop == "font-family" and tag in ("code", "pre", "kbd", "samp"):
        return "<code>/<pre> font-family (UA monospace vs inherited author stack)"
    if prop == "font-size":
        return "font-size (em/rem/smaller rounding or UA heading/code scale)"
    if prop == "line-height":
        return "line-height (em/number inheritance or font shorthand override)"
    if tag == "mark":
        return "<mark> UA background-color/color (yellow/black)"
    if prop.startswith("border-") and "color" in prop:
        return "border-*-color (currentcolor / UA table or hr color)"
    if prop.startswith("border-"):
        return "border-*-width/style (shorthand cascade order or table border)"
    if prop.startswith("margin-"):
        return "margin-* (nested list/heading/p UA margin rules)"
    if prop.startswith("padding-"):
        return "padding-* (UA or shorthand/logical cascade)"
    if prop == "color":
        return "color (link/visited/author selector or system color)"
    if prop == "display":
        return "display (non-SVG UA display defaults)"
    if prop == "text-align":
        return "text-align (non-form UA defaults, e.g. table/th/center)"
    if prop == "font-style":
        return "font-style (<dfn>/<var>/<i>/<em> UA vs author)"
    return f"other ({prop} on <{tag}>)"


def run(step=5):
    html_path = "/tmp/html-spec.html"
    css_paths = [
        "/tmp/whatwg-css/standard-shared-with-dev.css",
        "/tmp/whatwg-css/standard.css",
        "/tmp/whatwg-css/spec.css",
        "/tmp/whatwg-css/styles.css",
    ]
    raw_html = open(html_path, "r", encoding="utf-8", errors="replace").read()
    clean = re.sub(r"<script\b[^>]*>.*?</script>", "", raw_html, flags=re.I | re.S)
    clean = re.sub(r"<link\b[^>]*stylesheet[^>]*>", "", clean, flags=re.I)

    # 1. Quill dump (all 341K elements)
    t0 = time.monotonic()
    with tempfile.NamedTemporaryFile("w", suffix=".html", delete=False, encoding="utf-8") as tf:
        tf.write(clean)
        tmp_html = tf.name
    with tempfile.NamedTemporaryFile("r", suffix=".tsv", delete=False) as tf2:
        tmp_tsv = tf2.name
    try:
        cmd = [QUILL_DUMP, tmp_html]
        for c in css_paths:
            cmd += ["--css", c]
        cmd += ["--dump", tmp_tsv]
        q_out = subprocess.check_output(cmd, text=True)
        q_rows = [line.split("\t") for line in open(tmp_tsv, "r", encoding="utf-8").read().splitlines() if line]
    finally:
        os.unlink(tmp_html)
        if os.path.exists(tmp_tsv):
            os.unlink(tmp_tsv)
    print(f"Quill dumped {len(q_rows)} elements in {time.monotonic()-t0:.2f}s")

    # 2. Chrome dump
    css_blocks = []
    for cp in css_paths:
        css_txt = open(cp, "r", encoding="utf-8", errors="replace").read().replace("</style", "<\\/style")
        css_blocks.append(f"<style>{css_txt}</style>")
    c_html = re.sub(r"</head>", lambda _: "".join(css_blocks) + "</head>", clean, count=1, flags=re.I)
    c_html = re.sub(r"</body>", lambda _: make_inject_js(step) + "</body>", c_html, count=1, flags=re.I)

    t1 = time.monotonic()
    with tempfile.TemporaryDirectory() as td:
        page_path = os.path.join(td, "page.html")
        open(page_path, "w", encoding="utf-8").write(c_html)
        ud = os.path.join(td, "profile")
        r = subprocess.run(
            [
                CHROME,
                "--headless=new",
                "--disable-gpu",
                "--no-sandbox",
                "--dump-dom",
                "--blink-settings=preferredColorScheme=1",
                "--window-size=1280,800",
                f"--user-data-dir={ud}",
                f"file://{page_path}",
            ],
            capture_output=True,
            text=True,
            timeout=180,
        )
        m = re.search(r'<pre id="__quill_out">(.*)</pre>', r.stdout, flags=re.S)
        if not m:
            raise RuntimeError(f"Chrome missing __quill_out (rc={r.returncode})")
        c_rows = [line.split("\t") for line in html_mod.unescape(m.group(1)).splitlines() if line]
    print(f"Chrome dumped {len(c_rows)} elements (step={step}) in {time.monotonic()-t1:.2f}s")

    # 3. Compare & group causes
    offset = len(css_paths)
    prop_names = [p for p, _ in PROPS]
    prop_ok = {p: 0 for p in prop_names}
    prop_tot = {p: 0 for p in prop_names}
    causes = collections.Counter()
    cause_examples = {}
    aligned = 0

    for cr in c_rows:
        if cr[1] == "style":
            continue
        ci = int(cr[0])
        qi = ci - offset if ci >= offset else ci
        if qi < 0 or qi >= len(q_rows) or q_rows[qi][1] != cr[1]:
            continue
        aligned += 1
        qr = q_rows[qi]
        tag = qr[1]
        for j, p in enumerate(prop_names):
            qv = qr[2 + j]
            cv = cr[2 + j]
            prop_tot[p] += 1
            if values_match(p, qv, cv):
                prop_ok[p] += 1
            else:
                cause = classify_cause(tag, p, qv, cv)
                causes[cause] += 1
                if cause not in cause_examples:
                    cause_examples[cause] = f"<{tag}> {p}: Q={qv!r} vs C={cv!r}"

    tot_checks = sum(prop_tot.values())
    tot_ok = sum(prop_ok.values())
    tot_diff = tot_checks - tot_ok
    print(f"\nAligned elements: {aligned} / {len(q_rows)} ({aligned/len(q_rows)*100:.1f}%)")
    print(f"Overall 32-property match: {tot_ok}/{tot_checks} ({tot_ok/tot_checks*100:.2f}%), mismatches={tot_diff}")

    print("\nPer-property match rates:")
    for p in prop_names:
        ok, tot = prop_ok[p], prop_tot[p]
        print(f"  {p:22s}: {ok:7d}/{tot:<7d} ({ok/tot*100:6.2f}%)")

    print("\nTop 10 mismatch root causes:")
    for rank, (cause, cnt) in enumerate(causes.most_common(10), 1):
        pct = cnt / tot_diff * 100.0 if tot_diff else 0.0
        print(f"  {rank:2d}. {cnt:7d} ({pct:5.1f}% of diffs)  {cause}")
        print(f"      e.g. {cause_examples[cause]}")


if __name__ == "__main__":
    st = int(sys.argv[1]) if len(sys.argv) > 1 else 5
    run(step=st)
