# Dize

Spotify'da çalan şarkının sözlerine, Spotify'a geçmeden bak. Hoşuna giden satırın altını çiz, sonra o satırdan tekrar dinle.

## Kullanım

| Tuş | Ne yapar |
|---|---|
| **⌃⌥L** basılı tut | Sözleri ortada gösterir, bırakınca kaldırır |
| **⌃⌥L** kısa bas | Sözleri köşede açık bırakır, tekrar basınca kapatır |
| **J** (köşedeyken ⌃⌥J) | Bir önceki satırı seçer; seçim 4 saniye sonra şarkıya döner |
| **K** (köşedeyken ⌃⌥K) | Seçili satırın altını çizer, tekrar basınca geri alır |

- Yan yana çizdiğin satırlar tek bölüm olarak saklanır.
- Eskiden çizdiğin bir satırı başka bir dinleyişte yeniden çizersen kopya oluşmaz, sayısı artar.
- Çizdiğin satır başka bir gün şarkıda yeniden gelince ekranın altında kısacık belirir. Günde bir kez; menüden kapatılabilir.
- Köşedeki sözler sürüklenebilir, yerini hatırlar.

Altını çizdiklerin koleksiyon penceresinde durur. Bir satıra tıklayınca Spotify şarkıyı o satırdan çalar. Sağ tıkla not ekleyebilir, kopyalayabilir ya da silebilirsin.

"Mac Açılınca Başlat" menüdedir. Açmadan önce uygulamayı Uygulamalar klasörüne taşı.

## Derleme

`Dize.xcodeproj` dosyasını Xcode'da açıp ⌘R'ye bas ya da:

```bash
xcodebuild -project Dize.xcodeproj -scheme Dize -configuration Release -derivedDataPath build/DerivedData build
```

Uygulama yerel imzayla derlendiği için, yeniden derlenince macOS Spotify iznini tekrar sorabilir.

Testler: `xcodebuild test -project Dize.xcodeproj -scheme Dize -destination 'platform=macOS'`
Gerçek LRCLIB'i de denemek için başına `TEST_RUNNER_LIVE_LYRICS=1`, ekran görüntüsü almak için `TEST_RUNNER_SNAPSHOT_DIR=/klasör` ekle.

## Veriler

- Koleksiyon: `~/Library/Application Support/Dize/Dize.store` (yalnızca bu Mac'te)
- Söz önbelleği: `~/Library/Caches/Dize/Lyrics`
- Sözleri bulmak için çalan her şarkının adı, sanatçısı, albümü ve süresi [LRCLIB](https://lrclib.net)'e gönderilir. Başka bir yere veri gitmez; kapak resimleri Spotify'ın adresinden iner.
