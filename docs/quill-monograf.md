# Quill: Bırakmayı Bilen Tarayıcı

**Araştırma monografı ve mimari tasarım belgesi.**
Yazar: Yusuf Ali Karaca (ddawnlll) · Tarih: 29 Kasım 2026 · Sürüm: 0.1.3 (taslak) · Repo adı: `quill-browser`

**0.1.3'teki değişiklikler:** Adım 1 araç zinciri ve TinyCC testi (macOS M3 Pro, Goose commit `96bc6e2d0efaa1dd87ec1b645d9f6a799590c242`) sonuçları işlendi. TinyCC'nin thread-local storage kısıtı hem canlı testle hem de Goose'un `docs/command_line.md` belgesiyle `DOĞRULANDI` (§8, §16). `goose build --shared` ve `export fn` desteğinin bu sürümde zaten mevcut olduğu saptandı; Yol A'dan `goose#63` bağımlılığı kaldırıldı (§8). §14'te 1. ve 5. açık sorular kapatıldı; mod sistemi kararı M4'e ertelendi.

**0.1.2'deki değişiklikler:** Dış bir incelemeden gelen karşı argümanlar işlendi. JS referansları için kuşaklı tutamaç (generational handle) karar oldu (§5). "Diskte" hali, JS'siz bir DOM uykusu olarak yeniden tanımlandı (§6). TinyCC'nin thread-local storage kısıtı yüksek öncelikli açık soru olarak eklendi ve mod sistemi için iki çıkış yolu yazıldı (§8). QuickJS hız kanıtı ve takılabilir JS motoru arayüzü eklendi (§9). MSE için sıfır kopya video hattı (§10), libdatachannel için C callback köprüsü (§10a) ve ağ katmanı için yedek plan (§10) eklendi. İsim çakışması not edildi. Doğrulanamayan iddialar ayrı bir bölümde tutuldu (§16).

**0.1.1'deki değişiklikler:** WebRTC ve WebAssembly reddedilenlerden çıkarıldı ve kapsama alındı (§10a). WASM için WAMR, WebRTC için libdatachannel seçildi. Goose ile yazılacak bir WASM interpreter'ı yol haritasına eklendi. "Ne import edilir, ne yazılır" kuralı tanımlandı. Mimari diyagramı, yol haritası, reddedilenler, açık sorular ve kaynaklar güncellendi.

> Sadelik bir amaç değil, doğallığın sonucudur.
> Az kod, az bağımlılık, düşük kaynak tüketimi. Yalnızca gerektiği kadar karmaşıklık.

---

## Belge durumu ve okuma kuralı

> **ÖN-DENEYSEL / KANITA BAĞLI.** Bu belge, Quill'in Chromium'dan, Firefox'tan ya da Ladybird'den daha az bellek kullandığını iddia etmez. Henüz tek satır kod yazılmadı, tek bir ölçüm alınmadı. Amaç; kaynağı olan bilgileri, tasarım varsayımlarını ve deneyle doğrulanması ya da çürütülmesi gereken önermeleri birbirinden ayırmaktır.

> **İsim notu.** "Quill", npm'de `quill` adıyla yayınlanan, BSD-3 lisanslı ve çok bilinen bir zengin metin editörünün adıdır [27]. Karışıklığı önlemek için repo ve paket adı `quill-browser` olarak kullanılır. Kamuya açılmadan önce isim yeniden değerlendirilebilir.

Her iddia aşağıdaki etiketlerden birini taşır:

| Etiket | Anlamı |
|---|---|
| `LİTERATÜR` | Dış bir kaynakla desteklenen, sınırları belli bir iddia |
| `TASARIM_ÇIKARIMI` | Test edilebilir bir mühendislik çıkarımı |
| `GEÇİCİ_KARAR` | Geri alınabilir bir karar |
| `KİLİTLİ_İLKE` | Değiştirilmesi projenin kimliğini değiştiren kural |
| `AÇIK_SORU` | Henüz cevabı olmayan soru |
| `REDDEDİLEN` | İlk sürümün dışında bırakılan seçenek |
| `DOĞRULANMADI` | Dış kaynaktan gelen ama henüz birincil kaynakla doğrulanmamış iddia |

---

## Özet

Modern tarayıcılar çok bellek kullanır. Yaygın açıklama "C++ ile yazıldıkları için" ya da "JavaScript yavaş olduğu için" gibi dil merkezli açıklamalardır. Bu monograf farklı bir tez öne sürer: **tarayıcı belleğinin büyük kısmı dilden değil, politikadan gelir.** Neyi tuttuğun, neyi kopyaladığın, neyi önceden yüklediğin ve neyi asla bırakmadığın.

Quill bu teze dayanan bir tarayıcı tasarımıdır. Tek bir ilkeden türetilir: **varsayılan hal bırakmaktır.** Bu ilke; JIT'siz bir JavaScript motorunu, yalnızca görünen sekmenin yaşadığı bir sekme modelini, sabit bir bellek bütçesini, tek dizide tutulan indeksli bir DOM'u ve tarayıcının parçası olarak derlenen modları doğurur.

Çekirdek dil olarak **Goose** seçilmiştir. Bunun sebebi "en güvenli seçenek" olması değil, bellek hakkındaki sorusunun Quill'in sorusuyla aynı olmasıdır: *bellek dağınık olmak zorunda mı?*

---

## Problem tanımı

### Yanlış sorulan soru

> "Hangi dille yazarsam tarayıcı daha az RAM yer?"

Bu soru, tarayıcı belleğinin tarayıcının kendi kodundan geldiğini varsayar. Oysa `LİTERATÜR` olarak, sayfaların kendisi belleğin çoğunu tüketir: JavaScript heap'i tipik olarak toplam tarayıcı belleğinin büyük bir kısmını, çoğu zaman yarısından fazlasını oluşturur [1]. Dil, yalnızca motorun kendi veri yapılarını (DOM düğümleri, stiller, layout kutuları) etkiler.

### Quill'in sorusu

> "Tarayıcı neyi tutmak **zorunda**? Geri kalan her şeyi bırakabilir mi, ve bırakırken Discord ile YouTube hâlâ çalışır mı?"

### Başarı ve başarısızlık ölçütleri

Başarı güzel bir mimari çizim değildir. Başarı, **tek bir sayıdır**:

> **Bellek sözleşmesi:** Discord + YouTube + 10 arka plan sekmesi açıkken Quill'in toplam belleği, aynı makinede aynı senaryoyu çalıştıran **politikalı Chromium**'un (JIT kapalı, kısıtlı süreç havuzu, site izolasyonu kapalı, içerik engelleme açık — bkz. §11 E1) ölçülen değerinin belirli bir oranının altında kalmalıdır. Karşılaştırma ölçütü varsayılan değil, **politikalı Chromium**'dur; böylece Quill yalnızca politika değişikliğiyle zaten kazanılabilecek payı kendine yazmaz, çekirdek mimarisinin gerçek katkısını kanıtlar.

- Oranın kendisi `AÇIK_SORU`'dur ve Deney E1'den (bkz. §11) sonra belirlenir.
- Kullanıcı tarafından hissedilen yükleme süresi Chromium'a göre belirgin şekilde kötüleşmemelidir. Eşik `AÇIK_SORU`.
- **Başarısızlık da bilgidir.** İndeksli DOM, Discord gibi saatlerce açık kalan sayfalarda parçalanıyorsa bu belgelenir ve tasarım değişir. Bir fikir ölçüm karşısında kaybediyorsa, fikir gider.

---

## 1. Anayasa: Quill'in kilitli ilkeleri

Aşağıdaki ilkeler `KİLİTLİ_İLKE` olarak işaretlidir. Bunlardan birini değiştiren bir öneri, yeni bir sürüm değil yeni bir projedir.

