# Quill M0 Ölçüm Notu

**Tarih:** 29 Kasım 2026
**Makine:** macOS 26.1, Apple M3 Pro (`arm64`)
**Araç zinciri:** Goose `96bc6e2d0efaa1dd87ec1b645d9f6a799590c242` (`v2026.4-98-g96bc6e2d`), Apple `clang 17.0.0` (`-O2`)

---

## 1. HTML Tokenizer (`core/html/`)

### Kod Boyutu
| Dosya | Satır sayısı (`wc -l`) | İçerik |
|---|---|---|
| `core/html/html.goose` | 2.078 | WHATWG HTML5 durum makinesi (tüm durumlar + PI + karakter referans mantığı) |
| `core/html/entities.goose` | 579 | 2.231 isimlendirilmiş karakter referansı (sıralı statik tablo + ikili arama) |

### Doğruluk (`html5lib-tests/tokenizer/`)
- **Kapsam:** Yalnızca **token doğruluğu** karşılaştırılır; `errors` dizisi (parse error kodları ve satır/sütun konumları) şimdilik karşılaştırılmıyor.
- **ProcessingInstruction (28 vaka):** `html5lib/html5lib-tests` PR #199 (commit `c777c408b6`, 2026-09-29) ile eklendi; **WHATWG HTML standardında** kabul edilmiş `whatwg/html#12118` (*"Parse XML-style `<?target data?>` processing instructions"*, merge: 2026-06-25) değişikliğine dayanır. Standartta olduğu için XFAIL yerine doğrudan uygulandı.
- **Sonuç:** **`7046 / 7046` (%100,0)** standart `tests` vakası geçiyor (`xmlViolation.test`'teki 4 XML Infoset vakası ayrı tutulur).

### Büyük Dosya Performansı (`html.spec.whatwg.org`, tek sayfa)
| Metrik | Değer |
|---|---|
| Girdi boyutu | 16.031.263 bayt (15,29 MiB) |
| Üretilen token | 1.077.685 |
| Üretilen öznitelik | 260.925 |
| Metin tamponu | 13.231.818 bayt (12,62 MiB) |
| Süre (en iyi / 5 koşu ort.) | 71,2 ms / 78,2 ms |
| **Throughput (en iyi / ort.)** | **214,8 MiB/s** / **195,5 MiB/s** |
| **Tepe bellek (max RSS / footprint)** | **68,50 MiB** (71.827.456 B) / **68,25 MiB** (71.565.936 B) |

> Not: Tepe bellek; 15,3 MiB ham girdiyi, 1,08M tamponlanmış token'ı, 261K özniteliği ve 12,6 MiB metin tamponunu aynı anda bellekte tutar (akışsız tek geçişli benchmark).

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
