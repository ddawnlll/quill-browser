<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/assets/quill-logo-dark.svg">
    <img src="docs/assets/quill-logo.svg" width="96" height="96" alt="Quill">
  </picture>
</p>

<h1 align="center">Quill</h1>

<p align="center"><strong>The browser that knows how to let go.</strong><br>
A wu wei web browser, written in <a href="https://github.com/aardappel/goose">Goose</a>.</p>

<p align="center"><a href="#türkçe">Türkçe</a> · <a href="docs/quill-monograf.md">Design monograph</a> · <a href="docs/m0-olcumler.md">Measurements</a></p>

---

> [!WARNING]
> **Quill is not a usable browser yet.** The HTML parser, DOM and CSS engine exist and are measured. Layout, JavaScript, networking and the native shells do not. If you need a browser today, this is not it. If you want to watch one being built slowly and on purpose, welcome.

## Why

Modern browsers hold on to everything. Every tab stays alive, every site gets its own process, every page keeps its JIT-compiled code, decoded images and caches until you close it. Chrome, Edge and Brave share the same appetite because they share the same engine. Firefox is lovely, and it also gets heavy once the tabs pile up.

Quill starts from a different question: **what does a browser actually have to keep?**

The answer turns into a few rules:

| | Principle | What it means |
|---|---|---|
| **I1** | Letting go is the default | Keeping something in memory needs a reason. Releasing it does not. |
| **I2** | Only what you see is alive | The visible tab runs. Others freeze, then sleep on disk, then become just an address. |
| **I3** | Memory is a contract | Quill has a memory ceiling (the *Hokka*). When it fills up, the tab you ignored longest goes to sleep. |
| **I4** | The fastest code is code that never runs | Ads and trackers never start. No speculative preloading. |
| **I5** | RAM is a workspace, not a warehouse | Caches go to disk. |
| **I6** | Data lives side by side | Indices instead of pointers, one array instead of scattered objects. |
| **I7** | Personalisation is code | Mods, not extensions: source code compiled into Quill. |
| **I8** | Everything is measured | No complexity stays unless a measurement justifies it. |

Our own baseline test shows how much of browser memory is policy rather than code: on ten static pages, Chrome itself used **43% less memory** with saner process, JIT and blocking policies. Quill's target is that tuned Chrome, not the default one.

## Status

Every number below was measured on an M3 Pro MacBook and lives in [`docs/m0-olcumler.md`](docs/m0-olcumler.md).

| Milestone | What | Status |
|---|---|---|
| **M0** | HTML tokenizer, indexed DOM, CLI | ✅ `7046/7046` html5lib tokenizer tests |
| **M0.5** | Streaming, zero-copy tokenizer; realistic DOM churn (E2 v2); Chrome baseline (E1) | ✅ 4× less peak memory, ~200 µs compactions, RSS returned to the OS |
| **M1a** | Full WHATWG tree construction, SVG/MathML, `<template>` | ✅ `1688/1753` WPT tree-construction cases in scope |
| **M1b** | CSS Syntax 3 parser, selectors, cascade, `var()`, shared computed styles, E5 Chrome comparison | ✅ `210/210` css-parsing-tests, 99.6% (Wikipedia) / 99.5% (`html.spec`) match with Chrome |
| **M1c** | Layout and text (CoreText on macOS) | ⏳ next |
| **M1d** | macOS shell (AppKit + Metal) | ⏳ |
| **M2** | Networking (gslib or Network.framework) | ⏳ |
| **M3** | JavaScript (QuickJS-ng, interpreter only) | ⏳ |
| **M4** | Tab lifecycle, memory budget, mods | ⏳ |
| **M5** | WebAssembly (WAMR) and WebRTC (libdatachannel) | ⏳ |
| **M6** | Our own WASM interpreter in Goose | ⏳ |

A few numbers we like (and one we are about to fix):