| # | İlke | Anlamı |
|---|---|---|
| **İ1** | **Varsayılan hal bırakmaktır.** | Bir şeyi bellekte tutmak gerekçe ister, bırakmak istemez. |
| **İ2** | **Yaşayan tek şey görünen şeydir.** | Tam canlı olan yalnızca öndeki sekmedir. İstisnalar açıkça işaretlenir. |
| **İ3** | **Bellek bir sözleşmedir, sonuç değil.** | Tarayıcının bir toplam bütçesi vardır ve bu bütçe kullanıcıya görünür. Kıyas ölçütü varsayılan değil, **politikalı Chromium**'dur. |
| **İ4** | **En hızlı kod, çalışmayan koddur.** | Reklam, izleyici ve spekülatif yükleme hiç başlamaz. |
| **İ5** | **RAM çalışma alanıdır, depo değil.** | Önbellekler diske gider. RAM'de yalnızca şu an kullanılan durur. |
| **İ6** | **Veri bitişiktir.** | Pointer yerine indeks, dağınık nesne yerine dizi. |
| **İ7** | **Kişiselleştirme koddur.** | Eklenti değil mod: kaynak olarak gelir, tarayıcının içine derlenir. |
| **İ8** | **Her karar ölçülür.** | Bellek sözleşmesine katkısı ölçülmemiş hiçbir karmaşıklık kalıcı değildir. |

İlkelerin birbirinden nasıl türediği:

```mermaid
flowchart TD
    I1["İ1 · Varsayılan hal bırakmaktır"]
    I1 --> I2["İ2 · Yaşayan tek şey görünen şeydir"]
    I1 --> I4["İ4 · En hızlı kod çalışmayan koddur"]
    I1 --> I5["İ5 · RAM çalışma alanıdır"]
    I1 --> I6["İ6 · Veri bitişiktir"]
    I2 --> I3["İ3 · Bellek bir sözleşmedir"]
    I5 --> I3
    I4 --> I7["İ7 · Kişiselleştirme koddur"]
    I3 --> I8["İ8 · Her karar ölçülür"]
    I6 --> I8
    I7 --> I8
```

---

## 2. Bellek nereye gidiyor?

Quill'in tasarımı, bugünkü tarayıcıların belleği nereye harcadığını anlamakla başlar. Altı katman vardır:

```mermaid
flowchart TB
    subgraph SAYFA["Sayfanın kararı · tarayıcı küçültemez"]
        A["1 · JavaScript heap'i<br/>React ağacı, sohbet geçmişi, önbellekler"]
    end
    subgraph POLITIKA["Tarayıcının politikası · Quill burada savaşır"]
        direction LR
        B["2 · Güvenlik kopyaları<br/>site başına süreç"]
        C["3 · JIT katmanları<br/>aynı kod birkaç kez"]
        D["4 · Pikseller<br/>çözülmüş resim, GPU, video"]
        E["5 · Spekülasyon<br/>ön yükleme, eklentiler"]
    end
    subgraph DIL["Motorun verisi · dil burada önemli"]
        F["6 · DOM, stil, layout"]
    end
    SAYFA ~~~ POLITIKA ~~~ DIL
```

**Katman 1, sayfanın kendi kararı.** `LİTERATÜR`: Bir çöp toplayıcılı heap'te limit düşürüldükçe bellek azalır ama çöp toplama daha sık çalışır; bu bir takastır [1]. Tarayıcı, sayfanın tuttuğu nesneleri silemez. Yalnızca heap limitini ve arka plandaki sekmelerin yaşamını kontrol edebilir.

**Katman 2, güvenlik kopyaları.** `LİTERATÜR`: Chrome, Spectre sonrası Site Isolation ile her renderer sürecini tek bir sitenin belgeleriyle sınırlar ve siteler arası iframe'leri ayrı süreçlere koyar [2]. Sekmeler veri paylaşamadığı için render için gereken veri yapıları her sekmeye kopyalanır [3]. Bir YouTube gömmesi ya da bir reklam iframe'i, kendine ait bir JS motoru demektir.

**Katman 4, pikseller.** `TASARIM_ÇIKARIMI`: 4000×3000'lik bir fotoğraf RGBA olarak çözüldüğünde 4000 × 3000 × 4 = 48 MB yer kaplar. Ekranda 400 piksellik bir küçük resim olarak gösterilse bile.

**Katman 5, spekülasyon.** `LİTERATÜR`: Her eklenti ayrı bir süreç başlatır, Chrome sayfaları agresif şekilde önceden yükler ve birçok sayfa açık kaldıkça bellek sızdırır [4].

**Sonuç** (`TASARIM_ÇIKARIMI`): Dil seçimi yalnızca altıncı katmana dokunur. Quill'in kazancının büyük kısmı 2–5. katmanlardaki politikalardan gelmelidir. Goose'un gerçek katkısı altıncı katmandadır ve orada da önemlidir (bkz. §5).

---

## 3. Kanıt denetimi: JIT kararı

`GEÇİCİ_KARAR`: **Quill, JavaScript'i JIT olmadan, yalnızca interpreter ile çalıştırır.**

### Mevcut kanıt

| Kaynak | Bulgu | Etiket |
|---|---|---|
| Microsoft Edge, "Super Duper Secure Mode" | Microsoft'a göre bu modu kullananlar günlük gezintide farkı nadiren fark ediyor [5]. | `LİTERATÜR` |
| Aynı deney, Microsoft'un ölçümleri | Sayfa yükleme sayfaya göre %9,5 iyileşmeden %16,9 kötüleşmeye kadar değişti. Bellek kullanımı -%2,3 ile +%4,6 arasında oynadı [6]. | `LİTERATÜR` |
| Malwarebytes, SunSpider ölçümü | JIT açıkken JavaScript yürütmesi 1,88 kat daha hızlı [7]. | `LİTERATÜR` |
| Edge güvenlik ekibi | JIT'i kapatmak, düzeltilmesi gereken V8 hatalarının kabaca yarısını ortadan kaldırıyor [8]. | `LİTERATÜR` |
| Apple Lockdown Mode | JIT gibi karmaşık web teknolojileri, kullanıcı güvendiği bir siteyi hariç tutmadıkça kapalı [9]. | `LİTERATÜR` |
| Lockdown Mode benchmark'ları | JIT kapalıyken benchmark'larda performans %95'e varan oranda düşüyor [10]. | `LİTERATÜR` |

### Dürüst okuma

```mermaid
flowchart LR
    J["JIT'i kapatmak"] --> S["Güvenlik<br/>V8 hatalarının ~yarısı gider"]
    J --> K["Sadelik<br/>çalışma anında makine kodu üretilmez"]
    J --> H["Hız<br/>JS hesabı ~2 kat yavaş"]
    J --> R["Bellek<br/>Edge ölçümünde etkisi küçük"]
    style S fill:#E1F5EE,stroke:#0F6E56
    style K fill:#E1F5EE,stroke:#0F6E56
    style H fill:#FAECE7,stroke:#993C1D
    style R fill:#F1EFE8,stroke:#5F5E5A
```

Bu tablo, kararı yeniden yorumlamayı gerektirir. Edge'in ölçümünde JIT'i kapatmak belleği anlamlı ölçüde azaltmadı. **JIT'siz çalışmak bir bellek kararı değil, bir güvenlik ve sadelik kararıdır.** Bellekteki kazanç, JIT'i kapatmaktan değil, JIT'e hiç ihtiyaç duymayan küçük bir motor seçmekten gelir (bkz. §9).

**Benchmark ile his arasındaki fark.** Sentetik benchmark'larda %95'e varan düşüş görülürken, kullanıcıların günlük gezintide farkı nadiren hissetmesi çelişki değildir. Discord ve YouTube arayüzünde vaktin çoğu ağı beklemekle, DOM'u güncellemekle ve video çözmekle geçer. Ağır JS hesabı nadirdir.

`AÇIK_SORU`: Figma, tarayıcı oyunları ve ağır WebAssembly kullanan sitelerde JIT'siz Quill kullanılabilir mi? İlk sürümde bu sitelerin kötü çalışması kabul edilir. Mimari, ileride site bazında hafif bir JIT katmanı eklemeye kapıyı kapatmamalıdır.

---

## 4. Mimari

