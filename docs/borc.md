# Quill Teknik Borç Listesi

Ertelenen özellikler, bilinen test eksikleri ve tahmini sebepleri burada tutulur. Her kalem ölçüldüğünde veya kapatıldığında güncellenir.

---

## 1. HTML Tokenizer (`tests/html5lib-tests/tokenizer/`)
- **Parse error (`errors`) karşılaştırması:** Koşucu şimdilik yalnızca token doğruluğunu (`7046/7046`) doğrular; hata kodları ve satır/sütun konumları karşılaştırılmaz.
- **`xmlViolation.test` (4 vaka):** XML Infoset dönüşümü; standart HTML5 koşusunun dışında tutulur.

---

## 2. HTML Tree Construction (`tests/wpt-tree-construction/`, commit `7171919f`)

Toplam: `1.688 / 1.753` (%96,29) kapsam içi geçen, `65` kalan hata, `220` XFAIL (`#script-on`: 14, `#document-fragment`: 206 — M3'te ele alınacak). `<template>` (`template.dat`) **123/123 (%100)** kapandı.

### Kalan kapsam içi hatalar (65 vaka)

| Dosya | Hata | Tahmini sebep |
|---|---:|---|
| `processing-instructions.dat` | 32 | XML NameStartChar (`_` vb. hedef karakterleri) ve geçersiz PI hedefinde `BogusComment`'e geri düşüş ayrıntıları (`whatwg/html#12118`) |
| `tests19.dat` | 7 | Özel kapsam/kapatma uç vakaları (`<ruby>`, `<button>` / foster parenting etkileşimi) |
| `webkit02.dat` | 6 | Yeni özelleştirilebilir `<select>` içerik modelinde iç içe `<option>`/`<optgroup>`/`<selectedcontent>` sınır vakaları |
| `plain-text-unsafe.dat` | 5 | `NUL`/kontrol karakterleri ve `InTableText` / yabancı içerik birleştirme uç vakaları |
| `tests26.dat` | 4 | İç içe `<nobr>` ve tablo foster parenting + AAA etkileşimi |
| `comments01.dat` | 3 | `<?` ile başlayan eski yorum/PI sınır vakaları |
| `adoption01.dat` | 2 | Tablo foster parenting sırasında AAA `common_ancestor` konumlandırma uç vakaları |
| `search-element.dat` | 2 | `<search>` elemanının `InSelect` / kapsam etkileşimi |
| `tests1.dat` | 2 | `<select>` içinde biçimlendirme etiketi + iç içe `<a>` / tablo uç vakası |
| `quirks01.dat` | 1 | Public/System identifier'a göre tam WHATWG quirks-mode tablosu (şimdilik basitleştirilmiş) |
| `tests7.dat` | 1 | `<select><keygen>` özel durumu |

---

## 3. CSS & Stil (M1b'de ertelenenler)
- **`<unicode-range-token>` (9 vaka, `component_value_list.json`):** `CourtBouillon/css-parsing-tests` içindeki eski tokenizer testi; modern CSS Syntax Level 3'te tokenizer'dan kaldırılıp `@font-face` tanımlayıcı ayrıştırmasına taşındı (XFAIL).
- **`calc()`, `min()`, `max()`, `clamp()`:** Matematiksel CSS fonksiyonları şimdilik atlanır; M1c/M2'de eklenecek.
- **Pseudo-elementler (`::before`, `::after`, `::first-line`, `::marker`) — *E5 karşılaştırma dışı*:** Ana eleman eşleştirmesinde atlanır (`AlwaysFalse`); `getComputedStyle(el, '::before')` kıyaslaması kapsam dışıdır. M1c/M2'de üretilen kutularla birlikte eklenecek.
- **Dinamik durum sözde-sınıfları (`:hover`, `:active`, `:focus`, `:visited`, `:checked`, `:disabled`) — *E5 karşılaştırma dışı*:** M1b'de her zaman `false` döner; başsız statik yüklemede etkileşim olmadığı için karşılaştırma dışıdır. Etkileşim M2/M3'te.
- **`@supports`, `@container`, iç içe 2+ seviye `@media`/`@layer`:** Temel `@media` (`screen`/`all`/`print`/`min-width`/`max-width`/`prefers-color-scheme`) ve `@layer` desteklenir; `@supports` ve `@container` M2'de.
- **Form kontrolü UA stilleri (`<input>`, `<button>`, `<select>`):** Varsayılan `13.33px` / `Arial` / sistem kenarlık renkleri şimdilik sadeleştirilmiş (Wikipedia'da kalan <%0,4 farkın ana kaynağı).
- **Layout-bağımlı `width`/`height` used value:** `getComputedStyle`'da blok elemanlar için çözülen piksel boyutları M1c layout motoruyla gelecek.
