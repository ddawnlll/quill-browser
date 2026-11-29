# Quill M0 Ölçüm Notu

**Tarih:** 29 Kasım 2026
**Makine:** macOS 26.1, Apple M3 Pro (`arm64`)
**Araç zinciri:** Goose `96bc6e2d0efaa1dd87ec1b645d9f6a799590c242` (`v2026.4-98-g96bc6e2d`), Apple `clang 17.0.0` (`-O2`)

---

## 1. HTML Tokenizer (`core/html/`)

### Kod Boyutu
| Dosya | Satır sayısı (`wc -l`) | İçerik |
|---|---|---|
| `core/html/html.goose` | 2.296 (M0: 2.078) | WHATWG HTML5 akış halinde sıfır-kopya durum makinesi (tüm durumlar + PI + karakter referansları) |
| `core/html/entities.goose` | 579 | 2.231 isimlendirilmiş karakter referansı (sıralı statik tablo + ikili arama) |

### Doğruluk (`html5lib-tests/tokenizer/`)
- **Kapsam:** Yalnızca **token doğruluğu** karşılaştırılır; `errors` dizisi (parse error kodları ve satır/sütun konumları) şimdilik karşılaştırılmıyor.
- **ProcessingInstruction (28 vaka):** `html5lib/html5lib-tests` PR #199 (commit `c777c408b6`, 2026-09-29) ile eklendi; **WHATWG HTML standardında** kabul edilmiş `whatwg/html#12118` (*"Parse XML-style `<?target data?>` processing instructions"*, merge: 2026-06-25) değişikliğine dayanır. Standartta olduğu için XFAIL yerine doğrudan uygulandı.
- **Sonuç:** **`7046 / 7046` (%100,0)** standart `tests` vakası geçiyor (`xmlViolation.test`'teki 4 XML Infoset vakası ayrı tutulur).

### Büyük Dosya Performansı (`html.spec.whatwg.org`, 16.031.263 B / 15,29 MiB) — Önce vs Sonra (M0 → M0.5)

| Metrik | M0 (tamponlu) | M0.5 (akış + sıfır-kopya) | Fark |
|---|---|---|---|
| **Tokenizer throughput (en iyi / ort.)** | 214,8 / 195,5 MiB/s | **497,2 / 436,7 MiB/s** | **2,31× hızlı** |
| **Tokenizer süre (en iyi)** | 71,2 ms | **30,7 ms** | -%56,8 |
| **Tokenizer tepe RSS / footprint** | 68,50 / 68,25 MiB | **16,89 / 16,52 MiB** | **4,05× az bellek** |
| **Sıfır-kopya oranı (metin + öznitelik)** | %0 (tümü kopyalı) | **%98,49** (1.326.042 sıfır-kopya / 20.297 kopya) | İ1 doğrulandı |
| **Tam hat (HTML → DOM) süresi** | 1.286,8 ms | **47,9 ms** (319,0 MiB/s) | **26,8× hızlı** |
| **Tam hat (HTML → DOM) tepe RSS / footprint** | 110,44 / 110,30 MiB | **58,41 / 58,19 MiB** | **1,89× az bellek** |

> Teorik alt sınır (`girdi 15,29 MiB + DOM 41,39 MiB = 56,68 MiB`) ile ölçülen tepe footprint (`58,19 MiB`) arasındaki fark yalnızca **1,51 MiB (%2,6)** düzeyindedir. Tam hat hızlanmasının büyük bölümü akış + `builder.goose`'ta O(1) `stack_last_child` izlemesinden gelir (`sizeof(Node)` 32 baytta kaldı).

#### `html.spec.whatwg.org` Tepe Bellek Dökümü (58,19 MiB footprint)
| Bileşen | Bayt | MiB | Pay |
|---|---|---|---|
| Girdi tamponu (`input`) | 16.031.263 | 15,29 | %26,3 |
| Düğümler (`nodes[]`, 740.579 × 32 B) | 23.698.528 | 22,60 | %38,8 |
| Metin tamponu (`text_buf`) | 10.637.978 | 10,15 | %17,4 |
| Tutamaç tablosu (`slots[]`, 740.579 × 8 B) | 5.924.632 | 5,65 | %9,7 |
| Öznitelikler (`attrs[]`, 260.925 × 12 B) | 3.131.100 | 2,99 | %5,1 |
| Tekilleştirilmiş string havuzu (167 string) | 5.549 | 0,01 | <%0,1 |
| Diğer (çalıştırılabilir, Goose runtime, yığın) | ~1.585.686 | ~1,51 | %2,6 |
| **Toplam (ölçülen peak footprint)** | **61.014.736** | **58,19** | **%100** |

---

## 2. İndeksli DOM (`core/dom/`)

### Yapı Boyutları (`bytes_of` ile çalışma anında ölçüldü)
| Yapı | Ölçülen boyut | Hedef |
|---|---|---|
| `dom::Node` | **32 bayt** | 32 bayt (§5) — **hedef tuttu** |
| `dom::Handle` | **8 bayt** | 8 bayt (`slot_id: u32 + generation: u32`) |
| `dom::SlotEntry` | **8 bayt** | 8 bayt (`generation: u32 + dense_index: u32`) |
| `dom::DomAttr` | **12 bayt** | — (`name_id: u32 + val_start: u32 + val_len: u32`) |

### Basitleştirilmiş Tree Builder'ın Atladığı WHATWG Kuralları
`core/dom/builder.goose` M0 için yalnızca temel yığın tabanlı ağaç kurulumu + void elemanlar + kapanmamış iç etiketleri kapatma uygular. Atlanan kurallar:
1. Insertion mode'lar (`initial`, `before html`, `before head`, `in head`, `in body`, `in table`, `in select`, `in frameset`, `in template` vb.)
2. Örtük (implicit) etiketler (`<html>`, `<head>`, `<body>`, `<tbody>` otomatik üretimi; `<p>`, `<li>`, `<dt>`, `<dd>`, `<td>`, `<tr>`, `<option>` otomatik kapatma)
3. Active formatting elements listesi ve **Adoption Agency Algorithm** (`<b><i></b></i>` gibi çapraz iç içe etiketler)
4. **Foster parenting** (`<table>` içine düşen tablo dışı içerik)
5. Tree builder kaynaklı tokenizer durum geçişleri (`<script>`, `<style>`, `<title>`, `<textarea>`, `<xmp>`, `<plaintext>` için `RCDATA`/`RAWTEXT`/`ScriptData` geçişi)
6. Yabancı ad alanları (SVG ve MathML ad alanları, etiket/öznitelik büyük-küçük harf düzeltmeleri, CDATA)
7. DOCTYPE tabanlı quirks mode tespiti
8. Script yürütme ve `document.write()` yeniden girişi

---

## 3. M0 CLI Örnek Çıktı Ölçümleri

| Dosya | Girdi (B) | Düğüm | Öznitelik | Tekil string | Toplam DOM belleği | Kurulum süresi |
|---|---|---|---|---|---|---|
| `tests/sample.html` | 423 | 39 | 3 | 15 (56 B) | 2.406 B | 0,195 ms |
| `docs/tasarim/kaynak/Main.dc.html` | 9.468 | 223 | 115 | 45 (241 B) | 19.088 B | 0,310 ms |

---

## 4. Deney E2 · İndeksli DOM Yük Testi (`bench/e2-dom-churn/`)

Discord benzeri senaryo: 500 canlı mesajlık kayan pencere (mesaj başına 7 düğüm = ~3.502 canlı düğüm), 50.000 adım boyunca sürekli ekleme/silme, her 5.000 adımda 1.500 mesajlık ani yüklenme ve temizleme (toplam **65.000 mesaj**, **~455.000 düğüm tahsisi ve silme**). Ham zaman serisi: [results.csv](file:///Users/hootie/src/quill/bench/e2-dom-churn/results.csv).

| Metrik | Ölçülen değer |
|---|---|
| Toplam süre (65.000 mesaj) | 112,8 ms |
| Süreç tepe belleği (max RSS) | **3,20 MiB** (3.358.720 B) |
| Kararlı hal DOM belleği (sıkıştırma sonrası) | **326,6 KiB** (334.392 B — 5.000. adımdan 50.000. adıma sabit) |
| Tepe DOM belleği (1.500 mesajlık burst anı) | 1,44 MiB (1.511.555 B) |
| En yüksek boşluk oranı (burst sonrası) | %75,00 (sıkıştırma sonrası %0,00) |
| Sıkıştırma sayısı | 19 |
| **Sıkıştırma süresi (ort. / maks.)** | **22,63 µs** / **62,00 µs** |
| **Kuşaklı tutamaç dolaylama bedeli (10M erişim)** | Doğrudan: `0,381 ns/op`, Tutamaç: `0,763 ns/op` (**`+0,382 ns/op`**) |

> **E2 Yorumu:** Bitişik DOM + boş liste + sıkıştırma (`nodes`, `attrs`, `text_buf` birlikte paketlenir), uzun süreli churn altında belleği tamamen sabit (`O(canlı)`) tutuyor. Sıkıştırma 62 mikrosaniyenin altında kalıyor ve kuşaklı tutamacın dolaylama bedeli erişim başına `0,38 ns` (~1 saat çevrimi) ile ölçülebilir ama pratikte ihmal edilebilir düzeyde (§14 Açık Soru #4).

### E2 v2 · Gerçekçi Yük (21K–49K canlı düğüm, rastgele silme, düzenleme, RSS)
Senaryo ([e2_v2_dom_churn.goose](file:///Users/hootie/src/quill/bench/e2-dom-churn/e2_v2_dom_churn.goose), ham CSV: [results_v2.csv](file:///Users/hootie/src/quill/bench/e2-dom-churn/results_v2.csv)): 28.000 canlı düğümle başlar, her 4.000 adımda 49.000 düğüme çıkar ve **rastgele konumlardan** silerek 21.000 düğüme iner; 6.666 metin düzenleme (`set_text`), 4.000 öznitelik değişikliği (`set_attr`), ~%10 rastgele düğümde dış tutamaç (11.618 toplam: 847 canlı + 10.771 ölü).

| Metrik | Ölçülen değer |
|---|---|
| Toplam süre (20.000 adım, 39.000 mesaj) | 1.196,0 ms |
| Dış tutamaç doğrulaması (her sıkıştırma sonrası) | **847/847 canlı doğru, 10.771/10.771 ölü reddedildi** |
| Sıkıştırma süresi (5 sıkıştırma, 49K → 21K düğüm, `trim_memory` dahil) | **ort. 420,20 µs · maks. 573,00 µs** (trim'siz: 197,60 / 236,00 µs) |
| Kullanılan DOM belleği (sıkıştırma öncesi → sonrası) | 3.522.275 B → **1.549.941 B** (-%56,0) |
| Yüksek su işareti (HWM kapasite: `dom` / `nodes`) | 3.627.477 B / 1.568.064 B |
| **Canlı OS RSS (trim öncesi politika → trim politikası sonrası)** | Trim'siz: `6,00 → 6,00 MiB (0 B)` · **Trim ile: `6.176.768 → 4.145.152 B (-1,94 MiB)`** |
| **Rastgele erişimli tutamaç bedeli (21K düğüm, 10M okuma)** | Doğrudan: `0,498 ns/op`, Tutamaç: `1,264 ns/op` (**`+0,766 ns/op`**) |

> **Küçültme politikası doğrulandı:** `dom::compact(doc)` serbest kalan alan `max(256 KiB, tepe × %25)` eşiğini aştığında `os::trim_memory()` çağırır; `dom::on_tab_frozen(doc)` her zaman çağırır; kuyruktaki boş `slots[]` girişleri `min_new_generation` ile ABA-güvenli biçimde kırpılır. E2 v2'de her burst sıkıştırması sonrası OS RSS `-1,52` ile `-1,94 MiB` arasında doğrudan düştü (`test_trim_memory_and_tail_slot_aba` canlı verinin bozulmadığını doğruluyor).

---

## 5. Deney E1 · Chromium Temel Çizgisi (`bench/e1-chromium/`)

Script: [run_e1.py](file:///Users/hootie/src/quill/bench/e1-chromium/run_e1.py) · Kılavuz: [README.md](file:///Users/hootie/src/quill/bench/e1-chromium/README.md) · CSV: [results_static10.csv](file:///Users/hootie/src/quill/bench/e1-chromium/results_static10.csv).

### Giriş Gerektirmeyen Alt Senaryo (`static10`: 10 kamusal/statik sayfa, Google Chrome)

| Profil | Toplam RSS | Süreç | Renderer | Browser | GPU | Renderers |
|---|---|---|---|---|---|---|
| **`default`** (varsayılan) | **2.117,54 MiB** | 19,0 | 15,0 | 236,8 MiB | 99,3 MiB | 1.664,5 MiB |
| **`policy`** (JIT kapalı + limit=2 + SI kapalı + tracker engel) | **1.204,41 MiB** | 10,0 | 6,0 | 227,3 MiB | 97,1 MiB | 764,2 MiB |
| **Fark** | **-913,13 MiB (-%43,1)** | -9,0 | -9,0 | -9,5 MiB | -2,2 MiB | -900,3 MiB |

> **İçerik engelleme notu:** `static10` koşusunda uBlock Origin Lite gibi ayrı bir eklenti süreci yüklenmedi; yerine `--host-resolver-rules` ile DNS düzeyinde reklam/izleyici alan adları engellendi (ve `static10` sayfaları çoğunlukla reklamsız teknik kaynaklardır). Tam senaryoda (Discord + YouTube) `--extension <ubol-dizini>` ile gerçek MV3 içerik engelleyici de yüklenebilir.
> **Site Isolation notu:** `policy` profilinde renderer sayısı 15'ten 6'ya düştü ama 2'ye inmedi; bu, monograf §11'deki *"bayraklar tek başına bütün izolasyonu kapatmayabilir, `chrome://process-internals`'tan doğrulanmalı"* notunu doğruluyor. Tam senaryo `run_e1.py --scenario full` ile etkileşimli çalıştırılmaya hazır.

---

## 6. M1a · Tam WHATWG HTML5 Tree Construction (`core/dom/builder.goose`)

Tek geçişli akışlı tokenizer (`html::tokenize_stream` + `StreamControl&`) → tam WHATWG 13.2.6 ağaç kurucu (`sizeof(Node) == 32` korundu).

### Doğruluk (`html5lib-tests/tree-construction`, commit `9329e64694`, 57 `.dat` dosyası)
| Kategori | Sayı |
|---|---|
| **Kapsam içi geçen** | **`1.257 / 1.283` (%97,97)** |
| Kapsam içi kalan hata | `26` (çoğunluğu `<select>` yeni HTML5 içerik modeli `webkit02.dat`: 11, birkaç uç vaka) |
| **Beklenen başarısızlık (`XFAIL`)** | **`509`** (`#script-on`: 8, `#document-fragment`: 192, SVG/MathML yabancı ad alanı: 199, `<template>`: 110) |
| **Toplam** | **1.792** |

### Büyük Dosya Performansı (`html.spec.whatwg.org`, 15,29 MiB)
| Metrik | Basitleştirilmiş builder (M0.5) | Tam WHATWG tree builder (M1a) |
|---|---|---|
| Süre / Throughput | 47,9 ms / 319,0 MiB/s | **99,2 ms / 154,1 MiB/s** |
| Düğüm sayısı (`sizeof(Node)`) | 740.579 (32 B) | **740.579 (32 B)** |
| DOM belleği | 41,39 MiB (43.397.787 B) | **41,39 MiB (43.398.892 B)** |
| Tepe footprint / max RSS | 58,19 / 58,41 MiB | **61,03 / 61,30 MiB** |

> +2,84 MiB fark, yalnızca `build_document` sırasında O(1) ekleme için tutulan geçici `last_ch: u32[740579]` (2,82 MiB) dizisinden gelir ve `build_document` dönüşünde tek pointer atamasıyla serbest kalır.

---

## 7. M1a.2 · WPT Göçü, Yabancı İçerik, `<template>`, Tembel Slot ve Sıfır-Kopya Metin

### Test Kaynağı Farkı (`html5lib-tests 9329e64694` → `wpt 7171919f`)
`html5lib-tests/tree-construction` WPT'ye (`web-platform-tests/wpt`, `html/syntax/parsing/resources/`) taşındı. Güncel WPT anlık görüntüsü (`tests/wpt-tree-construction/`, commit `7171919fcff069da8967607ec3729a326542a851`) ile eski snapshot arasındaki fark:
- **57 → 62 `.dat` dosyası** (`1.792 → 1.973` toplam vaka, `+181` vaka)
- Yeni dosyalar: `processing-instructions.dat` (124 vaka, `whatwg/html#12118`), `scripted_foster01.dat`, `scripted/` alt dizini düzleştirildi
- Güncellenen 9 dosya: `adoption02.dat`, `comments01.dat`, `html5test-com.dat`, `plain-text-unsafe.dat`, `search-element.dat`, `template.dat`, `tests1.dat`, `tests19.dat`, `tests4.dat`

### Doğruluk (Güncel WPT `html/syntax/parsing/resources`, 62 `.dat` dosyası)
SVG/MathML yabancı içerik (`core/dom/foreign.goose`), `<template>` DocumentFragment (`KIND_FRAGMENT` + `Mode.InTemplate`), yeni `<select>` içerik modeli ve `KIND_PI` eklendi.

| Kategori | Sayı |
|---|---|
| **Kapsam içi geçen** | **`1.656 / 1.753` (%94,47)** (`tests9`: 27/27, `tests10`: 54/54, `tests11`: 13/13, `tests12`: 2/2, `webkit02`: 38/44, `template`: 91/123, `processing-instructions`: 92/124) |
| Kapsam içi kalan hata | `97` (`processing-instructions`: 32, `template`: 32, `tests19`: 7, `webkit02`: 6, diğer uç vakalar: 20) |
| **Beklenen başarısızlık (`XFAIL`)** | **`220`** (`#script-on`: 14, `#document-fragment`: 206 — ikisi de M3 kapsamında) |
| **Toplam** | **1.973** |

### DOM Bellek Optimizasyonu (`html.spec.whatwg.org`, 15,29 MiB, 740.579 düğüm) — Önce vs Sonra
Tembel slot tahsisi (`slot_id = NONE`, ilk `handle_of_dense` çağrısında ayrılır) ve sıfır-kopya metin aralığı (`Node.flags` bit 0 = `FLAG_TEXT_IN_INPUT` → `doc.source_buf` dilimi; 381.316 sıfır-kopya / 17.921 kopyalanmış metin düğümü = **%95,51 sıfır-kopya**). `sizeof(Node) == 32` korundu.

| Bileşen | M1a (önce) | M1a.2 (sonra) | Fark |
|---|---|---|---|
| Girdi tamponu (`source_buf`) | 15,29 MiB (16.031.263 B) | 15,29 MiB (16.031.263 B) | 0 |
| Düğümler (`nodes[]`, 740.579 × 32 B) | 22,60 MiB (23.698.528 B) | 22,60 MiB (23.698.528 B) | 0 |
| Tutamaç tablosu (`slots[]`) | 5,65 MiB (5.924.632 B) | **0 B** | **-5,65 MiB** |
| Metin tamponu (`text_buf`) | 10,15 MiB (10.637.978 B) | **5,68 MiB (5.950.854 B)** | **-4,47 MiB** |
| Öznitelikler (`attrs[]`, 260.925 × 12 B) | 2,99 MiB (3.131.100 B) | 2,99 MiB (3.131.100 B) | 0 |
| String havuzu | 5,4 KiB (5.549 B) | 6,5 KiB (6.674 B) | +1,1 KiB |
| **Toplam DOM yapısı (`memory_bytes`)** | **41,39 MiB (58,60 B/düğüm)** | **31,27 MiB (44,27 B/düğüm)** | **-10,12 MiB (-%24,5)** |
| **DOM + girdi (düğüm başına)** | 80,25 B/düğüm | **65,92 B/düğüm** | **-14,33 B/düğüm** |
| **Tepe footprint / max RSS** | **61,03 / 61,30 MiB** | **50,89 / 51,16 MiB** | **-10,14 MiB (-%16,6)** |
| Kurulum süresi / throughput | 99,2 ms / 154,1 MiB/s | **103,3 ms / 148,0 MiB/s** | +4,1 ms |


---

## 9. M1b · CSS Syntax Level 3, Cascade ve Paylaşılan ComputedStyle Tablosu

### 9.1 `css-parsing-tests` (`CourtBouillon/css-parsing-tests`, eski `SimonSapin/css-parsing-tests`)

| Test dosyası | Geçen / Kapsam içi | Not |
|---|---:|---|
| `component_value_list.json` | **41 / 41** (%100) | 9 XFAIL: eski `<unicode-range-token>` (CSS Syntax L3'te tokenizer'dan kaldırıldı) |
| `stylesheet.json` | **16 / 16** (%100) | — |
| `rule_list.json` | **15 / 15** (%100) | — |
| `declaration_list.json` | **10 / 10** (%100) | — |
| `An+B.json` | **128 / 128** (%100) | — |
| **Toplam** | **210 / 210** (%100) | 9 XFAIL |

### 9.2 Paylaşılan `StyleTable`, Bellek ve Hız (Apple M3 Pro)

`dom::Node.style: u32` alanı 32 baytlık `dom::Node` yapısının içinde yer alır (`sizeof(dom::Node) == 32 B` korundu; `dom::compact()` ile tam uyumlu). `sizeof(ComputedStyle) == 116 B`.

| Sayfa | HTML + CSS | Eleman | Benzersiz stil | Benzersiz / Eleman | Stil hesap süresi | StyleTable belleği |
|---|---:|---:|---:|---:|---:|---:|
| `tests/sample.html` | 368 B | 11 | 8 | %72,7 | 0,10 ms | 2,0 KiB |
| `tests/style-sample.html` | 2,1 KiB | 24 | 19 | %79,2 | 0,46 ms | 3,4 KiB |
| Wikipedia (`en/HTML`, JS'siz) | 778 KiB + 220 KiB CSS | 7.876 | **362** | **%4,60** (21,8×) | **78,0 ms** | **48,0 KiB** |
| `html.spec.whatwg.org` | 15,29 MiB + 48,9 KiB CSS | 341.332 | **502** | **%0,15** (680×) | **696,9 ms** | **65,1 KiB** |

> Paylaşımlı tablo olmadan `html.spec.whatwg.org` için yalnızca `ComputedStyle` dizisi `341.332 × 116 B = 37,8 MiB` tutacaktı; hash tekilleştirme ile **65,1 KiB**'a (594× küçülme) indi.

### 9.3 Başsız Chrome `getComputedStyle` Karşılaştırması (`bench/style-diff/compare_chrome.py`)

Viewport `1280×800`, `prefers-color-scheme: light`, JS'siz aynı HTML + yerel CSS. 32 layout-bağımsız özellik (`display`, `position`, `visibility`, `white-space`, `text-align`, `color`, `background-color`, `font-size`, `font-weight`, `font-style`, `font-family`, `line-height`, `margin-*`, `padding-*`, `border-*-width/style/color`):

| Sayfa | Hizalanan eleman | Genel eşleşme (32 özellik) | `display` | `color` | `background-color` | `font-size` | `font-family` | `margin-*` | `padding-*` | `border-*` | `width`/`height`\* |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| `tests/sample.html` | 10 / 10 | **%100,00** (320/320) | %100 | %100 | %100 | %100 | %100 | %100 | %100 | %100 | %50,0 |
| `tests/style-sample.html` | 23 / 23 | **%100,00** (736/736) | %100 | %100 | %100 | %100 | %100 | %100 | %100 | %100 | %21,7 |
| Wikipedia (`en/HTML`) | 7.698 / 7.856 | **%99,62** (245.396/246.336) | %97,00 | %99,70 | %99,68 | %99,88 | %99,79 | %99,6–99,8 | %99,6–99,7 | %98,8–100 | %74,8 |
| `html.spec.whatwg.org` (örneklem) | 5.020 / 341.332 | **%99,49** (159.819/160.640) | %99,04 | %99,28 | %99,98 | %98,73 | %99,26 | %99,9–100 | %100 | %98,9–100 | %76,2 |

\* `width`/`height` farkı (`auto` vs `1280px`/`657px`), Chrome'un `getComputedStyle` içinde layout sonrası **used value** döndürmesinden kaynaklanır (M1c layout sonrası karşılaştırılacak). Kalan <%0,5 farklar ağırlıklı olarak form kontrolü UA stilleri (`<input>`/`<button>` varsayılan `font-size: 13.33px`, `padding: 1px`, `border-color`), SVG `<text>` elemanları ve `@supports`/`calc()` kurallarıdır.


---

## 10. E5 · Chrome CDP Tracing Stil Hızı, Renderer Belleği ve Profil Karşılaştırması

Koşullar: Apple M3 Pro (macOS), `1280×800`, `prefers-color-scheme: light`, aynı yerel HTML + yerel CSS, **JavaScript tamamen kapalı** (Chrome'da `Emulation.setScriptExecutionDisabled(true)`, `<script>` etiketleri temizlenmiş). Chrome ölçümleri 3 koşunun medyanıdır ([run_e5_chrome.py](file:///Users/hootie/src/quill/bench/e5-chrome-style/run_e5_chrome.py)).

### 10.1 Stil Hızı (Chrome CDP Tracing vs Quill)

| Sayfa | Chrome `ParseHTML` | Quill DOM kurulum | Chrome `ParseAuthorStyleSheet` | Chrome `UpdateLayoutTree` (stil) | Chrome stil toplamı | Quill stil toplamı | Oran (Quill / Chrome) |
|---|---:|---:|---:|---:|---:|---:|---:|
| Wikipedia (`en/HTML`, 7.878 eleman, 220 KiB CSS) | 9,64 ms | **2,69 ms** | 1,09 ms | 33,76 ms | **34,85 ms** | **79,6 ms** (prof.) / **99,2 ms** (soğuk) | ~2,3× yavaş |
| `html.spec.whatwg.org` (341.340 eleman, 48,9 KiB CSS) | 204,39 ms | **76,50 ms** | 0,43 ms | 438,11 ms | **438,53 ms** | **826,5 ms** (soğuk) / **696,9 ms** (sıcak) | ~1,6–1,9× yavaş |

> **Ölçüm kapsamı:**
> - **Chrome:** `Tracing.start(blink, blink.style, devtools.timeline)` altında ilk yükleme boyunca tüm `UpdateLayoutTree` (içinde `Document::updateStyle` = `436,5 ms` @ WHATWG) + `ParseAuthorStyleSheet` olaylarının toplam süresi. Bu süre **layout'u (`87,7 ms` / `1.077,1 ms`) ve paint'i içermez**, ancak Chrome'un artımlı yükleme sırasında yaptığı birden fazla `UpdateLayoutTree` geçişini (`n=9` Wikipedia, `n=27` WHATWG) ve tam CSS özellik setinin çözümlemesini içerir.
> - **Quill:** `compute_styles()` süresi; UA + yazar + `<style>` ayrıştırma, selector derleme/kovalama, `DomIndex` kurulumu, tüm elemanlarda selector eşleştirme, cascade/`var()`, M1b özellik çözümlemesi ve `StyleTable` hash tekilleştirmesini kapsar (layout/paint yok).

### 10.2 Bellek Karşılaştırması (Üst Sınır Göstergesi)

> **Uyarı (adil olmayan kıyas — üst sınır göstergesi):** Chrome renderer süreci DOM + stilin yanında **layout ağacı, paint/display list, V8 izolat iskeleti ve Blink alt sistemlerini** de tutar. Tablo yalnızca Quill'in mevcut DOM + stil belleğinin Chrome renderer tavanına göre yerini gösterir.

| Sayfa | Quill DOM + source + StyleTable | Quill süreç `peak footprint` / `max RSS` | Chrome Renderer (JS=OFF, *üst sınır*) `phys_footprint` / `RSS` |
|---|---:|---:|---:|
| Wikipedia (`en/HTML`) | **1,92 MiB** (`1,11` + `0,76` + `0,05` MiB) | **7,64 MiB** / 7,59 MiB | 100,00 MiB / 203,56 MiB |
| `html.spec.whatwg.org` | **46,62 MiB** (`31,27` + `15,29` + `0,06` MiB) | **63,27 MiB** / 63,23 MiB | 1.153,00 MiB / 1.529,23 MiB |

### 10.3 Quill Stil Profili ve Ancestor Bloom Filter Tahmini

`./build/dump_styles ... --profile` faz dökümü:

| Faz | Wikipedia (79,6 ms) | Pay | `html.spec.whatwg.org` (867,9 ms) | Pay |
|---|---:|---:|---:|---:|
| CSS ayrıştırma + kural derleme | 4,70 ms | %5,9 | 3,09 ms | %0,4 |
| `DomIndex` kurulumu | 0,09 ms | %0,1 | 4,85 ms | %0,6 |
| **Selector eşleştirme** | **71,33 ms** | **%89,6** | **722,30 ms** | **%83,2** |
| Cascade + `var()` + özellik çözümleme | 1,58 ms | %2,0 | 52,58 ms | %6,1 |
| `intern_style` (hash tekilleştirme) | 1,12 ms | %1,4 | 48,35 ms | %5,6 |

Selector eşleştirme alt sayaçları:

| Sayaç | Wikipedia (1.841 kural, 20 univ.) | `html.spec.whatwg.org` (638 kural, 49 univ.) |
|---|---:|---:|
| Test edilen aday (`candidates_tested`) | 411.583 | 23.685.205 |
| Eşleşen kural (`candidates_matched`) | 20.950 (%5,1) | 799.169 (%3,4) |
| En sağ bileşiği geçip ata kombinatörüne giren | 150.990 | 7.409.853 |
| **Ata yürüyüşünde reddedilen (Bloom hedefi)** | **145.448 (%96,3)** | **7.164.839 (%96,7)** |
| Toplam ata adımı (`ancestor_walk_steps`) | **1.976.674** | **23.121.888** |

- **Darboğaz:** Sürenin **%83–90'ı** tamamen selector eşleştirmede; bunun da ana yükü en sağ bileşiği geçip yukarı doğru ata kombinatörü (` `, `>`) yürüyen ama **%96,3–96,7** oranında reddedilen kurallar (`23,1 milyon` ata adımı @ WHATWG). Ayrıca WHATWG'de `49` universal kural (`:link`, `:visited`, `[attr]`) `16,7M` aday üretiyor.
- **Ancestor Bloom filter tahmini (henüz kodlanmadı):** Derinlik-öncelikli gezintide her ata eleman için etiket/sınıf/id hash'lerini 256-bit (veya saymalı) Bloom filtresine ekleyip kural başına 4 hash'lik ata imzasıyla O(1) ön eleme yapmak, reddedilen ata yürüyüşlerinin ~%95'ini eler.
  - **Tahmini kazanç:** Wikipedia `~80 ms → ~18–25 ms` (Chrome `34,9 ms`'nin altına iner); `html.spec.whatwg.org` (universal `:link`→`a`/`area` kovalamasıyla birlikte) `~700–830 ms → ~200–260 ms` (Chrome `438,5 ms`'nin ~2× altına iner).

### 10.4 Genişletilmiş `html.spec.whatwg.org` Eşleşme Analizi (İlk 10 Sebep)

`bench/e5-chrome-style/analyze_whatwg_diff.py` ile `step=5` (**68.259 hizalanan eleman — tüm dokümanın %20'si**, **2.184.288** özellik kontrolü):
- **Genel 32-özellik eşleşmesi:** **`2.172.585 / 2.184.288` (`%99,46`)**, toplam uyumsuzluk: `11.703`.
- **Karşılaştırma dışı bırakılanlar:** `width`/`height` (layout sonrası used value), `::before`/`::after` ve `:hover` (bkz. `docs/borc.md`).

| Sıra | Uyumsuzluk | Pay | Kök sebep | Örnek |
|---:|---:|---:|---|---|
| 1 | 7.648 | %65,4 | `<hr>` UA varsayılanları (`color: gray`, `border-style: inset`) ve yazar override etkileşimi | `<hr> color: Q='rgb(0,0,0)' vs C='rgb(128,128,128)'` |
| 2 | 1.095 | %9,4 | `font-weight` (`<strong>` / `bolder` / sayısal ağırlık kalıtımı) | `<strong> font-weight: Q='700' vs C='400'` |
| 3 | 804 | %6,9 | Form kontrolü UA stilleri (`<button>`: `display`/flex, `padding`, `border`) | `<button> display: Q='inline-block' vs C='block'` |
| 4 | 444 | %3,8 | `font-size` (`<button>` içindeki elemanlara `13,3333px` UA kalıtımı / `smaller`) | `<b> font-size: Q='16px' vs C='13.3333px'` |
| 5 | 426 | %3,6 | `text-align` (`<button>` içindeki elemanlara `center` UA kalıtımı) | `<b> text-align: Q='start' vs C='center'` |
| 6 | 266 | %2,3 | `display` (flex/grid çocuklarının blockification'ı + SVG elemanları) | `<a> display: Q='inline' vs C='block'` |
| 7 | 250 | %2,1 | `line-height` (`em`/sayı kalıtımı ve `font-size` farkının yayılması) | `<span> line-height: Q='20.8px' vs C='17.3333px'` |
| 8 | 235 | %2,0 | `<a>` `font-weight: 800` (spec.css içindeki bağlam/özgüllük) | `<a> font-weight: Q='700' vs C='800'` |
| 9 | 194 | %1,7 | `font-family` (`<button>` içindeki `<b>`'nin Blink `Arial` UA fontunu alması) | `<b> font-family: Q='sans-serif' vs C='Arial'` |
| 10 | 160 | %1,4 | `border-*-width/style` (tablo `<td>` kenarlık kısaltması/sıralaması) | `<td> border-right-width: Q='3px' vs C='1px'` |

İlk 10 sebep tüm uyumsuzlukların **`%98,5`'ini** (`11.522 / 11.703`) açıklar; tek başına `<hr>` UA kuralı uyumsuzlukların **%65,4**'üdür.
