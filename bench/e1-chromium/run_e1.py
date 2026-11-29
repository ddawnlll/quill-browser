#!/usr/bin/env python3
"""
Quill Deney E1: Chromium temel cizgisi (Monograf §11).

Iki Chromium profilini ayni senaryoyla karsilastirir:
  1. default : Varsayilan Chromium bayraklari
  2. policy  : --js-flags=--jitless --renderer-process-limit=2
               --disable-site-isolation-trials
               --disable-features=SitePerProcess,IsolateOrigins,StrictOriginIsolation
               + temel izleyici/reklam alan adi engelleme (--host-resolver-rules)

Kullanim:
  python3 bench/e1-chromium/run_e1.py --scenario static10
  python3 bench/e1-chromium/run_e1.py --scenario full
"""

import argparse
import csv
import os
import shutil
import signal
import subprocess
import sys
import tempfile
import time

STATIC10_URLS = [
    "https://example.com/",
    "https://www.wikipedia.org/",
    "https://en.wikipedia.org/wiki/Web_browser",
    "https://news.ycombinator.com/",
    "https://html.spec.whatwg.org/multipage/",
    "https://developer.mozilla.org/en-US/docs/Web/HTML",
    "https://github.com/aardappel/goose",
    "https://www.w3.org/",
    "https://httpbin.org/html",
    "https://info.cern.ch/",
]

FULL_URLS = [
    "https://discord.com/app",
    "https://www.youtube.com/",
    *STATIC10_URLS,
    "chrome://process-internals/",
]

BLOCKED_TRACKER_HOSTS = [
    # Major ad networks, trackers, telemetry & social beacons (EasyList / EasyPrivacy core)
    "doubleclick.net", "*.doubleclick.net",
    "googlesyndication.com", "*.googlesyndication.com",
    "google-analytics.com", "*.google-analytics.com",
    "googletagmanager.com", "*.googletagmanager.com",
    "googleadservices.com", "*.googleadservices.com",
    "adservice.google.com", "pagead2.googlesyndication.com",
    "connect.facebook.net", "pixel.facebook.com", "*.facebook.net",
    "analytics.tiktok.com", "ads.twitter.com", "static.ads-twitter.com",
    "sentry.io", "*.sentry.io", "browser.sentry-cdn.com",
    "scorecardresearch.com", "*.scorecardresearch.com",
    "quantserve.com", "*.quantserve.com",
    "hotjar.com", "*.hotjar.com",
    "segment.io", "*.segment.io", "cdn.segment.com",
    "mixpanel.com", "*.mixpanel.com",
    "amplitude.com", "*.amplitude.com",
    "clarity.ms", "*.clarity.ms",
    "newrelic.com", "*.newrelic.com", "bam.nr-data.net",
    "datadoghq.com", "*.datadoghq.com",
    "criteo.com", "*.criteo.com", "criteo.net", "*.criteo.net",
    "taboola.com", "*.taboola.com",
    "outbrain.com", "*.outbrain.com",
    "amazon-adsystem.com", "*.amazon-adsystem.com",
    "adnxs.com", "*.adnxs.com",
    "rubiconproject.com", "*.rubiconproject.com",
    "pubmatic.com", "*.pubmatic.com",
    "openx.net", "*.openx.net",
    "casalemedia.com", "*.casalemedia.com",
    "demdex.net", "*.demdex.net",
    "krxd.net", "*.krxd.net",
    "optimizely.com", "*.optimizely.com",
    "fullstory.com", "*.fullstory.com",
    "intercom.io", "*.intercom.io",
    "hubspot.com", "*.hubspot.com",
]


def find_chromium(explicit: str | None) -> str:
    if explicit:
        return explicit
    candidates = [
        "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome",
        "/Applications/Chromium.app/Contents/MacOS/Chromium",
        "/Applications/Brave Browser.app/Contents/MacOS/Brave Browser",
        shutil.which("chromium") or "",
        shutil.which("google-chrome") or "",
    ]
    for c in candidates:
        if c and os.path.exists(c):
            return c
    raise SystemExit("ERROR: Chrome/Chromium bulunamadi. --chrome /yol/chrome ile belirtin.")


