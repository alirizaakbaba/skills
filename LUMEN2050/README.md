# LUMEN 2050

Yüz, vücut ve yemek taraması yapan bir iOS uygulaması (iOS 26+, SwiftUI) ve analiz sunucusu.

```
ios/LUMEN2050/   uygulama
ios/LumenCore/   hesaplamalar ve sunucu istemcisi (Linux'ta da test edilir)
server/          analiz sunucusu (Node 22, TypeScript)
```

## Sonuçlar nereden geliyor?

| Sonuç | Kaynak |
|---|---|
| Yüz bulundu mu, düz bakıyor mu | Telefonda (Apple Vision) |
| Yüz bölgesi puanları ve öneriler | Claude görsel analizi, **tahmin** |
| Genel yüz puanı | Bölge puanlarının düz ortalaması |
| Omuz/bel ve bel/kalça oranı | Telefonda siluetten ölçüm; ölçülemezse gösterilmez |
| Yağ oranı aralığı, odak bölgeleri | Claude görsel analizi, **tahmin** |
| Antrenman programı | Claude; hedef, gün, ekipman ve odak bölgelerine göre |
| Yiyecekler, gramaj, 100 g değerleri | Claude görsel analizi, **tahmin**; gramajı kullanıcı düzeltebilir |
| Günlük kalori ve makro hedefi | Mifflin–St Jeor formülü |
| Paketli ürün | Haiku ürünü tanır; değerler sırayla etiketten, kayıtlı listeden ya da internet aramasından gelir |

Paketli ürün, kullanıcı onaylayınca ortak listeye kaydedilir (`PRODUCTS_FILE` ya da Redis). Listeye yalnızca
sunucunun kendi bulduğu değerler girer; etiketten okunan değer internetten bulunanın yerine geçer.

Uygulamada örnek ya da sabit veri yoktur. Sunucu ayarlanmamışsa analiz sonuç üretmez, hata gösterir.

Yüz puanı güzelliği değil, fotoğrafta görünen bakım durumunu (cilt, yorgunluk belirtisi, bakım) puanlar.

## Çalıştırma

### 1. Sunucu

```bash
cd server
npm ci
npm test
cp .env.example .env    # ANTHROPIC_API_KEY ve DEVELOPMENT_TOKEN doldur
npm run build
set -a; . ./.env; set +a
npm start
```

Geliştirmede `APPLE_APP_ID` satırını boşalt ya da sil; doluysa Apple kök sertifikası da gerekir.

### 2. Uygulama (Xcode 26+)

```bash
cp ios/Config/Local.xcconfig.example ios/Config/Local.xcconfig
open ios/LUMEN2050.xcodeproj
```

`Local.xcconfig` içindeki `LUMEN_DEV_TOKEN`, sunucudaki `DEVELOPMENT_TOKEN` ile aynı olmalı.
Simülatörde kamera yoktur; galeriden fotoğraf seç. Vücut ve yüz kontrolleri (Vision) için gerçek cihaz önerilir.

Gerçek cihazda geliştirme anahtarı kullanılmaz, App Attest kullanılır (ücretli Apple Developer hesabı gerekir):

- Sunucuda `APPLE_APP_ID=TEAMID.bundle.id`, `APPLE_ROOT_CA_PATH` ([Apple kök sertifikası](https://www.apple.com/certificateauthority/Apple_App_Attestation_Root_CA.pem)) ve geliştirme derlemeleri için `APP_ATTEST_ALLOW_DEVELOPMENT=true`.
- Telefonun sunucuya erişebilmesi için sunucu HTTPS ile yayında olmalı.

## Güvenlik ve gizlilik

- Anthropic API anahtarı yalnızca sunucudadır.
- Her analiz isteği cihazın donanım anahtarıyla imzalanır; tekrar gönderilen istek reddedilir.
- Cihaz başına günlük analiz sınırı vardır (`DAILY_LIMIT`). Uygulamayı silip yüklemek yeni anahtar üretir; yayında IP sınırı ve harcama uyarısı da ekle.
- Fotoğraflar gönderilmeden önce küçültülür ve konum bilgisi silinir. Ne telefonda ne sunucuda saklanır.
- Gönderimden önce açık izin istenir (App Store 5.1.2(i), üçüncü taraf yapay zekâ).
- Uygulama 18 yaş altını kabul etmez.
- Claude Opus 5.6, Anthropic tarafında 30 günlük veri saklama gerektirir.

## Yayına almak

`server/Dockerfile` ile dağıt, TLS'i yük dengeleyicide sonlandır, `REDIS_URL` ve `CHALLENGE_SECRET` ver.
Sunucu durum tutmaz (durum Redis'te), bu yüzden yatayda çoğaltılabilir.

App Store'a göndermeden önce:

- [ ] Kendi bundle kimliğin ve takımın (`Local.xcconfig`), Release için HTTPS sunucu adresi
- [ ] `PRIVACY.md` taslağını doldur, bir hukukçuya kontrol ettir (KVKK/GDPR, yurt dışına aktarım), web'de yayınla ve adresini App Store Connect'e gir
- [ ] App Privacy yanıtlarını `PrivacyInfo.xcprivacy` ile uyumlu doldur
- [ ] Yaş derecelendirmesi 18+
- [ ] İnceleme notunda analizlerin tahmin olduğunu ve tıbbi iddia taşımadığını belirt
- [ ] Gerçek cihazda, gerçek fotoğraflarla doğruluk testi

## Henüz doğrulanmayanlar

- Gerçek Claude API ile uçtan uca analiz (testler API'yi taklit eder).
- App Attest, gerçek bir Apple cihazından gelen kanıtla (testler kendi ürettiği sertifikaları kullanır).
- Kamera ve Vision davranışı gerçek cihazda.
- Tahminlerin doğruluğu.