- **32 bytes** per DOM node, measured with `sizeof`.
- **44 bytes per node** for the whole DOM of the 15 MiB single-page HTML spec (740,579 nodes), parsed in **77 ms** (2.6× faster than Chrome's `ParseHTML`).
- **502 unique computed styles** (**65 KiB**) shared by **341,340 elements** on the HTML spec, and **362** (**48 KiB**) shared by 7,876 elements on Wikipedia.
- **99.62%** computed-style match with Chrome on Wikipedia and **99.46%** across 68,259 elements (2.18M property checks) on the HTML spec.
- **1.6–2.3× slower** than Chrome's `UpdateLayoutTree` on style computation today — profiling (E5) shows 83–90% is spent walking ancestor selectors that reject ~96.5% of the time (prime target for an ancestor Bloom filter).

## How it is built

```
quill-browser/
├── core/        Goose: html/ (tokenizer), dom/ (indexed DOM, tree builder), css/ (parser, selectors, cascade)
├── shell/       Native shells: macos/ (AppKit), gtk/ (GTK4), win/ (WinUI 3) · from M1d
├── bench/       e1-chromium/ (Chrome baseline), e2-dom-churn/, style-diff/ (Chrome diff), e5-chrome-style/ (CDP Tracing & profiling)
├── tests/       html5lib-tests, WPT tree-construction, css-parsing-tests, unit tests
└── docs/        quill-monograf.md (design), m0-olcumler.md (measurements), borc.md (technical debt), tasarim/ (UI concepts)
```

Some decisions, briefly. The [monograph](docs/quill-monograf.md) has the reasoning and the evidence.

- **No JIT.** Most interfaces are not bound by JavaScript speed, and the JIT is a large source of security bugs. Heavy sites may get an opt-in lightweight JIT later.
- **Indexed DOM.** All nodes of a document live in one contiguous array, linked by 32-bit indices. JavaScript sees generational handles, so compaction never breaks a reference.
- **Fixed process pool** instead of one process per site. This is a deliberate security trade-off, and it is visible in settings.
- **Native shells.** AppKit on macOS, GTK4 on Linux, WinUI 3 on Windows. The browser's own interface is never a web page.
- **Import the hard, dangerous parts; write the parts where the memory thesis lives.** Cryptography and WebRTC come from proven libraries, codecs from the OS, and the DOM, layout and tab lifecycle are ours.

## Build

You need a recent [Goose](https://github.com/aardappel/goose) and a C compiler (clang).

```sh
git clone https://github.com/ddawnlll/quill-browser
cd quill-browser
./build.sh test            # builds everything and runs all test suites
./build/quill page.html    # prints the DOM tree, the text and memory usage
```

> `goose run` (TinyCC) does not support programs that start threads, so Quill is always built with clang.

## Mods, not extensions

Quill has no extension store. A mod is Goose source code compiled into Quill, with a handful of hooks: `on_request`, `on_page_ready`, `on_key`, `on_tab_state`, `ui_panel`. Mods write their notes in the margin, never inside the page. The exact mechanism (a pre-built core plus recompiled mods, or sandboxed WASM mods) will be decided at M4, by measurement.

## FAQ

**Will it run Discord and YouTube?** That is the whole point, and the hardest part. JavaScript, video and WebRTC are on the roadmap, in that order.

**Netflix?** Probably never. DRM licences are not handed out to tiny independent engines.

**Telemetry?** None. We would have to write code for that.

**Why the name?** A quill writes in ink, and ink fades. The name may still change: the popular Quill rich text editor already uses it.

## Contributing

Not yet. The architecture is still moving fast, and every change has to justify itself with a number. Issues with ideas, measurements or roasts are welcome once the repository is public.

## License

Open source. The license will be a free one; which one is still being decided.

## Author

Made slowly in Istanbul by [Yusuf Ali Karaca](https://github.com/ddawnlll) (ddawnlll). Inspired by [Tiny C Compiler](https://bellard.org/tcc/), [Ponytail](https://github.com/dietrichgebert/ponytail) and [Goose](https://github.com/aardappel/goose).

> Simplicity is not a goal. It is what remains when nothing is forced.

---

## Türkçe

**Quill, bırakmayı bilen tarayıcı.** Goose ile yazılan, wu wei felsefesine dayanan bir web tarayıcısı.

> [!WARNING]
> **Quill henüz kullanılabilir bir tarayıcı değil.** HTML ayrıştırıcı, DOM ve CSS motoru var ve ölçülmüş durumda. Layout, JavaScript, ağ ve yerli arayüzler henüz yok.

**Neden?** Modern tarayıcılar her şeyi tutar: her sekme uyanık kalır, her site kendi sürecini açar. Quill farklı bir soruyla başlar: *bir tarayıcı gerçekte neyi tutmak zorunda?* Yalnızca gördüğün sekme yaşar; arkadakiler donar, diske iner, sonunda yalnızca adresleri kalır. Bellek bir sözleşmedir: Hokka dolunca en uzun süredir dokunulmayan sekme uykuya geçer.

**Durum:** M0, M0.5, M1a, M1b ve E5 tamamlandı (tokenizer `7046/7046`, ağaç kurma `1688/1753`, CSS `210/210`, Chrome ile stil eşleşmesi Wikipedia'da %99,6 / `html.spec`'te %99,5, 341K elemanda yalnızca 502 benzersiz stil / 65 KiB). E5 profillemesi stil süresinin %83–90'ının ata selector yürüyüşlerinde geçtiğini gösterdi; sırada ata Bloom filtresi kararı ve M1c (layout ve metin).

**Belgeler:** Tasarımın tamamı [`docs/quill-monograf.md`](docs/quill-monograf.md) içinde, ölçümler [`docs/m0-olcumler.md`](docs/m0-olcumler.md) içinde, ertelenen işler [`docs/borc.md`](docs/borc.md) içinde.

> Sadelik bir amaç değil, doğallığın sonucudur.
