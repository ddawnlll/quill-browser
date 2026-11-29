# E1 · Chromium Temel Çizgisi

Monograf §11'deki E1 deneyini çalıştırır: aynı sekme senaryosunu iki Chromium profiliyle karşılaştırır:
1. **`default`**: Varsayılan Chromium bayrakları.
2. **`policy`**: Quill'in politika vekili:
   - `--js-flags=--jitless`
   - `--renderer-process-limit=2`
   - `--disable-site-isolation-trials`
   - `--disable-features=SitePerProcess,IsolateOrigins,StrictOriginIsolation`
   - `--host-resolver-rules` ile temel reklam/izleyici alan adları engelli

## Kullanım

### 1. Giriş gerektirmeyen alt senaryo (10 statik/kamusal sayfa)
```bash
python3 bench/e1-chromium/run_e1.py --scenario static10 --out bench/e1-chromium/results_static10.csv
```

### 2. Tam E1 senaryosu (Discord + YouTube + 10 arka plan sekmesi)
Oturumların iki koşu arasında saklanabilmesi için `--profile-root` verin:
```bash
python3 bench/e1-chromium/run_e1.py --scenario full --profile-root /tmp/quill-e1-profiles --out bench/e1-chromium/results_full.csv
```

### Site Isolation doğrulaması (`chrome://process-internals`)
`--scenario full` otomatik olarak `chrome://process-internals/` sekmesini de açar. `policy` profilinde ölçüm almadan önce:
1. `chrome://process-internals/` sekmesine geçin.
2. **Site Isolation mode** satırının kapalı (`Disabled` veya `Partial` değil, site başına süreç üretmediği) ve renderer süreç sayısının `<= 2` olduğunu doğrulayın.
3. Terminalde `ENTER`'a basarak 3 ardışık bellek örneğinin ortalamasını alın.