```mermaid
flowchart TB
    subgraph MOD["Modlar · Goose kaynak kodu"]
        M1["Reklam modu<br/>on_request"]
        M2["Tuş modu<br/>on_key"]
        M3["Tema modu<br/>on_page_ready"]
    end
    subgraph CORE["Quill çekirdeği · Goose"]
        C1["İndeksli DOM"]
        C2["Stil ve layout"]
        C3["Sekme yaşam döngüsü"]
        C4["HTML ve CSS parserları"]
        C5["Bellek bütçesi"]
    end
    subgraph NET["Ağ · gslib (M2'den itibaren)"]
        N1["HTTP, TLS, WebSocket, QUIC"]
    end
    subgraph C["C katmanı · hazır kütüphaneler"]
        X1["QuickJS-ng<br/>JS motoru"]
        X2["Font ve resim çözücüler"]
        X3["WAMR<br/>WASM · tembel yüklenir"]
        X4["libdatachannel<br/>WebRTC · tembel yüklenir"]
    end
    OS["macOS · Metal, VideoToolbox, ses işleme"]
    MOD -->|"tek program olarak derlenir"| CORE
    CORE --> NET
    CORE -->|"extern fn"| C
    C --> OS
    NET --> OS
```

### Neden Goose?

`LİTERATÜR` (projenin kendi beyanları) [11]:

- Goose'da heap yoktur. Her dinamik değer, derleyicinin yönettiği veri stack'lerinde yaşar ve scope bitince serbest kalır. Allocator, çöp toplayıcı, referans sayacı ve yıkıcı fonksiyon yoktur.
- Bellek güvenlidir. Yaşam süresi açıklamaları ve `unsafe` blokları olmadan, derleyici referansların işaret ettikleri veriden uzun yaşamasını engeller. Dizi erişimleri sınır kontrollüdür.
- Tek bir C dosyasına derlenir, `extern fn` ile C çağırabilir ve içinde gömülü bir TinyCC backend'i vardır.
- Projenin benchmark özeti, tepe bellek kullanımını geometrik ortalamada idiomatik C++'tan yaklaşık 1,95 kat, en iyi güvenli Rust'tan yaklaşık 1,25 kat düşük olarak raporluyor.

`AÇIK_SORU` (bilinen sınırlar): Goose yenidir. Yalnızca bütün programı birlikte derler, escaping closure ve function pointer desteklemez. Bu sınırlar Quill'in tasarımını doğrudan şekillendirir (bkz. §5 ve §8).

### Neden Zig değil?

`REDDEDİLEN`: Zig'in açık allocator'ları Quill'in arena tasarımına iyi uyar ve C ile birlikte çalışması kusursuzdur. Yine de reddedildi. Nedenleri:

1. Goose'un sorusu ("bellek dağınık olmak zorunda mı?") Quill'in sorusuyla aynıdır.
2. Yıllarca sürecek bir projede dili sevmek bir mühendislik gereksinimidir.
3. Kaçış kapısı zaten var: Goose C'ye derlendiği için zorlanılan her parça C ile yazılabilir ve sonra Goose'a geri taşınabilir.

---

## 5. Bellek modeli: indeksli DOM

Goose'a inanmanın sebebi bu bölümdedir.

### Klasik motor ile Quill

```mermaid
flowchart TB
    subgraph KLASIK["Klasik motor · dağınık heap"]
        direction TB
        k1(("düğüm")) -->|"8 bayt"| k2(("düğüm"))
        k2 -->|"8 bayt"| k3(("düğüm"))
        k1 -->|"8 bayt"| k4(("düğüm"))
        k4 -->|"8 bayt"| k5(("düğüm"))
    end
    subgraph QUILL["Quill · tek bitişik dizi"]
        direction LR
        q0["0"] --- q1["1"] --- q2["2"] --- q3["3"] --- q4["4"] --- q5["5"]
    end
    KLASIK ~~~ QUILL
```

| Özellik | Klasik motor | Quill |
|---|---|---|
| Düğümün yeri | Heap'in rastgele bir yeri | Dizideki bir sıra |
| Bağlantı boyutu | 8 bayt pointer | 4 bayt indeks (`u32`) |
| Allocation sayısı | Düğüm başına bir | Belge başına bir |
| CPU önbelleği | Sıradaki düğüm uzakta | Sıradaki düğüm yanında |
| Sayfa kapanınca | Düğümler tek tek serbest bırakılır | Dizi tek hamlede gider |

`TASARIM_ÇIKARIMI`: Bu model Goose'un doğasına uyar. Goose "her veri stack'inde en fazla bir büyüyebilen değer" kuralıyla çalışır [11]. Bir belgenin bütün düğümleri tek bir büyüyebilen dizidir.

### Düğüm düzeni

```text
Düğüm (hedef: 32 bayt)
┌──────────┬──────────┬──────────┬──────────┬──────────┬──────────┐
│ parent   │ first    │ next     │ tag      │ style    │ text/    │
│ u32      │ child u32│ sibl u32 │ u16      │ u32      │ attr u32 │
└──────────┴──────────┴──────────┴──────────┴──────────┴──────────┘
  Stringler ayrı bir tekilleştirilmiş havuzda, stiller paylaşılan bir tabloda.
```

`GEÇİCİ_KARAR`: Düğüm başına 32 bayt hedeflenir. Etiket adları ve özellik adları tekilleştirilir (interning). Aynı hesaplanmış stile sahip elemanlar tek bir stil kaydını paylaşır.