def collect_process_tree(root_pid: int, profile_dir: str) -> list[dict]:
    """Collects all processes belonging to this Chrome instance (by parent chain or profile_dir)."""
    out = subprocess.check_output(
        ["ps", "-axo", "pid=,ppid=,rss=,command="], text=True, errors="replace"
    )
    rows = []
    children_map: dict[int, list[int]] = {}
    by_pid: dict[int, tuple[int, int, str]] = {}

    for line in out.splitlines():
        parts = line.strip().split(None, 3)
        if len(parts) < 4:
            continue
        pid, ppid, rss_kb, cmd = int(parts[0]), int(parts[1]), int(parts[2]), parts[3]
        by_pid[pid] = (ppid, rss_kb, cmd)
        children_map.setdefault(ppid, []).append(pid)

    pids = set()
    stack = [root_pid]
    while stack:
        p = stack.pop()
        if p in pids or p not in by_pid:
            continue
        pids.add(p)
        for ch in children_map.get(p, []):
            stack.append(ch)

    for pid, (_, _, cmd) in by_pid.items():
        if profile_dir in cmd:
            pids.add(pid)

    for pid in sorted(pids):
        if pid not in by_pid:
            continue
        _, rss_kb, cmd = by_pid[pid]
        kind = "browser"
        if "--type=renderer" in cmd:
            kind = "renderer"
        elif "--type=gpu-process" in cmd:
            kind = "gpu"
        elif "--type=utility" in cmd:
            kind = "utility"
        elif "--type=" in cmd:
            kind = "other"
        rows.append({"pid": pid, "kind": kind, "rss_mb": rss_kb / 1024.0})
    return rows


def build_flags(profile: str, profile_dir: str, headless: bool, extension_dir: str | None = None) -> list[str]:
    flags = [
        f"--user-data-dir={profile_dir}",
        "--no-first-run",
        "--no-default-browser-check",
        "--disable-background-networking",
        "--metrics-recording-only",
        "--disable-sync",
        "--window-size=1280,800",
    ]
    if headless:
        flags.append("--headless=new")

    if profile == "policy":
        host_rules = ", ".join(f"MAP {h} ~NOTFOUND" for h in BLOCKED_TRACKER_HOSTS)
        flags.extend([
            "--js-flags=--jitless",
            "--renderer-process-limit=2",
            "--disable-site-isolation-trials",
            "--disable-features=SitePerProcess,IsolateOrigins,StrictOriginIsolation",
            f"--host-resolver-rules={host_rules}",
        ])
        if extension_dir:
            ext_abs = os.path.abspath(extension_dir)
            flags.extend([
                f"--disable-extensions-except={ext_abs}",
                f"--load-extension={ext_abs}",
            ])
    return flags


