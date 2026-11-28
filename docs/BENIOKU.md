# Quill — paket

Bu paket, Quill tarayıcısının tasarım belgesini ve arayüz tasarımını içerir. Henüz kod yok; ilk hedef M0.

## İçerik

| Yol | Ne |
|---|---|
| `quill-monograf.md` | Monograf 0.1.2: tezler, kilitli ilkeler, mimari, kararlar, deneyler, açık sorular, kaynaklar. Diyagramlar mermaid. |
| `tasarim/onizleme/*.png` | Arayüz ekranlarının görüntüleri (1280×800, 2x). |
| `tasarim/kaynak/*.dc.html` | Ekranların kaynağı (Claude Design tuvalinden). Düz HTML/CSS; `<x-dc>`, `<helmet>` ve `support.js` tuvale özgüdür, tarayıcıda açmak için bunları yok saymak yeterli. |
| `tasarim/kaynak/canvas.json` | Tuval düzeni. |

Ekranlar:

| Platform | Dosya | Gösterdiği |
|---|---|---|
| macOS (AppKit) | `Main` | Ana pencere, açık tema |
| | `Komut` | Satır açık (⌘L): sayfalar, komutlar, arama |
| | `Baski` | Bellek baskısı: sekme diske iner, alttan bildirim |
| | `Kenar` | Koyu tema, modların kenar notları |
| Linux (GTK4) | `GtkMain` | Ana pencere, GtkHeaderBar |
| | `GtkHokka` | Koyu tema, hokka GtkPopover açık |
| Windows 11 (WinUI 3) | `WinMain` | Ana pencere, Mica |
| | `WinBaski` | Koyu tema, bellek baskısı InfoBar |

## Ajan için notlar

- **Önce monografı oku.** Özellikle §1 (kilitli ilkeler), §5 (indeksli DOM, kuşaklı tutamaç), §12 (yol haritası), §14 (açık sorular) ve §16 (doğrulanmamış iddialar).
- **İlk hedef M0:** diskten HTML oku → Goose ile tokenize et → indeksli DOM'a yükle → ağacı ve metni terminale bas. Pencere, JS ve ağ yok.
- **Önerilen repo düzeni (`quill-browser`):** `core/` (Goose: `html/`, `dom/`), `shell/` (`macos/`, `gtk/`, `win/`), `bench/` (`e1-chromium/`, `e2-dom-churn/`), `tests/` (html5lib-tests tokenizer vakaları), `docs/`.
- **İlk iş:** Goose'u kur ve thread başlatan küçük bir programı `goose run` (TinyCC) ile çalıştır. Monograftaki en kritik açık soru (§8, TinyCC ve thread-local storage) böylece doğrudan cevaplanır.
- **Goose sözdizimini tahmin etme.** Goose yeni bir dil; kodu dilin README'si, tutorial'ı ve örnekleri açıkken yaz: https://github.com/aardappel/goose
- **Tokenizer doğruluğu** html5lib-tests'in tokenizer vakalarıyla ölçülür, kendi testleriyle değil.
- **Arayüz M1'de** başlar: önce macOS. Çekirdek sayfayı CPU'da bir bitmap'e çizer, kabuk ekrana koyar; GPU daha sonra. Kabuklar callback'leri bir olay kuyruğuna yazan ince köprülerdir (Goose'da function pointer yok).
- **Programlama felsefesi:** wu wei. Az kod, az bağımlılık, düşük kaynak tüketimi; yalnızca gerektiği kadar karmaşıklık. Her karmaşıklık bellek ölçümüyle gerekçelendirilir (İ8).
