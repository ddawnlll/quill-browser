#!/usr/bin/env python3
"""
Cross-browser computed-style verification:
Compares Quill's dump_styles output against headless Google Chrome getComputedStyle
element-by-element across all supported M1b CSS properties.
"""

import html as html_mod
import os
import re
import subprocess
import tempfile

CHROME = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
QUILL_DUMP = "/Users/hootie/src/quill/build/dump_styles"

PROPS = [
    "display", "position", "visibility", "white-space", "text-align",
    "color", "background-color", "font-size", "font-weight", "font-style",
    "font-family", "line-height",
    "margin-top", "margin-right", "margin-bottom", "margin-left",
    "padding-top", "padding-right", "padding-bottom", "padding-left",
    "border-top-width", "border-right-width", "border-bottom-width", "border-left-width",
    "border-top-style", "border-right-style", "border-bottom-style", "border-left-style",
    "border-top-color", "border-right-color", "border-bottom-color", "border-left-color",
    "width", "height",
]

INJECT_JS = r"""
<script id="__quill_probe">
(function() {
  const me = document.getElementById('__quill_probe');
  if (me) me.remove();
  const props = %s;
  const els = document.querySelectorAll('*');
  const step = els.length > 20000 ? Math.floor(els.length / 5000) : 1;
  const lines = [];
  for (let i = 0; i < els.length; i += step) {
    const el = els[i];
    const cs = getComputedStyle(el);
    let s = i + '\t' + el.tagName.toLowerCase();
    for (let j = 0; j < props.length; j++) {
      s += '\t' + cs.getPropertyValue(props[j]);
    }
    lines.push(s);
  }
  const pre = document.createElement('pre');
  pre.id = '__quill_out';
  pre.textContent = lines.join('\n');
  document.documentElement.innerHTML = '';
  document.documentElement.appendChild(pre);
})();
</script>
""" % (repr(PROPS))


def dump_chrome(html_path, css_paths):
    raw_html = open(html_path, "r", encoding="utf-8", errors="replace").read()
    clean = re.sub(r"<script\b[^>]*>.*?</script>", "", raw_html, flags=re.I | re.S)
    clean = re.sub(r"<link\b[^>]*stylesheet[^>]*>", "", clean, flags=re.I)

    # Inline external CSS into <style> tags so both Chrome and Quill see identical CSS with zero network I/O
    css_blocks = []
    for cp in css_paths:
        css_txt = open(cp, "r", encoding="utf-8", errors="replace").read()
        css_txt = css_txt.replace("</style", "<\\/style")
        css_blocks.append(f"<style>{css_txt}</style>")
    css_str = "".join(css_blocks)

    if re.search(r"</head>", clean, re.I):
        clean = re.sub(r"</head>", lambda _: css_str + "</head>", clean, count=1, flags=re.I)
    else:
        clean = css_str + clean

    if re.search(r"</body>", clean, re.I):
        clean = re.sub(r"</body>", lambda _: INJECT_JS + "</body>", clean, count=1, flags=re.I)
    else:
        clean = clean + INJECT_JS

    with tempfile.TemporaryDirectory() as td:
        page_path = os.path.join(td, "page.html")
        open(page_path, "w", encoding="utf-8").write(clean)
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
            timeout=120,
        )
        m = re.search(r'<pre id="__quill_out">(.*)</pre>', r.stdout, flags=re.S)
        if not m:
            raise RuntimeError(f"Chrome output missing __quill_out (rc={r.returncode}, len={len(r.stdout)})")
        return html_mod.unescape(m.group(1))


def dump_quill(html_path, css_paths):
    raw_html = open(html_path, "r", encoding="utf-8", errors="replace").read()
    clean = re.sub(r"<script\b[^>]*>.*?</script>", "", raw_html, flags=re.I | re.S)
    clean = re.sub(r"<link\b[^>]*stylesheet[^>]*>", "", clean, flags=re.I)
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
        out = subprocess.check_output(cmd, text=True)
        tsv = open(tmp_tsv, "r", encoding="utf-8").read()
        return out.strip(), tsv
    finally:
        os.unlink(tmp_html)
        if os.path.exists(tmp_tsv):
            os.unlink(tmp_tsv)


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