`GEÇİCİ_KARAR` (sıfır-kopya bedeli): Akış halinde tokenizer entity/normalizasyon içermeyen metin ve öznitelik değerlerini kopyalamadan doğrudan ham girdi tamponuna `(offset, len)` ile işaret edebilir. Bu yaklaşımın bedeli, bu dilimler kullanıldığı sürece **girdi tamponunun sayfanın ömrü boyunca bellekte kalmasıdır** (ya da tree builder yalnızca canlı metinleri `text_buf`'a kopyalayıp girdi tamponunu parse biter bitmez bırakır). Hangisinin gerçek sayfalarda daha az RSS ürettiği M1/M2'de ölçülerek kesinleştirilir.

### Asıl zor problem: uzun yaşayan sayfalar

Discord sekmesi saatlerce açık kalır ve sürekli düğüm ekleyip siler. Dizi temiz kalmazsa delikler birikir.

```mermaid
flowchart LR
    A["Düğüm silinir"] --> B["İndeksi boş listeye eklenir"]
    B --> C["Yeni düğüm boş listeden alınır"]
    C --> D{"Boşluk oranı<br/>eşiği aştı mı?"}
    D -->|"hayır"| A
    D -->|"evet, sekme boştayken"| E["Sıkıştırma<br/>diziyi yeniden paketle,<br/>indeksleri güncelle"]
    E --> A
```

### JS referansları: kuşaklı tutamaç

`GEÇİCİ_KARAR` (0.1.2): JS tarafı DOM düğümüne doğrudan dizi indeksiyle değil, 64 bitlik bir **kuşaklı tutamaçla** (generational handle) bağlanır. Bu yöntem, oyun motorlarındaki ECS sistemlerinde ve Rust'taki SlotMap gibi arena kütüphanelerinde yaygın olarak kullanılan, çözülmüş bir yöntemdir.

```text
JS sarmalayıcısı (QuickJS-ng opaque)      Sabit slot tablosu             Bitişik DOM dizisi
┌──────────────────────────────┐        ┌────────┬────────────┐       ┌───┬───┬───┬───┐
│ slot_id: u32 │ generation: u32│ ─────▶ │ gen    │ dense_index│ ────▶ │ 0 │ 1 │ 2 │ 3 │
└──────────────────────────────┘        └────────┴────────────┘       └───┴───┴───┴───┘
```

```mermaid
flowchart LR
    A["Sıkıştırma<br/>düğüm 7 → 3'e taşındı"] --> B["slot_to_dense tablosunda<br/>tek 4 baytlık güncelleme"]
    B --> C["JS nesnelerine<br/>hiç dokunulmaz"]
    D["Silinmiş düğümün slotu<br/>yeniden kullanıldı"] --> E["generation artar"]
    E --> F["Eski tutamaç<br/>generation uyuşmazlığı → geçersiz"]
```

- Sıkıştırma sırasında yalnızca tablodaki hedef indeks güncellenir; JS nesneleri olduğu gibi kalır.
- Silinmiş bir düğümün slotuna yeni düğüm geldiğinde oluşabilecek ABA hatası, generation karşılaştırmasıyla yakalanır.
- Bedeli: her JS→DOM erişiminde bir dolaylama. E2 bu bedeli ölçer.

`REDDEDİLEN`: Yalnızca JS referansı olmayan düğümleri taşımak. Discord gibi sayfalarda JS'in tuttuğu düğüm oranı yüksek olabilir ve dizi yine parçalanır.

---

## 6. Sekme yaşam döngüsü

`KİLİTLİ_İLKE` İ2'nin uygulaması.

```mermaid
stateDiagram-v2
    [*] --> Aktif: sekme açılır
    Aktif --> Donmuş: arka plana düşer
    Donmuş --> Aktif: kullanıcı döner
    Donmuş --> Diskte: süre doldu veya bütçe baskısı
    Diskte --> Aktif: kullanıcı döner, diskten yükle
    Diskte --> Atılmış: uzun süre dokunulmadı
    Atılmış --> Aktif: kullanıcı döner, yeniden yükle
    Aktif --> CanlıTut: kullanıcı işaretledi
    CanlıTut --> Aktif: işaret kaldırıldı
```

| Hal | JS çalışıyor mu? | Bellekte ne var? |
|---|---|---|
| **Aktif** | Evet | Her şey |
| **Canlı tut** | Evet, kısıtlı | DOM ve JS heap'i; pikseller atılmış |
| **Donmuş** | Hayır | DOM ve JS heap'i; pikseller ve stil önbellekleri atılmış |
| **Diskte** | Hayır | Hiçbir şey; DOM, kaydırma ve form durumu diskte. JS heap'i atılmış |
| **Atılmış** | Hayır | Yalnızca URL ve başlık |

`GEÇİCİ_KARAR`: Discord gibi arka planda bildirim alması gereken siteler kullanıcı tarafından **canlı tut** olarak işaretlenir. İstisna açık bir seçimdir, varsayılan değildir.

### "Diskte" hali: JS'siz DOM uykusu

0.1.1'de açık soru olan "QuickJS-ng heap'i diske yazılabilir mi?" sorusunun cevabı prensipte **hayır**dır. Closure'lar, bekleyen Promise'ler, host nesneleri ve C pointer'ları içeren canlı bir JS heap'i serileştirilemez. İndeksli DOM ise tam tersine, bitişik ve konumdan bağımsız olduğu için diske tek parça halinde yazılıp geri okunabilir (`TASARIM_ÇIKARIMI`).

`GEÇİCİ_KARAR` (0.1.2): "Diskte" hali yalnızca DOM'u ve görsel durumu saklar. JS saklanmaz, yeniden başlatılır.

```mermaid
sequenceDiagram
    participant K as Kullanıcı
    participant Q as Quill
    participant D as Disk
    participant J as QuickJS-ng
    Q->>D: Uyku · DOM + kaydırma + form durumu
    Q->>J: JS heap'ini at
    K->>Q: Sekmeye döner
    D->>Q: DOM tek parça okunur
    Q->>K: Sayfa anında çizilir (donmuş görünüm)
    Q->>J: Sayfanın JS'i arka planda yeniden başlar
    J->>Q: Sayfa canlanır, etkileşim açılır
```

Kullanıcı sekmeye döndüğünde sayfayı **anında** görür; etkileşim, JS yeniden başladığında açılır. Kesintisiz çalışması gereken siteler (Discord) zaten **canlı tut** olarak işaretlidir ve bu hale hiç düşmez.

`REDDEDİLEN`: Tam JS heap snapshot'ı için QuickJS-ng'yi WASM içinde çalıştırmak (quickjs-wasi yaklaşımı) ya da snapshot destekleyen başka bir motora (Moddable XS) geçmek. İkisi de bir özellik için bütün JS katmanının hızını ya da sadeliğini feda eder.

`AÇIK_SORU`: JS yeniden başladığında, sayfanın kendi kodu DOM'u baştan kurarsa diskten okunan DOM ile çakışır. Donmuş görünüm yalnızca bir "ekran görüntüsü" olarak mı kullanılmalı, yoksa sayfaya devredilebilir mi? Deney E4.

### Bellek bütçesi

`KİLİTLİ_İLKE` İ3: Tarayıcının bir toplam tavanı vardır. Tavana yaklaşıldığında, en uzun süredir dokunulmayan sekme bir alt hale iner.

```mermaid
flowchart LR
    B["Toplam bellek<br/>tavana yaklaştı"] --> S["En uzun süredir<br/>dokunulmayan sekmeyi bul"]
    S --> D["Bir alt hale indir<br/>Aktif → Donmuş → Diskte → Atılmış"]
    D --> C{"Tavanın<br/>altında mı?"}
    C -->|"hayır"| S
    C -->|"evet"| OK["Dur"]
```

---

## 7. Süreç modeli

`GEÇİCİ_KARAR`: Site başına süreç yerine sabit bir havuz kullanılır.

```mermaid
flowchart LR
    subgraph P1["Süreç 1 · hassas"]
        a["Giriş sayfaları"]
        b["Bankalar"]
    end
    subgraph P2["Süreç 2 · genel"]
        c["Discord"]
        d["YouTube"]
        e["Diğer her şey"]
    end
    UI["Quill arayüzü · native"] --- P1
    UI --- P2
```

**Bu bir güvenlik takasıdır ve gizlenmez.** Chrome'un Site Isolation'ı Spectre sınıfı saldırılara karşı tasarlanmıştır [2]. Quill bu korumanın bir kısmından bilinçli olarak vazgeçer. Kullanıcı, ayarlarda bu takası açık bir dille görür ve isterse site başına izolasyonu açabilir.

`REDDEDİLEN`: Varsayılan olarak site başına süreç. Gerekçe: sayfada yüklenen her siteler arası iframe ayrı bir süreç ve ayrı bir JS motoru demektir.

---

## 8. Mod sistemi

`KİLİTLİ_İLKE` İ7: Quill'de eklenti yoktur, mod vardır. Chrome'da eklenti dışarıdan takılan bir misafirdir: ayrı süreçte yaşar, mesajlaşarak konuşur. Quill'de mod, tarayıcının kendisinin bir parçasıdır.

### Üç katman

| Katman | Dil | Örnek | Maliyet |
|---|---|---|---|
| **Stil modu** | CSS | Karanlık tema, site görünümü | Sıfıra yakın |
| **Sayfa modu** | JS | Userscript | Sayfanın kendi motorunda çalışır, ek motor yok |
| **Çekirdek modu** | Goose | Reklam engelleme, tuş atamaları, arayüz | İçeriye derlenir, doğrudan çağrı |

### Derleme akışı

> ✓ **DOĞRULANDI (0.1.3).** Goose commit `96bc6e2d0efaa1dd87ec1b645d9f6a799590c242` (`goose v2026.4-98-g96bc6e2d`, macOS M3 Pro, Apple `clang 17.0.0`) üzerinde test edildi ve Goose'un `docs/command_line.md` (§2) belgesinden doğrulandı [28]. `goose run` (TinyCC), thread başlatan programları şu hata ile reddediyor:
>
> ```text
> JIT mode does not support threads yet (TinyCC cannot place thread-local storage in an in-memory run); compile with -o and a C compiler instead
> ```
>
> Aynı program `goose build` (clang) ile sorunsuz derlenip çalışıyor. Ayrıca `docs/command_line.md` (§2) TinyCC'nin optimizasyon yapmadığını da doğruluyor. Dolayısıyla 0.1.1'deki TinyCC ile açılışta derleme akışı geçersizdir. Mod sistemi yönü (Yol A / Yol B) **M4'e kadar ertelendi**; M0'ı etkilemez.

0.1.1'deki (geçersiz kılınan) akış:

```mermaid
sequenceDiagram
    participant K as Kullanıcı
    participant Q as Quill
    participant G as Goose derleyicisi
    participant T as TinyCC
    K->>Q: Quill'i başlatır
    Q->>Q: Modlar değişti mi?
    alt değişmedi
        Q->>Q: Önbellekteki derlenmiş hali kullan
    else değişti
        Q->>G: Çekirdek ve modlar, tek program
        G->>T: Tek C dosyası
        T->>Q: Bellekte çalışan makine kodu
    end
    Q->>K: Tarayıcı hazır
```

TinyCC kısıtı doğrulandığı için iki çıkış yolu açık (karar M4'te verilecek):

```mermaid
flowchart TB
    K["TinyCC kısıtı DOĞRULANDI (0.1.3)"]
    K --> A["Yol A · Çekirdek önceden derlenir<br/>clang ile, bir kez"]
    K --> B["Yol B · Modlar WASM olarak çalışır<br/>WAMR içinde"]
    A --> A1["goose build --shared + export fn<br/>bu sürümde mevcut"]
    B --> B1["Kum havuzunda çalışır,<br/>derleme maliyeti küçük,<br/>WAMR zaten Quill'in içinde"]
```

| | Yol A · önceden derlenmiş çekirdek | Yol B · WASM modları |
|---|---|---|
| Hız | Native | WAMR interpreter hızında; ağır modlarda Fast JIT |
| Güvenlik | Mod tam yetkili | Mod kum havuzunda, yalnızca hook'lara erişir |
| Bağımlılık | Yok (`goose build --shared` + `export fn` + `--header` mevcut, `docs/command_line.md` §3) | WAMR (§10a) |
| Mod dili | Goose | Goose → C → WASM (clang ile) ya da WASM'a derlenen herhangi bir dil |

`TASARIM_ÇIKARIMI`: Yol B, İ7'yi ("kişiselleştirme koddur") bozmadan hata yalıtımı sorununu da çözer: bir modun sonsuz döngüsü, WASM yakıt sayacı (fuel) ya da zaman bütçesiyle kesilebilir. Kısıt doğrulanırsa varsayılan tercih Yol B'dir.

`TASARIM_ÇIKARIMI`: Goose'un function pointer desteklememesi burada avantaja dönüşür. Derleyici hangi modun hangi hook'u kullandığını derleme anında bilir ve doğrudan çağrı üretir. Callback tablosu yoktur. Kullanılmayan bir hook'un maliyeti sıfırdır.

### Hook'lar

`GEÇİCİ_KARAR`: Hook sayısı az ve açık tutulur.

| Hook | Ne yapar? |
|---|---|
| `on_request` | İsteği engelle ya da değiştir |
| `on_page_ready` | Sayfaya CSS veya JS enjekte et |
| `on_key` | Tuş atamaları |
| `on_tab_state` | Sekme yaşam döngüsüne katıl |
| `ui_panel` | Arayüze bir parça ekle |

### Bedeller

- **Güven modeli:** Çekirdek modunun tam yetkisi vardır. Vim ve Emacs eklentilerinde olduğu gibi kaynağı okur, ona güvenirsin. Modlar kaynak olarak geldiği için her şey denetlenebilir.
- **Hata yalıtımı:** Goose'un bellek güvenliği bir modun tarayıcı belleğini bozmasını engeller. Sonsuz döngüyü engellemez. Her hook çağrısına bir zaman bütçesi konur.
- **Uyumluluk:** Chrome eklentileri çalışmaz. `REDDEDİLEN`: WebExtensions uyumluluğu.

`AÇIK_SORU`: Tarayıcı büyüdükçe bütün programı her mod değişikliğinde yeniden derlemek ne kadar sürer? Goose yalnızca bütün programı birlikte derlediği için [11] önbellekleme stratejisi kritiktir.

---

## 9. JavaScript motoru: QuickJS-ng

`GEÇİCİ_KARAR`: JS motoru olarak QuickJS-ng kullanılır.

`LİTERATÜR`:

- QuickJS küçük ve gömülebilir bir JavaScript motorudur. Modüller, asenkron generator'lar, proxy'ler ve BigInt dahil ES2023 spesifikasyonunun büyük kısmını destekler [12].
- Çöp toplama, bellek kullanımını azaltmak ve deterministik davranış için döngü temizlemeli referans sayımıyla yapılır [13].
- QuickJS-ng, uykuya geçen orijinal QuickJS'in aktif geliştirilen fork'udur ve MIT lisanslıdır [14].

**Neden uyuyor** (`TASARIM_ÇIKARIMI`):

```mermaid
flowchart LR
    Q["QuickJS-ng"] --> A["JIT yok<br/>→ §3 kararıyla uyumlu"]
    Q --> B["Referans sayımı<br/>→ bellek hemen geri döner"]
    Q --> C["Birkaç C dosyası<br/>→ Goose extern fn ile çağrılır"]
    Q --> D["MIT lisansı"]
```

Referans sayımı, Quill'in "varsayılan hal bırakmaktır" ilkesiyle örtüşür. Bellek, bir sonraki çöp toplama turunu beklemeden geri döner.

`AÇIK_SORU`: QuickJS-ng, Discord'un ve YouTube'un megabaytlarca JavaScript bundle'ını kabul edilebilir sürede çalıştırabilir mi? Bu, projenin en büyük teknik riskidir. Deney E3.

**Hız kanıtı.** `LİTERATÜR`: Bellard'ın kendi bench-v8 tablosunda Richards testinde orijinal QuickJS 777, V8 `--jitless` 1036 puan alır [29]; yani QuickJS, V8'in JIT'siz interpreter'ından bile yaklaşık 1,3 kat yavaştır. QuickJS-ng'nin orijinal QuickJS'ten de yavaş olduğuna dair ölçümler var [30]. Discord'un React tabanlı arayüzünde sanal DOM karşılaştırması saf JS'te koştuğu için, uzun kanallarda kaydırma ve ilk bundle açılışı en riskli anlardır (`TASARIM_ÇIKARIMI`).

**Güvenlik.** `TASARIM_ÇIKARIMI`: QuickJS-ng C ile yazılmıştır ve bellek güvenli değildir. Küçük kod tabanı, açıksız kod tabanı demek değildir. İnternetten gelen JS'i işleyen motor, Quill'in en büyük saldırı yüzeyidir.

### Takılabilir motor arayüzü

`GEÇİCİ_KARAR` (0.1.2): Quill çekirdeği JS motoruna doğrudan değil, dar bir arayüz üzerinden bağlanır. QuickJS-ng E3'te kaybederse, ya da ağır siteler için site bazında hafif JIT'li bir motor gerekirse (§3), çekirdek değişmeden motor değiştirilebilir.

```mermaid
flowchart LR
    CORE["Quill çekirdeği"] --> IF["JS motoru arayüzü<br/>eval · çağır · DOM köprüsü · GC kancaları"]
    IF --> Q["QuickJS-ng<br/>varsayılan"]
    IF -.-> X["Başka bir motor<br/>E3 kaybederse"]
    IF -.-> H["Hafif JIT'li motor<br/>site bazında, ağır siteler"]
```

---

## 10. Web platformu: dürüst kapsam

"Discord ve YouTube çalışır" demek, web platformunun büyük bir kısmını gerçekleştirmek demektir:

| Özellik | Gereken site | Quill'deki kaynağı | Durum |
|---|---|---|---|
| Modern JS | Hepsi | QuickJS-ng | `AÇIK_SORU` (performans) |
| WebAssembly | Bazı siteler | WAMR, sonra Goose interpreter'ı | `GEÇİCİ_KARAR` (§10a) |
| CSS grid, flexbox | Hepsi | Quill çekirdeği | Yazılacak |
| WebSocket | Discord | gslib `websocket` [15] | M2 |
| HTTP/3, QUIC | YouTube | gslib `quic` [15] | M2 |
| Media Source Extensions | YouTube | VideoToolbox + IOSurface + Metal | `GEÇİCİ_KARAR` (§10) |
| WebRTC | Discord sesli sohbet | libdatachannel + macOS medya | `GEÇİCİ_KARAR` (§10a) |
| DRM (Widevine) | Netflix, ücretli filmler | Lisans gerektirir | `REDDEDİLEN` |

### YouTube: sıfır kopya video hattı

`TASARIM_ÇIKARIMI` (0.1.2): Apple Silicon'da MSE'den ekrana kadar video karesi kopyalanmadan taşınabilir.

```mermaid
flowchart LR
    A["SourceBuffer.appendBuffer<br/>fMP4 / WebM segmentleri"] --> B["Demux<br/>sıkıştırılmış kareler"]
    B --> C["VTDecompressionSession<br/>donanım medya motoru"]
    C --> D["IOSurface destekli<br/>CVPixelBuffer · NV12"]
    D --> E["CVMetalTextureCache<br/>Y ve UV düzlemleri"]
    E --> F["Metal shader<br/>NV12 → RGB, ekrana"]
```

IOSurface, Apple Silicon'ın birleşik belleğinde CPU, GPU ve medya motoru arasında aynı fiziksel sayfaları paylaşır. 4K bir karenin NV12 hali yaklaşık 12 MB, RGBA hali yaklaşık 33 MB'tır; bu hatta ikisi de kopyalanmaz.

**Bellek uyarısı.** Aktif IOSurface sayfaları wired memory olarak kilitlenir ve macOS'un bellek sıkıştırıcısına girmez. Bu yüzden sekme **Donmuş** hale geçtiği anda piksel arabelleği havuzu ve Metal doku önbelleği boşaltılır. Bu kural İ1'in doğrudan uygulamasıdır.

### Ağ katmanı ve yedek plan

`GEÇİCİ_KARAR` (0.1.2): gslib ile ilgili bir dış incelemeye göre kütüphanede henüz temel bir ağ taşıma katmanı (IP tipleri, soket soyutlaması) yok, ve HTTP istemcisinin okuma tamponu her okumada baştan kaydırıldığı için O(N²) kopyalama yapıyor [31]. `DOĞRULANMADI`. Bu nedenle ağ katmanının tamamı, yalnızca TLS değil, bir arayüzün arkasında tutulur. M2'ye gelindiğinde gslib olgun değilse macOS Network.framework yedek plan olarak kullanılır.

**Ağ katmanı hakkında.** `LİTERATÜR`: gslib, Goose için yazılmış bir kütüphane paketidir; HTTP, TLS, WebSocket, QUIC/HTTP3 ve DNS modüllerini içerir [15]. Modüller standart test vektörlerine, diğer implementasyonlara karşı canlı birlikte çalışma testlerine ve coverage-guided fuzzing'e tabi tutulur [15]. `GEÇİCİ_KARAR`: gslib M2 aşamasında devreye girer. İlk aşamalar ağsız çalışır. TLS bir arayüzün arkasında tutulur; gerekirse macOS'un kendi TLS'ine geçilebilir.

---

## 10a. WebAssembly ve WebRTC

`GEÇİCİ_KARAR`: WebRTC ve WebAssembly Quill'in kapsamındadır. WebRTC olmadan Discord'da sesli sohbet olmaz; WASM olmadan modern sitelerin bir kısmı hiç açılmaz. İkisi için verilen karar farklıdır: **WASM zamanla kendimiz yazılır, WebRTC yazılmaz.**

### Ne import edilir, ne yazılır?

`KİLİTLİ_İLKE` olarak önerilen kural:

| Parça | Karar | Neden |
|---|---|---|
| Kriptografi, DTLS, ICE/TURN | **Import et** | Güvenlik kritik, büyük ölçüde çözülmüş problemler |
| Codec'ler, yankı engelleme | **İşletim sisteminden al** | Donanım hızlandırmalı; RAM'i Quill'e değil sisteme yazılır |
| WASM interpreter | **Önce import et, sonra yaz** | Spesifikasyonu kesin, Goose'un doğasına uygun |
| DOM, layout, sekme döngüsü | **Kendin yaz** | Quill'in bellek tezi burada |
| JS API köprüleri | **Kendin yaz** | Kimse senin yerine yazamaz |

### WebAssembly

```mermaid
flowchart LR
    W1["Aşama 1 · WAMR<br/>fast interpreter, JIT kapalı"] --> T{"WASM spec<br/>testlerinden geçti mi?"}
    W2["Aşama 2 · Goose interpreter'ı<br/>lineer bellek = tek dizi"] --> T
    T -->|"evet"| R["Goose interpreter'ı<br/>WAMR'ın yerini alır"]
    T -->|"hayır"| W2
    W1 -.->|"site bazında, isteğe bağlı"| J["WAMR Fast JIT"]
```

**Aşama 1, WAMR.** `LİTERATÜR`: WAMR interpreter, AOT ve JIT modlarını destekler, iki JIT katmanı vardır (Fast JIT ve LLVM JIT) [16]; Apache 2.0 lisanslıdır [17]. Hızlı interpreter'ı, klasik stack tabanlı interpreter'a göre CoreMark'ta yaklaşık %150 performans artışı sağlar [18]. Quill WAMR'ı fast interpreter modunda ve JIT kapalı kullanır; bu, §3'teki JIT kararıyla tutarlıdır. Ağır siteler için Fast JIT ileride site bazında açılabilir.

**Neden wasm3 değil?** `REDDEDİLEN`: wasm3 küçük ve hızlı bir interpreter'dır; kendi ölçümlerine göre son teknoloji WASM JIT motorlarından 4-5 kat, native çalışmadan 12 kat yavaştır [19]. Ancak yazarı, savaş nedeniyle projenin minimum bakım dönemine girdiğini duyurmuştur [20]. Bir tarayıcının bağımlılığı aktif olarak geliştirilmelidir.

**Aşama 2, Goose interpreter'ı.** `TASARIM_ÇIKARIMI`: WASM, bir tarayıcıda kendin yazabileceğin en temiz parçalardan biridir: spesifikasyonu küçük ve kesin, test paketi hazırdır. WASM'ın lineer belleği tek bir bitişik dizidir; bu, Goose'un ve indeksli DOM'un (§5) felsefesiyle aynıdır. Goose interpreter'ı WASM spec testlerinden geçtiğinde WAMR'ın yerini alır.

**Her iki aşamada da Quill'in işi:** JavaScript'in `WebAssembly` API'sini QuickJS-ng'ye bağlamak.

### WebRTC

```mermaid
flowchart TB
    JS["JS API · RTCPeerConnection, getUserMedia<br/>Quill yazar"]
    subgraph LDC["libdatachannel · import"]
        L1["ICE, STUN, TURN"]
        L2["DTLS, SRTP"]
        L3["SCTP veri kanalları"]
    end
    subgraph MAC["macOS · işletim sistemi"]
        O1["Ses işleme<br/>yankı engelleme, gürültü bastırma"]
        O2["VideoToolbox<br/>donanım H.264"]
    end
    OPUS["libopus · ses codec'i"]
    JS --> LDC
    JS --> MAC
    JS --> OPUS
```

`LİTERATÜR`: libdatachannel, minimum dış bağımlılıkla sade ve hafif olmayı, açıkça Google'ın şişkin referans kütüphanesinden kaçınmayı hedefler [21]. C++17 ile yazılmıştır, C binding'leri vardır; SRTP tabanlı medya taşıma, DTLS/UDP ve TURN uzantılı ICE uygular [22]. Firefox, Chromium ve Safari ile uyumludur [23]. Lisansı Mozilla Public License 2.0'dır [24]. C binding'leri sayesinde Goose'un `extern fn`'i ile doğrudan çağrılır.

### Goose ile libdatachannel arasındaki köprü

`TASARIM_ÇIKARIMI` (0.1.2): libdatachannel'ın C API'si (`rtc/rtc.h`) neredeyse tamamen callback'lerle çalışır: mesaj geldiğinde, medya kanalı açıldığında ve benzeri olaylarda bir C fonksiyonu çağrılır. Goose function pointer desteklemediği için (§4) bu API'yi doğrudan çağıramaz. Arada ince bir **C köprüsü** (shim) gerekir:

```mermaid
flowchart LR
    L["libdatachannel<br/>callback'ler"] --> S["C köprüsü<br/>callback'i yakalar"]
    S --> R["Kilitsiz olay kuyruğu<br/>ring buffer"]
    R --> G["Goose olay döngüsü<br/>kuyruğu okur"]
```

Bu desen, Goose'un callback almayan tasarımıyla doğal olarak uyuşur: olaylar itilmez, Goose tarafından çekilir. Aynı köprü macOS'un gerçek zamanlı ses callback'leri için de kullanılır.

**Ses yolu kopyasız değildir ve olması da gerekmez.** Ses işleme biriminden gelen PCM verisi Opus'a sıkıştırılırken ve libdatachannel'da SRTP ile şifrelenirken kopyalanır. Ancak 20 ms'lik bir Opus paketi yalnızca birkaç yüz bayttır. Asıl öncelik kopyasızlık değil, gerçek zamanlı ses thread'inde kilit veya bellek tahsisi yapmamaktır.

`REDDEDİLEN`: Google'ın libwebrtc'si. Chromium'un parçasıdır, devasadır ve Quill'in felsefesine terstir.

`REDDEDİLEN`: WebRTC'yi sıfırdan yazmak. WebRTC tek bir protokol değil, bir yığındır (ICE, STUN, TURN, DTLS, SRTP, SCTP, SDP, jitter buffer, tıkanıklık kontrolü) ve internetten gelen en düşmanca paketleri işler.

### Bellek: tembel yükleme

`KİLİTLİ_İLKE` İ1'in uygulaması: WAMR ve libdatachannel, ilk kullanıldıkları anda `dlopen` ile yüklenir. Sesli kanala girmediğin sürece WebRTC yığını bellekte yer kaplamaz. WASM kullanmayan bir sitede WASM interpreter'ı yüklenmez.

**Sınır** (0.1.2): libdatachannel, alt bağımlılıkları (libjuice, usrsctp, libsrtp, TLS) içine gömülü tek bir `.dylib` olarak yüklenir. macOS'ta C++ kütüphaneleri `dlclose` ile süreçten her zaman tamamen boşaltılamaz. Yani vaat şudur: **kullanılmazsa hiç yüklenmez.** "Kullanıldıktan sonra tamamen gider" vaadi verilmez.

---

## 11. Deneyler

Her deney bir soruyu cevaplar ve sonucu bu belgeye geri yazılır.

```mermaid
flowchart LR
    E1["E1<br/>Chromium<br/>temel çizgi"] --> E2["E2<br/>İndeksli DOM<br/>yük testi"]
    E2 --> E3["E3<br/>QuickJS-ng<br/>gerçek bundle"]
    E3 --> E4["E4<br/>Dondur ve<br/>geri yükle"]
```

### E1 · Chromium temel çizgisi
**Soru:** Bellek gerçekten politikadan mı geliyor?
**Yöntem:** Aynı senaryo (Discord + YouTube + 10 arka plan sekmesi) iki Chromium profiliyle çalıştırılır: varsayılan ve `--js-flags=--jitless --renderer-process-limit=2 --disable-site-isolation-trials` artı içerik engelleme.
**Çıktı:** İki bellek değeri ve aradaki fark. Fark büyükse tez desteklenir. Bu değer bellek sözleşmesinin hedefini belirler.
**Not** (0.1.2): Güncel Chromium sürümlerinde `--disable-site-isolation-trials` bayrağı tek başına bütün site izolasyonunu kapatmayabilir; test sırasında `chrome://process-internals` üzerinden izolasyonun gerçekten kapalı olduğu doğrulanmalıdır.
**Hipotez, hedef değil:** Dış inceleme, Chromium'un toplam belleğinin %35–50'sini (yani %50–65 tasarruf) bir hedef olarak öneriyor. Bu bir ölçüm değil, tahmindir. İ8 gereği sözleşme sayısı E1'den önce konmaz; bu oran yalnızca E1'in sınayacağı bir hipotez olarak not edilir.

### E2 · İndeksli DOM yük testi
**Soru:** Tek dizide tutulan bir DOM saatlerce süren ekleme ve silme altında temiz kalır mı?
**Yöntem:** Goose ile minimal bir indeksli DOM. Discord'a benzer bir yük üreteci: sürekli mesaj ekle, eski mesajları sil, saatlerce çalıştır.
**Çıktı:** Zamana göre bellek eğrisi, boşluk oranı, sıkıştırma süresi.

### E3 · QuickJS-ng ile gerçek bundle

> 0.1.2: E3, projenin en büyük riskini ölçtüğü için E2 ile birlikte **ilk sıraya** alınır. Bir motor kararı, DOM kararından daha pahalıdır.

**Soru:** QuickJS-ng gerçek bir uygulama bundle'ını kabul edilebilir sürede çalıştırır mı?
**Yöntem:** Büyük bir SPA bundle'ının parse ve ilk çalıştırma süresi, QuickJS-ng ile V8 `--jitless` karşılaştırması.
**Çıktı:** Parse süresi, ilk çalıştırma süresi, heap boyutu.

### E4 · Dondur ve geri yükle
**Soru:** Bir sekmeyi diske yazıp geri getirmek kullanıcı için hissedilmeyecek kadar hızlı olabilir mi?
**Yöntem:** QuickJS-ng heap'i ve indeksli DOM'un serileştirilmesi; M3 Pro'nun SSD'sinde yazma ve okuma süresi.
**Çıktı:** Sekme başına diske yazma boyutu ve geri dönüş süresi.

---

## 12. Yol haritası

```mermaid
flowchart TB
    M0["M0 · Tohum<br/>Diskten HTML oku, Goose ile tokenize et,<br/>indeksli DOM'a yükle, metni ekrana bas"]
    M1["M1 · Görünür sayfa<br/>CSS parser, paylaşılan stiller,<br/>blok ve satır içi layout, Metal ile çizim"]
    M2["M2 · Ağ<br/>gslib ile HTTP ve TLS, gerçek sayfalar"]
    M3["M3 · Canlı sayfa<br/>QuickJS-ng, DOM API'leri, olaylar"]
    M4["M4 · Bırakmayı bilen tarayıcı<br/>Sekme yaşam döngüsü, bellek bütçesi, modlar"]
    M5["M5 · Gerçek zaman ve hız<br/>WAMR ile WASM, libdatachannel ile WebRTC,<br/>Discord sesli sohbet"]
    M6["M6 · Goose ile WASM<br/>Kendi interpreter'ımız, spec testleri, WAMR'ın yerine"]
    M0 --> M1 --> M2 --> M3 --> M4 --> M5 --> M6
```

Her aşamanın sonunda bellek ölçülür ve bu belgeye yazılır (İ8).

---

## 13. Reddedilen seçenekler

| Seçenek | Neden reddedildi |
|---|---|
| Kendi JIT'imiz | Güvenlik yüzeyi ve karmaşıklık; günlük gezintide kazancı küçük (§3) |
| WebExtensions uyumluluğu | Ayrı süreç ve mesajlaşma maliyeti; modlar daha sade (§8) |
| Varsayılan site başına süreç | Her iframe bir JS motoru; takas açıkça belgelendi (§7) |
| Zig ile çekirdek | Teknik olarak uygun; estetik olarak değil; Goose'un sorusu Quill'in sorusu (§4) |
| Chromium üzerine kabuk | Ölçüm aracı olarak değerli (E1); ürün olarak Quill'in sorusunu sormaz |
| DRM (Widevine) | Lisans gerektirir (§10) |
| Google libwebrtc | Devasa, Chromium'a bağlı (§10a) |
| WebRTC'yi sıfırdan yazmak | Güvenlik kritik bir protokol yığını (§10a) |
| wasm3 | Minimum bakım dönemine girdi (§10a) |
| Tam JS heap snapshot'ı (quickjs-wasi, Moddable XS) | Tek bir özellik için bütün JS katmanının hızından ya da sadeliğinden vazgeçer (§6) |
| Yalnızca JS referansı olmayan düğümleri taşımak | Discord gibi sayfalarda dizi yine parçalanır (§5) |
| Bellek sözleşmesi oranını ölçümden önce koymak | İ8'i çiğner (§11) |

> 0.1'de reddedilen WebRTC ve WebAssembly, 0.1.1'de kapsama alındı.

---

## 14. Açık sorular

**0.1.2'de kapananlar:**
- ~~İndeksli DOM'da sıkıştırma sırasında JS referansları nasıl korunur?~~ → Kuşaklı tutamaç (§5).
- ~~Bir sekme diske yazılıp geri getirilebilir mi?~~ → Kısmen: DOM evet, JS heap'i hayır. JS'siz DOM uykusu (§6).
- ~~macOS ses işleme birimi medya akışına kopyasız bağlanabilir mi?~~ → Hayır, ama gerekmiyor (§10a).
- ~~MSE donanım video çözücüsüne kopyasız nasıl bağlanır?~~ → VideoToolbox, IOSurface, Metal (§10).

**0.1.3'te kapananlar:**
- ~~1. TinyCC, Goose'un thread-local storage'ını gerçekten desteklemiyor mu?~~ → **DOĞRULANDI.** `goose run` (TinyCC) thread başlatan programları reddediyor; `docs/command_line.md` §2 ve canlı testle (Goose commit `96bc6e2d0efaa1dd87ec1b645d9f6a799590c242`) doğrulandı. Mod sistemi kararı (Yol A / Yol B) M4'e ertelendi (§8).
- ~~5. Goose'un kütüphane üretme desteği (goose#63) ne zaman olgunlaşır?~~ → **MEVCUT.** `goose build --shared` + `export fn` + `--header` desteği bu sürümde (`96bc6e2d0efaa1dd87ec1b645d9f6a799590c242`) zaten var (§8).

**Açık kalanlar** (öncelik sırasıyla):

1. QuickJS-ng Discord ve YouTube için yeterince hızlı mı? (E3)
2. Bellek sözleşmesinin hedef oranı ne olmalı? (E1)
3. JS yeniden başladığında diskten okunan DOM sayfaya devredilebilir mi, yoksa yalnızca görüntü mü? (§6, E4)
4. Kuşaklı tutamacın dolaylama bedeli, DOM'a yoğun erişen sayfalarda ölçülebilir mi? (E2)
5. Ağır sitelerde site bazında hafif bir JIT katmanı gerekecek mi? (§3, §9)
6. WAMR interpreter'ı, WASM ağırlıklı sitelerde kabul edilebilir hızda mı? (§10a)
7. gslib M2'ye kadar olgunlaşır mı, yoksa Network.framework mü kullanılır? (§10)

---

## 15. Sonuç

Quill'in iddiası küçüktür ve test edilebilirdir: **tarayıcı belleği büyük ölçüde politikadır, ve politika değiştirilebilir.** Yeni bir dil bu iddianın merkezinde değil, kenarındadır. Ama o kenarda, motorun kendi verisinde, Goose gerçekten farklı bir şey söyler: bellek dağınık olmak zorunda değildir.

Bu belgenin hiçbir cümlesi henüz ölçülmedi. İlk adım küçüktür: bir HTML dosyası, bir tokenizer, bir dizi. Gerisi ölçümün izin verdiği kadar büyür.

> Neyi yapmayacağını bil. Gerisi kendiliğinden sade kalır.

---

## 16. Doğrulanamayan iddialar

0.1.2'de işlenen dış incelemedeki bazı iddialar birincil kaynakla doğrulanamadı. Bunlar monografa ölçülmüş değerler gibi girmez:

| İddia | Durum |
|---|---|
| TinyCC'nin Goose thread-local storage'ını desteklememesi | **DOĞRULANDI (0.1.3).** Goose commit `96bc6e2d0efaa1dd87ec1b645d9f6a799590c242` ve `docs/command_line.md` §2: `JIT mode does not support threads yet (TinyCC cannot place thread-local storage in an in-memory run); compile with -o and a C compiler instead`. `goose build` (clang) ile sorunsuz çalışır. |
| gslib Issue #1: eksik ağ katmanı, O(N²) kopyalama | Makul; repo'dan doğrulanacak. Yedek plan zaten var. |
| QuickJS-ng Issue #1172'deki Richards puanları | Doğrulanamadı; ancak yön, Bellard'ın kendi tablosuyla tutarlı [29]. |
| 2026 tarihli QuickJS CVE numaraları | Doğrulanamadı; motorun C ile yazılmış olması nedeniyle risk zaten kabul ediliyor. |
| "Edge ekibinin Lockdown Mode raporu, %58 düşüş" | Şüpheli: Lockdown Mode Apple'ın özelliğidir, Edge'in değil. Kullanılmadı. |
| "WAMR native'den 30–46 kat yavaş", "clang derlemesi onlarca saniye" | Kaynaksız tahminler; ölçülecek. |
| Aynı adı taşıyan iki tarayıcı ve eklenti projesi | Bulunamadı; quilljs çakışması ise doğrulandı [27]. |

---

## Kaynaklar

1. Kirisame, M. vd. *Optimal heap limits for reducing browser memory use.* arXiv:2204.10455. https://arxiv.org/abs/2204.10455
2. PC Gamer. *Chrome's method of protecting against Spectre uses more RAM.* https://www.pcgamer.com/uk/chromes-method-of-protecting-against-spectre-uses-more-ram
3. Chromium Blog. *Google Chrome memory usage, good and bad* (2008). https://blog.chromium.org/2008/09/google-chrome-memory-usage-good-and-bad.html
4. Android Central. *Why does Chrome use so much memory?* https://androidcentral.com/why-does-chrome-use-so-much-memory
5. Malwarebytes. *Edge's Super Duper Secure Mode benchmarked* (Ağustos 2021). https://www.malwarebytes.com/blog/news/2021/08/edges-super-duper-secure-mode-benchmarked-how-much-speed-would-you-trade-for-security
6. gHacks. *Microsoft Edge's Super Duper Secure Mode lands in Settings.* https://www.ghacks.net/?p=172760
7. Malwarebytes, a.g.e. [5].
8. PortSwigger Daily Swig. *Microsoft unveils Super Duper Secure Mode in latest version of Edge.* https://portswigger.net/daily-swig/microsoft-unveils-super-duper-secure-mode-in-latest-version-of-edge
9. Apple. *Harden your devices with Lockdown Mode.* https://support.apple.com/en-lb/guide/personal-safety/ipsd5baf79d0/web
10. 9to5Mac. *Lockdown Mode in iOS 16 restricts web browsing* (Temmuz 2022). https://9to5mac.com/2022/07/25/lockdown-mode-ios-16-restricts-web-browsing/
11. Goose programlama dili, README. https://github.com/aardappel/goose
12. Bellard, F. *QuickJS Javascript Engine, belgeleme.* https://bellard.org/quickjs/quickjs.html
13. Bellard, F. *QuickJS Javascript Engine.* https://bellard.org/quickjs/
14. QuickJS-ng. https://github.com/quickjs-ng/quickjs
15. gslib, README. https://github.com/SorinS/gslib
16. Espressif. *WebAssembly Micro Runtime* bileşeni, README. https://components.espressif.com/components/espressif/wasm-micro-runtime
17. SourceForge. *WebAssembly Micro Runtime (mirror).* https://sourceforge.net/projects/webassembly-micro-run.mirror/
18. Xu, J., He, L., Wang, X. *A fast WebAssembly Interpreter design in WASM-Micro-Runtime.* Intel. https://www.intel.com/content/www/us/en/developer/articles/technical/webassembly-interpreter-design-wasm-micro-runtime.html
19. wasm3, README (fork). https://github.com/jjykh/wasm3
20. wasm3, README (bakım duyurusu). https://github.com/pfgithub/wasm3
21. libdatachannel, README. https://github.com/achingbrain/libdatachannel/blob/master/README.md
22. libdatachannel, README (fork). https://github.com/techie-guy/libdatachannel
23. libdatachannel.org. https://libdatachannel.org/
24. LinuxLinks. *libdatachannel – WebRTC network library.* https://www.linuxlinks.com/libdatachannel-webrtc-network-library/
25. libdatachannel, ana repo. https://github.com/paullouisageneau/libdatachannel
26. WAMR, ana repo. https://github.com/bytecodealliance/wasm-micro-runtime
27. Quill zengin metin editörü, npm ve libraries.io. https://libraries.io/npm/quill
28. Goose, komut satırı belgesi (`docs/command_line.md` §2–§3, Goose commit `96bc6e2d0efaa1dd87ec1b645d9f6a799590c242` ile doğrulandı). https://github.com/aardappel/goose/blob/main/docs/command_line.md
29. Bellard, F. *QuickJS Benchmark.* https://bellard.org/quickjs/bench.html
30. QuickJS-ng, Issue #876: *NG is slower compared to Bellard version.* https://github.com/quickjs-ng/quickjs/issues/876
31. gslib, Issue #1 (dış inceleme aracılığıyla; doğrulanmadı). https://github.com/SorinS/gslib/issues/1