def run_profile(
    chrome_bin: str,
    profile: str,
    urls: list[str],
    settle_sec: int,
    interactive: bool,
    headless: bool,
    keep_dir: str | None,
    extension_dir: str | None = None,
) -> dict:
    if keep_dir:
        os.makedirs(keep_dir, exist_ok=True)
        profile_dir = os.path.abspath(keep_dir)
        cleanup = False
    else:
        profile_dir = tempfile.mkdtemp(prefix=f"quill-e1-{profile}-")
        cleanup = True

    cmd = [chrome_bin, *build_flags(profile, profile_dir, headless, extension_dir), *urls]
    print(f"\n=== Profil: {profile} ({len(urls)} sekme) ===")
    proc = subprocess.Popen(
        cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL
    )
    try:
        if interactive:
            print("  Tarayici acildi. Gerekli oturumlari (Discord/YouTube) acin.")
            if profile == "policy":
                print("  DOGRULAMA: 'chrome://process-internals' sekmesinde Site Isolation'in")
                print("             kapali oldugunu kontrol edin.")
            input("  Sayfalar yerlestiginde olcum almak icin ENTER'a basin... ")
        else:
            print(f"  {settle_sec}s bekleniyor...")
            time.sleep(settle_sec)

        samples = []
        for s in range(3):
            procs = collect_process_tree(proc.pid, profile_dir)
            total_mb = sum(p["rss_mb"] for p in procs)
            renderers = [p for p in procs if p["kind"] == "renderer"]
            gpu_mb = sum(p["rss_mb"] for p in procs if p["kind"] == "gpu")
            browser_mb = sum(p["rss_mb"] for p in procs if p["kind"] == "browser")
            renderer_mb = sum(p["rss_mb"] for p in renderers)
            samples.append({
                "total_mb": total_mb,
                "proc_count": len(procs),
                "renderer_count": len(renderers),
                "browser_mb": browser_mb,
                "gpu_mb": gpu_mb,
                "renderer_mb": renderer_mb,
            })
            if s < 2:
                time.sleep(2)

        avg = {
            "profile": profile,
            "tabs": len(urls),
            "proc_count": round(sum(x["proc_count"] for x in samples) / len(samples), 1),
            "renderer_count": round(sum(x["renderer_count"] for x in samples) / len(samples), 1),
            "total_rss_mb": round(sum(x["total_mb"] for x in samples) / len(samples), 2),
            "browser_rss_mb": round(sum(x["browser_mb"] for x in samples) / len(samples), 2),
            "gpu_rss_mb": round(sum(x["gpu_mb"] for x in samples) / len(samples), 2),
            "renderer_rss_mb": round(sum(x["renderer_mb"] for x in samples) / len(samples), 2),
        }
        print(
            f"  Sonuc [{profile}]: toplam={avg['total_rss_mb']:.2f} MiB "
            f"(surec={avg['proc_count']}, renderer={avg['renderer_count']}, "
            f"browser={avg['browser_rss_mb']:.1f}, gpu={avg['gpu_rss_mb']:.1f}, "
            f"renderers={avg['renderer_rss_mb']:.1f} MiB)"
        )
        return avg
    finally:
        proc.terminate()
        try:
            proc.wait(timeout=5)
        except subprocess.TimeoutExpired:
            proc.kill()
        time.sleep(1)
        if cleanup:
            shutil.rmtree(profile_dir, ignore_errors=True)


def main():
    ap = argparse.ArgumentParser(description="Quill E1 Chromium bellek karsilastirmasi")
    ap.add_argument("--scenario", choices=["static10", "full"], default="static10")
    ap.add_argument("--chrome", default=None, help="Chrome/Chromium calistirilabilir yolu")
    ap.add_argument("--settle", type=int, default=12, help="Otomatik modda bekleme suresi (sn)")
    ap.add_argument("--headless", action="store_true", help="Headless modda calistir (yalnizca static10)")
    ap.add_argument("--profile-root", default=None, help="Kalici profil dizini (full modda oturum saklamak icin)")
    ap.add_argument("--extension", default=None, help="policy profiline yuklenecek MV3 icerik engelleyici dizini (orn. uBlock Origin Lite)")
    ap.add_argument("--out", default="bench/e1-chromium/results_e1.csv", help="CSV cikti yolu")
    args = ap.parse_args()

    chrome_bin = find_chromium(args.chrome)
    print(f"Chromium: {chrome_bin}")
    urls = STATIC10_URLS if args.scenario == "static10" else FULL_URLS
    interactive = args.scenario == "full"

    results = []
    for prof in ("default", "policy"):
        pdir = os.path.join(args.profile_root, prof) if args.profile_root else None
        results.append(
            run_profile(chrome_bin, prof, urls, args.settle, interactive, args.headless and not interactive, pdir, args.extension)
        )

    d_mb = results[0]["total_rss_mb"]
    p_mb = results[1]["total_rss_mb"]
    diff_mb = d_mb - p_mb
    pct = (diff_mb / d_mb * 100.0) if d_mb > 0 else 0.0
    print("\n=== E1 OZET ===")
    print(f"  default : {d_mb:.2f} MiB (renderer={results[0]['renderer_count']})")
    print(f"  policy  : {p_mb:.2f} MiB (renderer={results[1]['renderer_count']})")
    print(f"  fark    : {diff_mb:+.2f} MiB ({pct:+.1f}% tasarruf)")

    os.makedirs(os.path.dirname(os.path.abspath(args.out)), exist_ok=True)
    with open(args.out, "w", newline="") as f:
        w = csv.DictWriter(f, fieldnames=list(results[0].keys()))
        w.writeheader()
        w.writerows(results)
    print(f"  CSV     : {args.out}")


if __name__ == "__main__":
    main()