def compare(name, html_path, css_paths):
    print(f"\n==================== {name} ====================")
    q_stats, q_tsv = dump_quill(html_path, css_paths)
    print(q_stats)
    c_tsv = dump_chrome(html_path, css_paths)

    q_rows = [line.split("\t") for line in q_tsv.splitlines() if line]
    c_rows = [line.split("\t") for line in c_tsv.splitlines() if line]
    # Chrome had len(css_paths) extra <style> elements inserted right before </head>;
    # map Quill elements by index after excluding <style> tags from both, or adjust Chrome index by offset
    q_by_idx = {}
    q_non_style = [r for r in q_rows if r[1] != "style"]
    for idx_ns, r in enumerate(q_non_style):
        q_by_idx[idx_ns] = r

    # For sampled large docs (len(c_rows) < len(q_rows) - len(css_paths)), align using original index minus injected <style> count
    # Since injected <style> tags are in <head> (all indices < 20), any element after </head> has chrome_idx - quill_idx == len(css_paths).
    sampled = len(c_rows) < len(q_rows) // 2
    pairs = []
    if not sampled:
        c_non_style = [r for r in c_rows if r[1] != "style"]
        n = min(len(q_non_style), len(c_non_style))
        for i in range(n):
            if q_non_style[i][1] == c_non_style[i][1]:
                pairs.append((q_non_style[i], c_non_style[i]))
        print(f"Elements compared (excl <style>): Quill={len(q_non_style)}, Chrome={len(c_non_style)}, tag-aligned={len(pairs)}/{n}")
    else:
        offset = len(css_paths)
        for cr in c_rows:
            if cr[1] == "style":
                continue
            ci = int(cr[0])
            qi = ci - offset if ci >= offset else ci
            if 0 <= qi < len(q_rows) and q_rows[qi][1] == cr[1]:
                pairs.append((q_rows[qi], cr))
        print(f"Elements compared (sampled across {len(q_rows)} total): Chrome_sample={len(c_rows)}, tag-aligned={len(pairs)}")

    matched_elems = len(pairs)
    prop_ok = {p: 0 for p in PROPS}
    prop_tot = {p: 0 for p in PROPS}
    sample_diffs = {p: [] for p in PROPS}

    for qr, cr in pairs:
        tag = qr[1]
        for j, p in enumerate(PROPS):
            qv = qr[2 + j]
            cv = cr[2 + j]
            prop_tot[p] += 1
            if values_match(p, qv, cv):
                prop_ok[p] += 1
            elif len(sample_diffs[p]) < 3:
                sample_diffs[p].append((tag, qv, cv))

    print(f"\nPer-property match rates ({matched_elems} aligned elements):")
    core_ok = 0
    core_tot = 0
    for p in PROPS:
        tot = prop_tot[p]
        ok = prop_ok[p]
        pct = (ok / tot * 100.0) if tot else 0.0
        if p not in ("width", "height"):
            core_ok += ok
            core_tot += tot
        diff_str = ""
        if sample_diffs[p]:
            ex = sample_diffs[p][0]
            diff_str = f"  (e.g. <{ex[0]}> Q={ex[1]!r} vs C={ex[2]!r})"
        print(f"  {p:22s}: {ok:7d}/{tot:<7d} ({pct:6.2f}%){diff_str}")
    if core_tot:
        print(f"  {'OVERALL (excl w/h)':22s}: {core_ok:7d}/{core_tot:<7d} ({core_ok/core_tot*100.0:6.2f}%)")


def main():
    cases = [
        ("tests/style-sample.html", "/Users/hootie/src/quill/tests/style-sample.html", []),
        ("tests/sample.html", "/Users/hootie/src/quill/tests/sample.html", []),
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
            compare(name, hp, cps)


if __name__ == "__main__":
    main()
