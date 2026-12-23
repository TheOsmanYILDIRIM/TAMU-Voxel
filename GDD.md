---
gdd_version: "0.2.0-recovery"
game: "TAMU Voxel"
status: "living-partial"
last_updated: "2026-12-23"
source_head: "497c446a2b70e1c88d485dc8f96ddeadd0b32d81"
---

# TAMU VOXEL — Living Game Design Document

Bu belge, 22 Aralık 2026'da kabul edilen 28 bölüm / 285 soruluk GDD şablonunun ilk doldurma ve kurtarma sürümüdür. Her GDD ID'si korunur; yalnız kaynakla desteklenen cevaplar doldurulur. Kodda bulunan geçici değerler kullanıcı tasarım onayı değildir. Belge canlıdır, final tasarım değildir.

## Sesli görüşmeden kurtarılan kararlar — öncelikli

**D-S52 — Beceri yuvaları ve savaş kısayolları (22–23 Aralık 2026, kullanıcı onayı, kısmen kurtarıldı)**

- Aktif ve pasif beceriler bulunacak.
- Toplam kullanılabilir beceri slotu sınırlı olacak; aktif savaş kısayolu sayısı bundan daha sınırlı olacak.
- Savaş sırasında kullanılacak aktif beceriler HUD üzerinde kısayollarla görünür/etkinleştirilebilir olacak. Pasif becerilerin savaş kısayol alanında görünmesi gereksiz.
- Kesin slot sayısı, kısayol sayısı ve ayrı aktif/pasif yuva bölümlerinin gerekli olup olmadığı beceriler tasarlandıktan sonra yeniden ele alınacak; sayısal karar yok.
- Erişilen kullanıcı cümlesi: “Evet, pasif beceriler de etki vermeyecek”. Öncesindeki koşul erişilebilir olmadığından bunun tüm pasif becerileri mi yoksa belirli bir yuva/etkinleştirme durumunu mu kapsadığı belirsizdir; ifade kaybolmasın diye aynen korunur, koşul icat edilmez.
- “Slot sayısı limitli olur ama ayrıca kısayol sayısı ise daha da limitli olur” kullanıcı tarafından ifade edildi. Ardından katalog sonrası konuya dönme kabul edildi.

**Görüşme kapsamı:** S1–S51'in cevaplarının eksiksiz dökümü bu oturumda erişilebilir olmadığından kurtarılmış/onaylanmış sayılmaz. S52'ye ait yukarıdaki metin erişilebilir. S53 ölüm, eşya kaybı, yeniden doğma ve Core bedeli hakkında yalnız soru olarak ortaya atıldı; cevap alınmadı. Eski kaynaklardan veya asistan önerilerinden yeni sesli görüşme onayı çıkarılmayacaktır. S1–S51 numaralarını 285 GDD kimliğiyle eşleştiren özgün görüşme dizisi de erişilebilir değil. Eksik sesli kayıt ayrıca takip edilmeli; mevcut belgeyi veya mevcut oyun kodunu bunun adına değiştirmemeli.

## Kullanım sözleşmesi

Tasarım durumu: açık / varsayım / onaylı / çelişkili / ertelenmiş / kapsam_dışı / yerine_yenisi_geçti. Uygulama: bilinmiyor / başlanmadı / kısmi / uygulanmış / doğrulanmış / engelli / uygulanamaz. P0 temel karar, P1 MVP, P2 sonraki sürüm, P3 isteğe bağlı. Cevap — bilinmiyor demektir; kapsam dışı ya da yok demek değildir. Bir alanın kısmen cevaplanması bölümün kapandığı anlamına gelmez. Onaylı üretim kuralı, cihaz testi veya final gameplay kabulü değildir. Buradaki kod özeti önceki repo incelemesinden gelir; güncel HEAD'de tüm kod satırları yeniden test edilmedi. R1–R7 güncel repo kaynakları, R8 tarihsel ayrı repo, V1 erişilebilir görüşme kesiti. Eski tasarım otomatik olarak güncel kanon kabul edilmez.

## İçindekiler

- [01 · Oyun kimliği ve vizyonu](#gdd-01) (11)
- [02 · Tasarım ilkeleri ve deneyim](#gdd-02) (11)
- [03 · Oynanış döngüleri](#gdd-03) (11)
- [04 · Karakter, kamera, kontroller ve oyun hissi](#gdd-04) (12)
- [05 · Temel mekanikler ve etkileşim kuralları](#gdd-05) (11)
- [06 · Savaş ve tehlike](#gdd-06) (11)
- [07 · Dünya ve harita](#gdd-07) (12)
- [08 · Ekosistem ve canlı simülasyonu](#gdd-08) (12)
- [09 · Hayatta kalma ve çevresel sistemler](#gdd-09) (10)
- [10 · Kaynaklar, envanter, üretim ve ekonomi](#gdd-10) (10)
- [11 · İlerleme ve oyuncu hedefleri](#gdd-11) (9)
- [12 · Hikâye, lore ve anlatım](#gdd-12) (10)
- [13 · İçerik kataloğu ve tasarım kapsamı](#gdd-13) (9)
- [14 · Denge, zorluk ve simülasyon değerleri](#gdd-14) (10)
- [15 · Art Bible ve voxel geometri](#gdd-15) (12)
- [16 · Rig ve animasyon](#gdd-16) (12)
- [17 · Ses ve müzik](#gdd-17) (8)
- [18 · UI/UX, öğretim ve erişilebilirlik](#gdd-18) (11)
- [19 · Platform, ürün ve dağıtım](#gdd-19) (9)
- [20 · Teknik tasarım ve mimari](#gdd-20) (12)
- [21 · Üretim pipeline ve AI destekli iş akışı](#gdd-21) (11)
- [22 · MVP, prototip ve yol haritası](#gdd-22) (10)
- [23 · Oynanış testleri ve kalite](#gdd-23) (10)
- [24 · Tasarım denetimi, risk ve karar yönetimi](#gdd-24) (10)
- [25 · Seviye tasarımı, karşılaşmalar ve keşif](#gdd-25) (8)
- [26 · Veri, gizlilik, güvenlik ve bakım](#gdd-26) (7)
- [27 · İsteğe bağlı sistemler ve kapsam kapıları](#gdd-27) (9)
- [28 · Terimler, dokümantasyon ve sürüm yönetimi](#gdd-28) (7)
- [MOB ve denge kaydı](#mob-records)
- [Kaynaklar ve yaşayan kayıtlar](#ledgers)

<a id="gdd-01"></a>

## 01 · Oyun kimliği ve vizyonu

**Bölüm özeti:** —  
**Sorumlu:** —  
**Bağımlı karar ID'leri:** —  
**Son inceleme:** 2026-12-23

### GDD-01-01 · Oyuncuya hangi temel fanteziyi yaşatıyoruz?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

### GDD-01-02 · Oyunun tek cümlelik tanımı ve kısa tanıtımı nedir?

- **Cevap / kural:** TAMU Voxel 3D Wilderness: Android hedefli, bağımsız 3B voxel hayatta kalma oyunu.
- **Tasarım durumu:** `onaylı`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R1
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-01-03 · Ana tür, alt tür ve türler arası sınır nedir?

- **Cevap / kural:** 3B voxel survival; alt tür ve kesin tür karışımı açık.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R1
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-01-04 · Hedef oyuncu kim; kim hedef oyuncu değil?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

### GDD-01-05 · Oyuncunun oyundan ayrılırken hissetmesi gereken duygular neler?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

### GDD-01-06 · Benzer oyunlardan hangi yönleriyle ayrılacak?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

### GDD-01-07 · Hangi oyunlar hangi özellikler için referans; hangileri değil?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

### GDD-01-08 · Oyunun dünya ölçeği ve atmosferi nasıl tanımlanır?

- **Cevap / kural:** Fısıltı Ormanı doğal, mat, yarı gerçekçi görsel yön; prosedürel geniş sektör dünyası.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R1, R2
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-01-09 · Hedef oturum süresi, toplam deneyim süresi ve tekrar oynanabilirlik nedir?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

### GDD-01-10 · Oyun bitirilebilir mi, açık uçlu mu, ikisinin birleşimi mi?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

### GDD-01-11 · Projenin başarı ölçütleri ve kapsam dışı vaatleri neler?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

<a id="gdd-02"></a>

## 02 · Tasarım ilkeleri ve deneyim

**Bölüm özeti:** —  
**Sorumlu:** —  
**Bağımlı karar ID'leri:** —  
**Son inceleme:** 2026-12-23

### GDD-02-01 · Tasarımı yöneten 3–5 temel ilke nedir?

- **Cevap / kural:** Mobil performans, özgün doğal voxel görseli, tek otoritatif simülasyon, kaynak ve görsel onay kapıları; bunlar üretim ilkeleridir, oyuncu deneyimi sütunları henüz tam tanımlı değil.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R1, R2
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-02-02 · Her ilke oyuncuya hangi gözlemlenebilir deneyimi sağlayacak?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

### GDD-02-03 · Her ilke uğruna hangi özellikten vazgeçilebilir?

- **Cevap / kural:** Görsel kaliteden gereksiz ödün vermeden gereksiz geometri, büyük runtime dokuları ve ölçülmemiş LOD çıkarılır.
- **Tasarım durumu:** `onaylı`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R1, R2
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-02-04 · Gerçekçilik ile eğlence çatışırsa öncelik ne?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

### GDD-02-05 · Özgürlük ile yönlendirme arasındaki denge nasıl?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

### GDD-02-06 · Karmaşıklık, erişilebilirlik ve ustalaşma nasıl dengelenir?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

### GDD-02-07 · Oyun temposu ve gerilim/rahatlama ritmi ne olmalı?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

### GDD-02-08 · Zorluk adil hissettirmek için hangi kurallara uyacak?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

### GDD-02-09 · Oyuncunun keşfetmesi ile oyunun açıkça anlatması arasındaki sınır ne?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

### GDD-02-10 · Hangi tasarım kalıpları kesinlikle kullanılmayacak?

- **Cevap / kural:** Minecraft tarzı gereksiz merdivenleşme, AI görselini gerçek mesh kanıtı sayma, çift envanter/kayıt otoritesi ve uzak simülasyonda uydurma ölüm/teleport yasak.
- **Tasarım durumu:** `onaylı`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R1, R2
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-02-11 · İlkeler çatıştığında karar önceliği ne?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

<a id="gdd-03"></a>

## 03 · Oynanış döngüleri

**Bölüm özeti:** —  
**Sorumlu:** —  
**Bağımlı karar ID'leri:** —  
**Son inceleme:** 2026-12-23

### GDD-03-01 · Oyuncunun ilk 30 saniyede yapacağı şeyler neler?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

### GDD-03-02 · Saniyelik temel eylemler ve geri bildirimler nedir?

- **Cevap / kural:** Mevcut prototip: hareket, hedef seçme, toplama, saldırı, yeme/içme, craft, inşa, arazi düzenleme; nihai eylem ve feedback listesi açık.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R4, R5
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-03-03 · Dakikalık çekirdek döngü: ihtiyaç → eylem → risk → sonuç → yeni hedef nasıl işler?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

### GDD-03-04 · Bir oturumun ana hedefi ve tamamlanma hissi nedir?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

### GDD-03-05 · Saatler boyunca devam eden ilerleme döngüsü nedir?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

### GDD-03-06 · Uzun vadeli dünya/karakter döngüsü nedir?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

### GDD-03-07 · Keşif, savaş, üretim ve diğer döngüler nasıl birbirini besler?

- **Cevap / kural:** Mevcut kodda kaynak→envanter→tarif→inşa, ihtiyaç→yiyecek/su ve savaş→XP/leş ilişkileri var. Nihai çekirdek döngü açık.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R4, R5
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-03-08 · Her döngünün ödülü, maliyeti ve başarısızlık koşulu nedir?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

### GDD-03-09 · Oyuncunun seçim yapması gereken ana çatallanma noktaları neler?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

### GDD-03-10 · Tekrarlama, zorunlu öğütme veya baskın strateji nasıl önlenecek?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

### GDD-03-11 · Boşta kalma, geri dönme ve oyuna yeniden giriş nasıl işler?

- **Cevap / kural:** V4 ayrı save slot 4, eski V3 slot 3; tamamlanmamış işlemler sırasında kaydetme reddediliyor. Çevrimdışı geçen zamanın simülasyonu açık.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R4, R5
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

<a id="gdd-04"></a>

## 04 · Karakter, kamera, kontroller ve oyun hissi

**Bölüm özeti:** —  
**Sorumlu:** —  
**Bağımlı karar ID'leri:** —  
**Son inceleme:** 2026-12-23

### GDD-04-01 · Oynanabilir karakterin kimliği, fiziksel özellikleri ve ölçüsü nedir?

- **Cevap / kural:** O01 insansı görsel; 502 üçgen, 15 kemik, altı UV ağı; 6 saç/8 sakal seçeneği ve saçsız/sakalsız seçenek. Lore kimliği bundan çıkarılamaz.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R1, R2
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-04-02 · Hangi hareket kipleri mevcut veya kapsam dahilinde?

- **Cevap / kural:** Yürüme, sığ suda ilerleme, yüzme; koşu klibi tek başına sprint mekaniği değildir.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R4, R5
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-04-03 · Yürüme, koşma, dönüş, ivme ve yavaşlama değerleri ne?

- **Cevap / kural:** Aktif V4: kuru 1,40 m/s; sığ su 0,77 m/s (%55); yüzme 0,48 m/s. Sprint toggle ve stamina eklenmedi; değerler geçici denge.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R3
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-04-04 · İnsan hızı mob hızlarıyla hangi ortak ölçekte dengelenecek?

- **Cevap / kural:** İnsan normal hızı C03 0,95 ve C02 1,25 m/s üstünde; C01 1,73, C05 2,20 ve yetişkin geyik kaçışı 2,35–2,70 m/s altında.
- **Tasarım durumu:** `onaylı`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R3
- **Bağımlılık / öncelik / not:** Bu karşılaştırma geçici oyun dengesi; fiziksel cihaz playtesti açık.

### GDD-04-05 · Kamera perspektifi, projeksiyonu, açısı, takip ve yakınlaştırması nedir?

- **Cevap / kural:** Sabit izometrik ortografik kamera, varsayılan boyut 20, aralık 14–24; mağarada daha dik kamera.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R4, R5
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-04-06 · Kamera engelleri, iç mekânlar, yükseklik farkları ve görüş nasıl çözülür?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

### GDD-04-07 · Karakter yönü ile hareket/hedef yönü ilişkisi nedir?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

### GDD-04-08 · Klavye, fare, dokunmatik ve kontrolcü eşlemeleri nasıl olacak?

- **Cevap / kural:** Mobil dokunmatik hedefe dokunma ve rota; mevcut klavye kontrolü de korunur. Savaşta aktif beceri kısayolları görünür olmalı.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R4, R5; V1 — 22–23 Aralık sesli GDD oturumu, erişilebilen S52 kesiti
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-04-09 · Etkileşim hedefi nasıl seçilir; menzil ve öncelik nedir?

- **Cevap / kural:** Bağlamsal hedef seçimi; prototip etkileşim mesafesi 2,8 m.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R4, R5
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-04-10 · Girdi tamponu, animasyon iptali, gecikme ve tepki kuralları ne?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

### GDD-04-11 · Çarpışma, eğim, basamak, düşme ve su geçiş kuralları nedir?

- **Cevap / kural:** 0,8 m nav, 0,2 m terrain; su derinliği 0,63 m civarı yüzme geçişi, 1,45 m tread eşiği; ayrıntılı düşme/engel dengesi açık.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R4, R5
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-04-12 · Hareket, saldırı ve etkileşim hissi hangi animasyon/ses/efektlerle sağlanır?

- **Cevap / kural:** Hareket kesintisiz, dünya temaslı ayak IK ve distance-driven adımlar; ses/efekt tasarımı açık.
- **Tasarım durumu:** `onaylı`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R1, R2
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

<a id="gdd-05"></a>

## 05 · Temel mekanikler ve etkileşim kuralları

**Bölüm özeti:** —  
**Sorumlu:** —  
**Bağımlı karar ID'leri:** —  
**Son inceleme:** 2026-12-23

### GDD-05-01 · Oyuncunun gerçekleştirebildiği tüm temel fiiller nelerdir?

- **Cevap / kural:** Hareket, hedefleme, toplama, saldırı, yeme/içme, craft, inşa, arazi düzenleme; envanter, görev ve harita arayüzleri mevcut prototip kapsamı.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R4, R5
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-05-02 · Her fiilin başlangıç koşulu, hedefi, maliyeti, süresi ve sonucu nedir?

- **Cevap / kural:** Dal 0,5 s→1 log/1 XP; ağaç veya devrik ağaç 1,5 s→3 log; taş 2 s→2 taş; meyve 1,5 s→2 meyve. Menzil ve işlem önkoşulları kodda; nihai denge açık.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R4, R5
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-05-03 · Eylemler aynı anda yapılabilir mi; birbirlerini nasıl keser?

- **Cevap / kural:** Meşgul craft, toplama, rota veya sektör geçişi sırasında kayıt reddi; diğer eşzamanlılık kuralları açık.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R4, R5
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-05-04 · Etkileşilebilir nesne sınıfları ve ortak kuralları nedir?

- **Cevap / kural:** Kaynak düğümleri, ağaç, taş, meyve, mob, leş ve yapı; sabit kimlik/mesafe kontrolü.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R4, R5
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-05-05 · Toplama, taşıma, kullanma, bırakma, yok etme nasıl işler?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

### GDD-05-06 · Ulaşılabilirlik, görüş hattı ve engeller nasıl değerlendirilir?

- **Cevap / kural:** Nav grid ve rota ile erişim; kaynak toplama ve yerleştirme önkoşulları kontrol edilir. Görüş hattı bütün mekanikler için net değil.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R4, R5
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-05-07 · Zaman, kaynak ve durum kısıtları nasıl gösterilir?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

### GDD-05-08 · Geçersiz işlemde sistem nasıl tepki verir?

- **Cevap / kural:** Geçersiz/ulaşılamaz veya yetersiz kaynaklı işlemler güvenli reddedilir; iki envanter veya iki save otoritesi yok.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R1, R2; R4, R5
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-05-09 · Mekanikler arası etkileşim matrisi nasıl tanımlanır?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

### GDD-05-10 · Kalıcı ve geçici değişikliklerin farkı nedir?

- **Cevap / kural:** Arazi değişiklikleri, kaldırılan ve yerleştirilen nesneler, envanter, görev, ihtiyaç, saat ve mob kayıtları kalıcı V4 durumuna girer.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R4, R5
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-05-11 · Hangi mekanikler simüle edilir, hangileri soyutlanır?

- **Cevap / kural:** Yakın kritik etkileşim kesin; uzak mob simülasyonu sınırlı ve zaman koruyucu; her çim ayrı node/save değildir.
- **Tasarım durumu:** `onaylı`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R1, R2
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

<a id="gdd-06"></a>

## 06 · Savaş ve tehlike

**Bölüm özeti:** —  
**Sorumlu:** —  
**Bağımlı karar ID'leri:** —  
**Son inceleme:** 2026-12-23

### GDD-06-01 · Savaş oyunun merkezinde mi, seçenek mi, kaçınılabilir mi?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

### GDD-06-02 · Saldırı çeşitleri, hedefleme ve isabet kuralları neler?

- **Cevap / kural:** Aktif becerilerin savaş sırasında kısayollarla kullanılabilmesi isteniyor; mevcut prototip yakın saldırı içeriyor. Beceri/silah listesi açık.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** V1 — 22–23 Aralık sesli GDD oturumu, erişilebilen S52 kesiti; R4, R5
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-06-03 · Menzil, hitbox/hurtbox, saldırı zamanlaması ve bekleme süreleri nedir?

- **Cevap / kural:** Prototip eski düşman saldırı bekleme süresi 0,65 s. Tür özel menzil ve animasyon temasları için MOB tablosu; genel hitbox dengesi açık.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R4, R5; R6, R7
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-06-04 · Hasar türleri, direnç, zırh ve hasar formülü nasıl işler?

- **Cevap / kural:** Prototip saldırı 10+2×strength; Taşkabuk yönlü zırh proxy adayı, C02 plaka HP sistemi. Nihai hasar türleri/formülü açık.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R4, R5; R6, R7
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-06-05 · Savunma, kaçınma, blok, geri tepme ve sersemleme var mı?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

### GDD-06-06 · Silah sınıfları ve kullanım farkları neler?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

### GDD-06-07 · Dost ateşi, çevresel hasar ve canlılar arası hasar nasıl işler?

- **Cevap / kural:** Avcı-av ve savunma hasarı tür sağlayıcılarında; ihtiyaç tükenmesi HP düşürür. Dost ateşi kuralı açık.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R6, R7; R4, R5
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-06-08 · Düşman davranışları nasıl okunur; saldırı önceden nasıl belli edilir?

- **Cevap / kural:** Tür özel saldırı kilidi ve animasyon olayından temas; C03 yaralanmadan saldırmaz, C04 oyuncu geçişini saldırı saymaz.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R3
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-06-09 · Yaralanma, iyileşme, durum etkileri ve bağışıklık kuralları ne?

- **Cevap / kural:** Prototip oyuncu HP 100. Açlık/susuzluk bitince her biri 2 HP/s. Genel iyileşme/durum sistemi açık.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R4, R5
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-06-10 · Ölüm, düşen eşyalar, yeniden doğma ve kayıp cezası nasıl işler?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** V1: S53 yalnız soru olarak önerildi; cevap yok.
- **Bağımlılık / öncelik / not:** Core bedeli, yeniden doğma ve eşya kaybı kararlaştırılmış sayılmaz.

### GDD-06-11 · Savaş ödülleri, kaçışın ödülü ve risk/getiri dengesi ne?

- **Cevap / kural:** Bazı moblar XP ve sınırlı leş porsiyonu verir. Tür tablosu geçici değerleri gösterir.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R6, R7
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

<a id="gdd-07"></a>

## 07 · Dünya ve harita

**Bölüm özeti:** —  
**Sorumlu:** —  
**Bağımlı karar ID'leri:** —  
**Son inceleme:** 2026-12-23

### GDD-07-01 · Dünyanın fiziksel ölçeği, koordinat sistemi ve sınırları nedir?

- **Cevap / kural:** 64×64 m sektör, global sınır ±8191 sektör; metre tabanlı fizik.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R4, R5
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-07-02 · Dünya sabit mi, prosedürel mi, karma mı?

- **Cevap / kural:** Deterministik prosedürel arazi; elle tasarlanmış model aileleri, seçici parametrik dağılım.
- **Tasarım durumu:** `onaylı`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R1, R2; R4, R5
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-07-03 · Voxel arazi birimi ile model birimi arasındaki oran nedir?

- **Cevap / kural:** Yeni modeller 0,05 m küp, arazi 0,20 m, nav 0,80 m. Eski 0,075 m varlıklar onaylı değişime kadar korunur.
- **Tasarım durumu:** `onaylı`
- **Uygulama durumu:** `uygulanmış`
- **Kaynak / kanıt:** R1, R2
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-07-04 · Biyomlar ve aralarındaki geçişler nasıl oluşur?

- **Cevap / kural:** Orman, açıklık, nemli zemin, akarsu yakını ve derin orman habitatları kullanılıyor; biyomların tam listesi, geçiş ve işlevleri açık.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R6, R7; R3
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-07-05 · Yükseklik, mağara, su, bitki örtüsü ve doğal engeller nasıl çalışır?

- **Cevap / kural:** Erozyonlu yükseklik, mağaralar, su/lav, bitki ve doğal engeller; orman bitkileri gerçek kaynak geometriden bake edilir.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R4, R5
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-07-06 · Dünya üretim tohumu ve yeniden üretilebilirlik kuralları ne?

- **Cevap / kural:** Varsayılan seed 20261205; sektör tohumu seed+x×73856093+y×19349663.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R4, R5
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-07-07 · Chunk boyutu, yükleme mesafesi ve simülasyon sınırları nedir?

- **Cevap / kural:** 64 m sektör, statik çizim yarıçapı 60 m (120 m üst sınır), mob yakın/uzak 20/40 m.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R4, R5
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-07-08 · Gün/gece, mevsim ve hava durumu var mı; etkileri ne?

- **Cevap / kural:** Mevcut gün uzunluğu 480 s. Hava/mevsim etkileri kesinleşmedi.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R4, R5
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-07-09 · Arazi düzenleme/yıkım/inşa kapsam dahilinde mi?

- **Cevap / kural:** Arazi +20 cm yükseltme 1 taş, −20 cm indirme; 8 plank ile 3×3 nav hücre kabin prototipi.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R4, R5
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-07-10 · Harita, yön bulma ve keşif bilgisi nasıl sunulur?

- **Cevap / kural:** Harita arayüzü mevcut; keşif bilgisinin tam tasarımı açık.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R4, R5
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-07-11 · Önemli noktalar, mesafeler, yolculuk ve geçiş maliyetleri nedir?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

### GDD-07-12 · Dünya üretiminde hatalı, erişilemez veya adaletsiz oluşumlar nasıl önlenir?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

<a id="gdd-08"></a>

## 08 · Ekosistem ve canlı simülasyonu

**Bölüm özeti:** —  
**Sorumlu:** —  
**Bağımlı karar ID'leri:** —  
**Son inceleme:** 2026-12-23

### GDD-08-01 · Ekosistemin oyuncudan bağımsız çalışma derecesi nedir?

- **Cevap / kural:** Merkezi region-owned ECS-Lite ile oyuncudan bağımsız canlılar, kesin kritik etkileşim, zaman koruyan uzak simülasyon.
- **Tasarım durumu:** `onaylı`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R1, R2; R6, R7
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-08-02 · Mob türleri hangi ekolojik rollere ayrılır?

- **Cevap / kural:** Geyik, C01 Fısıltı Tavşanı, C02 Kabuk Sırtı otçul; C05 İz Avcısı etçil; C03 Taşkabuk ve C04 Yosun Gezginciği aday sağlayıcılar. C04 normal registry dışında.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R6, R7; R3
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-08-03 · Türler arası besin, avcı-av, rekabet ve işbirliği ilişkileri nedir?

- **Cevap / kural:** Avcı-av, leş porsiyonu, besin yenilenmesi ve sınırlı göç/üreme; geçici av:avcı oranı 4, kesin ekolojik denge açık.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R6, R7
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-08-04 · Beslenme, su, dinlenme, dolaşma ve barınma nasıl işler?

- **Cevap / kural:** Tür özel yeme, su, dinlenme ve dolaşma; C04 nemli çim/çiğ ve ot, C03 gerçek çim koparma. Tam yaşam döngüsü playtesti açık.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R3
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-08-05 · Algı kanalları (görüş, ses, koku vb.) ve menzilleri nedir?

- **Cevap / kural:** İz Avcısı geçici görüş 10 m, işitme 18 m, koku 12 m; tür bazında algı config.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R6, R7
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-08-06 · Pasif, temkinli, saldırgan, kaçan ve sosyal davranışlar nasıl tanımlanır?

- **Cevap / kural:** Geyik ve tavşan temkinli/kaçan; C02 sürü savunması; C05 avcı; C03 yalnız hasar sonrası savunma ve %30 HP altında kaçış, C04 yakın avcıdan kaçar/hasar verene savunma.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R6, R7; R3
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-08-07 · Karar önceliği, durum geçişleri, hedef değiştirme ve bellek nasıl işler?

- **Cevap / kural:** Tek merkezi karar bütçesi, tehdit belleği ve durum önceliği; C02 gerçek yakın yavru koruma koşulu, C04 7 s tehdit belleği aday.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R6, R7; R3
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-08-08 · Mob hızları, boyutları ve dayanıklılığı nasıl ortak ölçeğe oturur?

- **Cevap / kural:** Tür hız/HP değerleri ve C04 boyut adayı aşağıdaki MOB tablosunda. İnsan hızı ağır otçulları geçer ama çevik kaçan/avcıyı geçmez.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R6, R7; R3
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-08-09 · Doğma, göç, üreme, ölüm ve popülasyon dengelemesi var mı?

- **Cevap / kural:** Yaşlanma, doğum, ölüm, dormancy ve sınırlı göç tasarım/uygulama hattında. Uzun süreli nesil dengesi açık.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R6, R7
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-08-10 · Yiyecek kaynakları ve çevre koşulları popülasyonu nasıl etkiler?

- **Cevap / kural:** Yiyecek/ot ve leş tüketimi gerçek kaynaklarla ilişkilendirilir; ortak 60 s regrowth C04 adayı. Uzun dönem taşıma kapasitesi açık.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R6, R7; R3
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-08-11 · Oyuncu müdahalesi ekosistemi nasıl değiştirir; geri dönüş mümkün mü?

- **Cevap / kural:** Oyuncunun avlanma ve hasarı gerçek simülasyonu etkiler; popülasyon toparlanma garantisi yok.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R6, R7
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-08-12 · Uzak mobların simülasyonu, yol bulma ve performans sınırı nedir?

- **Cevap / kural:** Region-owned ECS-Lite; 4 karar/tick, 1 path request, azami 2 worker, 16 poz/frame; uzak simülasyon zamanı korur, teleport/uydurma öldürme yok.
- **Tasarım durumu:** `onaylı`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R1, R2; R6, R7
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

<a id="gdd-09"></a>

## 09 · Hayatta kalma ve çevresel sistemler

**Bölüm özeti:** —  
**Sorumlu:** —  
**Bağımlı karar ID'leri:** —  
**Son inceleme:** 2026-12-23

### GDD-09-01 · Açlık, susuzluk, yorgunluk, sıcaklık ve sağlık sistemlerinden hangileri var?

- **Cevap / kural:** HP, açlık, susuzluk uygulanmış; sıcaklık/yorgunluk nihai kapsamı açık.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R4, R5
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-09-02 · Her ihtiyaç hangi hızda değişir ve nasıl giderilir?

- **Cevap / kural:** Açlık −0,12/s, susuzluk −0,20/s; her sıfır ihtiyaç 2 HP/s; meyve +35 açlık, içilebilir su +40 susuzluk.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R4, R5
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-09-03 · Eşiklerin hareket, savaş, algı ve üretime etkisi nedir?

- **Cevap / kural:** Sıfır ihtiyaç HP kaybettirir. Diğer eşik etkileri açık.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R4, R5
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-09-04 · Besin türleri, çürüme, zehirlenme ve hastalık var mı?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

### GDD-09-05 · Hava, karanlık, su ve yüksekliğin doğrudan tehlikeleri nedir?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

### GDD-09-06 · Barınak, uyku ve güvenli alan kuralları var mı?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

### GDD-09-07 · Durum göstergeleri hangi bilgiyi ne hassasiyetle verir?

- **Cevap / kural:** HUD HP/açlık/susuzluk, saat/gün ve bazı kaynak/XP bilgisi.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R4, R5
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-09-08 · Oyuncu başarısız olduğunda geri toparlanma yolu nedir?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

### GDD-09-09 · Hayatta kalma mekanikleri keyifli karar mı, tekrarlı yük mü üretiyor?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

### GDD-09-10 · Zorluk ayarları ihtiyaçları nasıl değiştirir?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

<a id="gdd-10"></a>

## 10 · Kaynaklar, envanter, üretim ve ekonomi

**Bölüm özeti:** —  
**Sorumlu:** —  
**Bağımlı karar ID'leri:** —  
**Son inceleme:** 2026-12-23

### GDD-10-01 · Kaynak türleri, bulunma yerleri, nadirlik ve yenilenme kuralları ne?

- **Cevap / kural:** Dal/log, taş, berry, plank gibi kaynaklar ve çim/leş mob besini mevcut; tam kaynak kataloğu açık.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R4, R5; R6, R7
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-10-02 · Toplama araçları, işleme süresi ve verim formülleri nedir?

- **Cevap / kural:** Süre/verim için GDD-05-02. Balta şeması prototip yer tutucu; nihai araç zinciri açık.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R4, R5
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-10-03 · Envanter slot, ağırlık, hacim veya başka hangi kısıtla çalışır?

- **Cevap / kural:** Prototip 4 çanta +4 sandık slotu. Bu değerler beceri slotlarından ayrı; nihai envanter kararı değil.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R4, R5
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-10-04 · Yığınlama, bölme, sıralama, otomatik toplama ve kayıp kuralları ne?

- **Cevap / kural:** Log/plank stack 99; diğer yığınlama ve kayıp kuralları açık.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R4, R5
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-10-05 · Üretim tarifleri, istasyonlar, önkoşullar ve süreler ne?

- **Cevap / kural:** 1 log→4 plank (0,5 s); 4 plank→tezgâh (1 s); 8 plank→kabin. Nihai teknoloji ve tarif ağacı açık.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R4, R5
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-10-06 · Ekipman dayanıklılığı, tamir ve geri dönüşüm var mı?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

### GDD-10-07 · Kaynak giriş/çıkışları, stok birikimi ve kıtlık nasıl dengelenir?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

### GDD-10-08 · Ticaret, para, NPC ekonomisi veya takas kapsam dahilinde mi?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

### GDD-10-09 · Nadir eşyalar nasıl edinilir; rastgelelik ve garanti dengesi ne?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

### GDD-10-10 · Üretim zinciri çıkmazları ve kaynakların sonsuz istismarı nasıl önlenir?

- **Cevap / kural:** Kaynak/mesafe önkoşulu ve atomik işlemler; kapsamlı istismar denetimi açık.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R4, R5
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

<a id="gdd-11"></a>

## 11 · İlerleme ve oyuncu hedefleri

**Bölüm özeti:** —  
**Sorumlu:** —  
**Bağımlı karar ID'leri:** —  
**Son inceleme:** 2026-12-23

### GDD-11-01 · Oyuncunun kısa, orta ve uzun vadeli hedefleri nedir?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

### GDD-11-02 · İlerleme beceri, ekipman, bilgi, keşif veya dünya değişimiyle mi olur?

- **Cevap / kural:** S52: aktif ve pasif beceriler; sınırlı toplam beceri yuvası ve daha sınırlı kısayol alanı. Savaşta aktif beceriler görünür, pasifler bu alanda görünmez. Beceri listesi ve etkilerden sonra sayıları belirle.
- **Tasarım durumu:** `onaylı`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** V1 — 22–23 Aralık sesli GDD oturumu, erişilebilen S52 kesiti
- **Bağımlılık / öncelik / not:** Bkz. D-S52; pasif etki şartı belirsiz.

### GDD-11-03 · Seviye, XP, beceri ağacı veya kilit açma sistemleri var mı?

- **Cevap / kural:** Prototip her 25 XP→1 stat puanı, strength başına +2 hasar. S52 beceri yuvaları/kısayolları bu prototipten ayrı tasarım kararı; nihai XP/beceri ağacı ilişkisi açık.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R4, R5; V1 — 22–23 Aralık sesli GDD oturumu, erişilebilen S52 kesiti
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-11-04 · Yatay ve dikey ilerleme arasındaki denge nedir?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

### GDD-11-05 · Yeni içerik ne zaman ve hangi koşulla açılır?

- **Cevap / kural:** Beceri kataloğu oluşturulduktan sonra yuva/kısayol sayılarına geri dönülecek.
- **Tasarım durumu:** `ertelenmiş`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** V1 — 22–23 Aralık sesli GDD oturumu, erişilebilen S52 kesiti
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-11-06 · Oyuncu seçimleri geri alınabilir mi; maliyet ne?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

### GDD-11-07 · Güç artışı eski içerikleri işlevsiz kılar mı?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

### GDD-11-08 · İlerleme duvarları, grind ve erken oyun darboğazları nasıl önlenir?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

### GDD-11-09 · Son oyun, tekrar oynama ve tamamlanma hedefleri nedir?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

<a id="gdd-12"></a>

## 12 · Hikâye, lore ve anlatım

**Bölüm özeti:** —  
**Sorumlu:** —  
**Bağımlı karar ID'leri:** —  
**Son inceleme:** 2026-12-23

### GDD-12-01 · Evrenin temel önermesi ve tarihçesi nedir?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

### GDD-12-02 · Oyuncu kimdir, neden burada ve ne istiyor?

- **Cevap / kural:** O01 mevcut insan görseli. Eski TAMU-K-K AGENTS kaydındaki metal büyülü-teknolojik bilinç/Core ve plazma tarihsel karakter kararıdır; güncel hikâye kimliği için otomatik aktarılmadı.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** R1, R2, R8
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-12-03 · Ana çatışma, başlangıç durumu, dönüm noktaları ve sonlar nedir?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

### GDD-12-04 · Dünyanın doğal, fantastik veya teknolojik kuralları nedir?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

### GDD-12-05 · Türlerin, kültürlerin ve önemli yerlerin kökenleri nedir?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

### GDD-12-06 · Anlatı lineer mi, çevresel mi, sistemik mi, dallanan mı?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

### GDD-12-07 · Hikâye mekaniklerle nasıl bütünleşir?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

### GDD-12-08 · Oyuncunun bildiği, karakterin bildiği ve gizli lore nasıl ayrılır?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

### GDD-12-09 · Diyalog, görev, keşif kaydı ve görsel anlatım var mı?

- **Cevap / kural:** Mevcut örnek görev: 2 log topla, ödül 2 log. Nihai diyalog ve hikâye sunumu açık.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R4, R5
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-12-10 · Hikâye sürekliliği ve kanon çelişkileri nasıl yönetilir?

- **Cevap / kural:** Eski TAMU verisi/kuralı kaynak ve sabit ID doğrulanmadan aktarılmaz; eski 2B planlar güncel 3B mimariyi yönetmez.
- **Tasarım durumu:** `onaylı`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R1, R2
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

<a id="gdd-13"></a>

## 13 · İçerik kataloğu ve tasarım kapsamı

**Bölüm özeti:** —  
**Sorumlu:** —  
**Bağımlı karar ID'leri:** —  
**Son inceleme:** 2026-12-23

### GDD-13-01 · Mob, bitki, eşya, araç, yapı, biyom ve diğer içerik sınıfları hangileri?

- **Cevap / kural:** Mob, ağaç, çalı, ot/fern, kaynak/eşya, yapı, arazi ve tarif/görev prototipleri.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R1, R2; R4, R5
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-13-02 · Her sınıfın ilk sürüm ve tam sürüm hedef adetleri nedir?

- **Cevap / kural:** Dört ağaç türü × beş varyant × dört yaş görseli = 80. Tam oyun içerik adetleri açık.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R1, R2
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-13-03 · Her içerik hangi oynanış işlevini yerine getirir?

- **Cevap / kural:** Her mobun ekolojik rolü, kaynakların craft işlevi; ayrıntılı kayıtlar MOB_ECOSYSTEM_PLAN ve kaynak kodda.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R6, R7
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-13-04 · Varyantlar hangi kurallarla oluşturulur; gereksiz tekrar nasıl önlenir?

- **Cevap / kural:** Ağaç yaşları deterministik başlangıç görselleri, canlı büyüme simülasyonu değil; 5 varyant/4 tür/4 yaş.
- **Tasarım durumu:** `onaylı`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R1, R2
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-13-05 · İçeriğin tanımlayıcı ID, adlandırma ve veri şeması ne?

- **Cevap / kural:** Sabit tanım/instance ID ve semantic ownership; mob ortak tuning mob_config.gd.
- **Tasarım durumu:** `onaylı`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R1, R2; R6, R7
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-13-06 · Ortak modeller, dokular, animasyonlar ve davranışlar nasıl paylaşılır?

- **Cevap / kural:** Ortak materyal, mesh/skin, tür sağlayıcısı ve animasyon bütçesi; tür özel anatomi korunur.
- **Tasarım durumu:** `onaylı`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R1, R2; R3
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-13-07 · Her içeriğin görsel/teknik/oynanış kabul kriterleri nedir?

- **Cevap / kural:** Konsept, geometri, görsel onay, entegrasyon, runtime ve fiziksel cihaz kanıtı ayrı.
- **Tasarım durumu:** `onaylı`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R1, R2
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-13-08 · Kullanılmayan, geçici ve iptal edilen varlıklar nasıl işaretlenir?

- **Cevap / kural:** Eski geometri/deneyler tarihsel fixture; C03 trial 0 normal slot, C04 aday registry dışında; normal canlı spawn onayı yok.
- **Tasarım durumu:** `onaylı`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R3
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-13-09 · İçerikler arası bağımlılıklar ve dengeler nasıl izlenir?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

<a id="gdd-14"></a>

## 14 · Denge, zorluk ve simülasyon değerleri

**Bölüm özeti:** —  
**Sorumlu:** —  
**Bağımlı karar ID'leri:** —  
**Son inceleme:** 2026-12-23

### GDD-14-01 · Temel ölçü birimleri, varsayılan değerler ve normalizasyon ne?

- **Cevap / kural:** Metre, saniye, HP; 5/20/80 cm model/terrain/nav ölçekleri.
- **Tasarım durumu:** `onaylı`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R1, R2
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-14-02 · Hareket, hasar, sağlık, üretim ve diğer değerler hangi ölçekten türetilir?

- **Cevap / kural:** Hızlar gerçek oyun gaits ve tür rolleriyle eşleştirilir; gerçek hayvan tepe hızları değil.
- **Tasarım durumu:** `onaylı`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R3
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-14-03 · Formüller, eğriler, yuvarlama ve alt/üst sınırlar nedir?

- **Cevap / kural:** Geçici damage=10+2×strength; 25 XP/puan; ihtiyaç düşüşleri GDD-09-02; mob değerleri ayrı tuning.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R4, R5
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-14-04 · Zorluk sabit, oyuncu seçimine bağlı veya dinamik mi?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

### GDD-14-05 · Rastgelelik dağılımları, tohumlar ve adalet sınırları nedir?

- **Cevap / kural:** Deterministik seed ve spawn adayları; dağılım/adalet nihai tasarımı açık.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R4, R5; R3
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-14-06 · Risk/getiri ve zaman maliyeti nasıl ölçülür?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

### GDD-14-07 · Baskın stratejiler, sonsuz kaynak ve simülasyon istismarı nasıl tespit edilir?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

### GDD-14-08 · Erken/orta/geç oyun için hedef denge senaryoları nedir?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

### GDD-14-09 · Denge parametreleri koddan bağımsız ayarlanabilir mi?

- **Cevap / kural:** Ortak mob ayarları mob_config.gd; tür özel davranış provider içinde.
- **Tasarım durumu:** `onaylı`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R1, R2; R6, R7
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-14-10 · Hangi ölçümlerle bir değerin iyi olduğu doğrulanır?

- **Cevap / kural:** Gerçek hareket artışı, temas, speed ordering, seed/popülasyon, cihaz frame time/GPU/memory ve görsel onay ayrı ölçülür.
- **Tasarım durumu:** `onaylı`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R3; R1, R2
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

<a id="gdd-15"></a>

## 15 · Art Bible ve voxel geometri

**Bölüm özeti:** —  
**Sorumlu:** —  
**Bağımlı karar ID'leri:** —  
**Son inceleme:** 2026-12-23

### GDD-15-01 · Görsel kimliğin temel referansları ve yasaklı görsel özellikleri nedir?

- **Cevap / kural:** Doğal, mat, yarı gerçekçi, yumuşak/muted renkler; Minecraft inşa görünümü ve gereksiz basamaklar reddedilir.
- **Tasarım durumu:** `onaylı`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R1, R2
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-15-02 · Voxel stilinin sınırı nedir; açılı parçalar ve basamak görünümü nasıl kontrol edilir?

- **Cevap / kural:** 5 cm voxel varsayılan; organik ve eğik zırhta döndürülmüş voxel parçaları veya açık model bazlı onayla açılı polygon. C03 ve C04 istisnaları.
- **Tasarım durumu:** `onaylı`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R1, R2; R3
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-15-03 · Karakter, mob ve çevre için oran, silüet ve okunabilirlik kuralları nedir?

- **Cevap / kural:** Gerçek silüet, eklemler, yüz ve ayaklar korunur; aynı kamera/ölçekte karşılaştırılır. C04 küçültme adayı.
- **Tasarım durumu:** `onaylı`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R3
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-15-04 · Model birimi, grid ölçüsü, pivot, eksenler ve yön standardı nedir?

- **Cevap / kural:** Yeni 5 cm lattice, stable semantic IDs, parent/pivot; runtime gerçek ölçekte. Eski 7,5 cm varlıklar ayrı.
- **Tasarım durumu:** `onaylı`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R1, R2
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-15-05 · Üçgen/vertex bütçeleri sınıf ve LOD bazında nedir?

- **Cevap / kural:** Sabit global triangle cap yok. C03 3336 tri/8745 UV vertex; C04 3276/7004. Tek onaylı temsil; animated impostor ayrı izin.
- **Tasarım durumu:** `onaylı`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R1, R2; R3
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-15-06 · Gereksiz geometri, görünmeyen yüz ve mesh birleşimi nasıl yönetilir?

- **Cevap / kural:** Görünmeyen yüzleri güvenliyse kaldır, planar yüzleri birleştir, kontrollü sadeleştir; silüet/UV/animation ownership koru.
- **Tasarım durumu:** `onaylı`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R1, R2
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-15-07 · Renk paleti, kontrast, doygunluk, parlaklık ve malzeme dili nedir?

- **Cevap / kural:** Doğal mat palet; kabul edilmiş mobların materyal bazlı yerel luminance/kontrast istatistiğiyle eşleştir; global kontrast çarpanı değil.
- **Tasarım durumu:** `onaylı`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R1, R2; R3
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-15-08 · UV, texture atlas düzeni, texel yoğunluğu ve çözünürlük standardı nedir?

- **Cevap / kural:** Karşılaştırılabilir mob için 256² runtime ana albedo; tam çözünürlük kaynak korunur. C01/C02/C03/C04 256², C05 512² son kayıt (istisna, otomatik düşürülmedi). O01 altı UV ağı; 64² R8 saç/sakal detail.
- **Tasarım durumu:** `onaylı`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R1, R2; R3
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-15-09 · Tileable/seamless doku, filtreleme, mipmap ve kenar taşması kuralları nedir?

- **Cevap / kural:** Mipmapped detail, doğrulanmış UV ve filtreleme; kaynak dokuda seamless hedefi; tüm atlas taşma kriterleri açık.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R1, R2
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-15-10 · Albedo, normal, diğer haritalar ve materyal kullanım sınırları nedir?

- **Cevap / kural:** Varsayılan normal map yok, mümkünse tek mesh/material; kaynak çözünürlükten bağımsız runtime albedo.
- **Tasarım durumu:** `onaylı`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R1, R2
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-15-11 · Işık, gölge, ortam, hava ve kamera renk işleme standardı nedir?

- **Cevap / kural:** Gerçek Godot kaynak geometriden statik renk/gölge bake; aynı ışık/kamera karşılaştırması. Nihai çevresel ışık dili açık.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R1, R2
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-15-12 · Silüet, yakın plan ve oyun kamerası için görsel karşılaştırma kriterleri ne?

- **Cevap / kural:** 360° gerçek render, yakın ve normal izometrik oyun ölçeği, aynı kamera ve fiziksel span; AI konsept kanıt değil.
- **Tasarım durumu:** `onaylı`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R1, R2
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

<a id="gdd-16"></a>

## 16 · Rig ve animasyon

**Bölüm özeti:** —  
**Sorumlu:** —  
**Bağımlı karar ID'leri:** —  
**Son inceleme:** 2026-12-23

### GDD-16-01 · Kemik hiyerarşisi, rig standardı, pivotlar ve eklem sınırları nedir?

- **Cevap / kural:** O01 native 15-joint Skeleton3D; C03 18 kemik, C04 103 local hierarchy; tür özel eklem ve ownership.
- **Tasarım durumu:** `onaylı`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R1, R2; R3
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-16-02 · Her canlı türü için zorunlu animasyon klipleri hangileri?

- **Cevap / kural:** Kara canlılarında step_up/step_down zorunlu; tür ve hızlara uygun ön/arka temas. Sadece uçan/yüzen türler gerekçeli istisna.
- **Tasarım durumu:** `onaylı`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R1, R2
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-16-03 · Yürüme/koşma çevrimi ve gerçek hareket hızı nasıl eşlenir?

- **Cevap / kural:** Gerçek mesafe üzerinden yürüyüş/koşu fazı, source stride/cadence koruma.
- **Tasarım durumu:** `onaylı`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R1, R2; R3
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-16-04 · Ayak kayması, zemin teması ve gövde ağırlığı nasıl kontrol edilir?

- **Cevap / kural:** Dünya konumunda destek ayaklarını kilitle, gerçek terrain IK, ön/arka temas ve gövde yükü ayrı; root-only yükseltme reddedilir.
- **Tasarım durumu:** `onaylı`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R1, R2
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-16-05 · İkincil hareketler (kulak, kuyruk, mandibula vb.) nasıl tanımlanır?

- **Cevap / kural:** Tür özel kulak, yanak yelpazesi, anten ve çift mandibula hareketleri; C04 103 hiyerarşik local pose korunur.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R3
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-16-06 · Yeme, içme, saldırı, kaçış, dinlenme ve ölüm hareketlerinin tür özel kuralları ne?

- **Cevap / kural:** C03 ot koparma 1,85 s/yeme 3,6 s; ölümde göbek üstü, bacaklar açık, baş yerde. C04 iki mandibula kapanışlı savunma, ot/çiğ tüketimi; C01 17 klip.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R3
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-16-07 · Animasyon geçişleri, blend, kesilme ve öncelikler nasıl işler?

- **Cevap / kural:** O01 bağımsız critically damped eklem tepkileri; diğer türlerin geçiş kuralları açık.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R1, R2
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-16-08 · Root motion veya in-place seçimi ve teknik gerekçesi nedir?

- **Cevap / kural:** Gameplay root/nav/save otoritatif, distance-driven poz, voxel'e quantize hareket yok.
- **Tasarım durumu:** `onaylı`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R1, R2
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-16-09 · Hazır animasyon retarget, lisans ve kalite doğrulaması nasıl yapılır?

- **Cevap / kural:** Hazır animasyon yalnız lisans/gerçek motion/anatomi uyumu ile. C03 Naturalist kıyası reddedildi; C04 Naturalist 2.0.7 MIT Java animasyonundan uyarlama, telifli model/texture kopyalanmadı.
- **Tasarım durumu:** `onaylı`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R1, R2; R3
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-16-10 · Animasyon olayları ile oynanış olayları nasıl senkronize edilir?

- **Cevap / kural:** Hasar/nutrition tek temas maskesi ve animasyon olayından; C03 1,041667 s saldırı, C04 15/30 ve 24/30 s mandibula temasları.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R3
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-16-11 · Animasyon performans bütçesi ve LOD standardı nedir?

- **Cevap / kural:** Ortak 16 poz/frame bütçesi; animated impostor yeni izin olmadan yok.
- **Tasarım durumu:** `onaylı`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R1, R2; R6, R7
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-16-12 · GIF/video ve oyun içi incelemede kabul kriterleri nedir?

- **Cevap / kural:** Gerçek geometry normal/yavaş ve kritik kareler; normal oyun ölçeği, temas, clipping, dönüş, hız, eğim; O01 yerel iterasyon, kullanıcı onayı sonra native CI.
- **Tasarım durumu:** `onaylı`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R1, R2
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

<a id="gdd-17"></a>

## 17 · Ses ve müzik

**Bölüm özeti:** —  
**Sorumlu:** —  
**Bağımlı karar ID'leri:** —  
**Son inceleme:** 2026-12-23

### GDD-17-01 · Ses tasarımının atmosferi ve referansları nedir?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

### GDD-17-02 · Müzik hangi durumlarda çalar ve nasıl geçiş yapar?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

### GDD-17-03 · Biyom, hava, zaman ve mekân ortam sesleri nasıl ayrılır?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

### GDD-17-04 · Mob ve oyuncu eylemleri için gerekli ses kataloğu nedir?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

### GDD-17-05 · Sesin oyun içi algı sistemiyle ilişkisi var mı?

- **Cevap / kural:** Simülasyon algısında işitme var (C05 18 m geçici); gerçek işitilebilir ses varlığı ayrı, ses kataloğu açık.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R6, R7
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-17-06 · Miks, öncelik, ses kanalları, mesafe ve eşzamanlı ses sınırı nedir?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

### GDD-17-07 · Ses olmadan önemli olayların anlaşılmasını sağlayan alternatif nedir?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

### GDD-17-08 · Ses formatı, dosya bütçesi, lisans ve üretim standardı nedir?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

<a id="gdd-18"></a>

## 18 · UI/UX, öğretim ve erişilebilirlik

**Bölüm özeti:** —  
**Sorumlu:** —  
**Bağımlı karar ID'leri:** —  
**Son inceleme:** 2026-12-23

### GDD-18-01 · Oyuncuya her zaman gösterilmesi gereken bilgiler neler?

- **Cevap / kural:** HUD ihtiyaçlar ve saat; aktif savaş becerileri kısayol alanında görünür, pasifler orada gösterilmez.
- **Tasarım durumu:** `onaylı`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R4, R5; V1 — 22–23 Aralık sesli GDD oturumu, erişilebilen S52 kesiti
- **Bağımlılık / öncelik / not:** Beceri arayüzü uygulaması doğrulanmadı; HUD prototipi ayrı.

### GDD-18-02 · HUD, envanter, harita, ayar, duraklatma ve diğer ekranlar hangileri?

- **Cevap / kural:** Mevcut HUD, envanter, harita, görev, ayarlar ve duraklatma; S52 toplam beceri yuvası ile savaş kısayol alanını ayır.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R4, R5; V1 — 22–23 Aralık sesli GDD oturumu, erişilebilen S52 kesiti
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-18-03 · Ekran akışları ve geri dönüş davranışı nasıl?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

### GDD-18-04 · Geri bildirim, uyarı ve hata mesajı önceliği nedir?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

### GDD-18-05 · İlk açılış ve ilk 5 dakika oyuncuya ne öğretir?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

### GDD-18-06 · Mekanikler nasıl öğretilir; eğitim atlanabilir/tekrarlanabilir mi?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

### GDD-18-07 · Metin büyüklüğü, kontrast, renk körlüğü ve alternatif gösterimler nedir?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

### GDD-18-08 · Girdi yeniden eşleme, basılı tutma/anahtar seçenekleri, kamera hareketi azaltma var mı?

- **Cevap / kural:** S52: aktif savaş becerisi kısayolları; kesin eşleme, sayılar ve yerleşim açık.
- **Tasarım durumu:** `onaylı`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** V1 — 22–23 Aralık sesli GDD oturumu, erişilebilen S52 kesiti
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-18-09 · Dokunmatik ekran ve farklı çözünürlükler nasıl desteklenir?

- **Cevap / kural:** Android portrait 540×960 mevcut tasarım tabanı, dokunmatik seçim/rota; gerçek cihaz/erişilebilirlik matrisi açık.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R4, R5
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-18-10 · Yerelleştirme dilleri, yazı tipi ve metin taşması nasıl yönetilir?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

### GDD-18-11 · Durum ve etkileşim bilgisinin ses/görsel/metin alternatifleri ne?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

<a id="gdd-19"></a>

## 19 · Platform, ürün ve dağıtım

**Bölüm özeti:** —  
**Sorumlu:** —  
**Bağımlı karar ID'leri:** —  
**Son inceleme:** 2026-12-23

### GDD-19-01 · Hedef platformlar ve öncelik sırası nedir?

- **Cevap / kural:** Android öncelikli.
- **Tasarım durumu:** `onaylı`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R1, R2
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-19-02 · Minimum ve önerilen cihaz özellikleri ne?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

### GDD-19-03 · Ekran yönü, çözünürlük ve girdi gereksinimleri ne?

- **Cevap / kural:** Portrait 540×960, dokunmatik; en az/önerilen cihaz ve tüm ekran matrisi açık.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R4, R5
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-19-04 · Tek oyuncu, yerel veya çevrimiçi çok oyuncu kapsamı nedir?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

### GDD-19-05 · Çevrimdışı çalışma ve internet gereksinimi nedir?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

### GDD-19-06 · Dağıtım kanalı, paketleme ve sürüm politikası nedir?

- **Cevap / kural:** Mevcut GitHub Actions native runtime ve Android APK paketi üretir; mağaza ve release politikası açık.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R1, R2
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-19-07 · Ücretlendirme, lisans ve varsa monetizasyon kapsamı nedir?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

### GDD-19-08 · Yaş uygunluğu, içerik uyarıları ve gizlilik gereksinimleri ne?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

### GDD-19-09 · Güncelleme, kayıt uyumluluğu ve destek süresi hedefi nedir?

- **Cevap / kural:** V4 ve V3 ayrı kayıt slotları; genel migration/destek politikası açık.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R4, R5
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

<a id="gdd-20"></a>

## 20 · Teknik tasarım ve mimari

**Bölüm özeti:** —  
**Sorumlu:** —  
**Bağımlı karar ID'leri:** —  
**Son inceleme:** 2026-12-23

### GDD-20-01 · Mevcut motor, dil, araç zinciri ve sürümleri nedir?

- **Cevap / kural:** Godot 4.7, typed GDScript, GL Compatibility, native Voxel Tools. Entry voxel3d/main.tscn.
- **Tasarım durumu:** `onaylı`
- **Uygulama durumu:** `uygulanmış`
- **Kaynak / kanıt:** R1, R2
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-20-02 · Motor seçiminin gerekçeleri ve değiştirme koşulları nedir?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

### GDD-20-03 · Oyun döngüsü, tick, fizik adımı ve zaman ölçekleri nedir?

- **Cevap / kural:** 60 FPS hedef/cap; 480 s gün; mob budget için GDD-08-12. Tam tick/fizik politikası açık.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R4, R5; R6, R7
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-20-04 · Dünya, entity, veri, AI ve render sistemleri nasıl ayrılır?

- **Cevap / kural:** Tek otoritatif world/mob state, region-owned ECS-Lite, ayrı mesh/render ve semantic source; provider tür özel.
- **Tasarım durumu:** `onaylı`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R1, R2
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-20-05 · Veri odaklı yapılandırma, ID ve şema sürümleme nasıl işler?

- **Cevap / kural:** Sabit IDs, mob_config tuning, tek kayıt/tek envanter; eski veri kaynak doğrulamasıyla aktarılır.
- **Tasarım durumu:** `onaylı`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R1, R2
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-20-06 · Yol bulma, çarpışma katmanları ve navigasyon nasıl uygulanır?

- **Cevap / kural:** 0,8 m nav, HPA/asenkron bounded pathfinding; tek nav authority.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R4, R5; R6, R7
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-20-07 · Voxel meshing, culling, chunk streaming ve LOD stratejisi nedir?

- **Cevap / kural:** Statik gerçek geometri kaynaklı impostor, voxel terrain, sektör streaming; canlı tek onaylı mesh/material, yeni animated impostor otomatik yok.
- **Tasarım durumu:** `onaylı`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R1, R2; R4, R5
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-20-08 · CPU/GPU/RAM/VRAM, FPS ve yükleme süresi bütçeleri nedir?

- **Cevap / kural:** 60 FPS hedef, 256² ana mob albedo başlangıcı, static benchmark full gameplay değildir; cihaz CPU/GPU/RAM/thermal bütçeleri açık.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R1, R2; R3
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-20-09 · Kayıt formatı, otomatik kayıt, migration ve bozuk kayıt kurtarma nasıl işler?

- **Cevap / kural:** V4 slot4, V3 slot3; meşgul işlemde kayıt reddi; envanter, quest, clock, HP, ihtiyaç, XP, strength, terrain, yerleştirme ve mob state kaydı. Migration/kurtarma tam kabul açık.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R4, R5
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-20-10 · Deterministik simülasyon, RNG ve debug tekrar üretimi gerekli mi?

- **Cevap / kural:** Deterministik world/sector seed ve stable IDs; uzak simülasyonda elapsed time korunur.
- **Tasarım durumu:** `onaylı`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R1, R2; R4, R5
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-20-11 · Çok oyuncu varsa otorite, senkronizasyon, gecikme ve güvenlik modeli nedir?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

### GDD-20-12 · Loglama, profil çıkarma, hata yönetimi ve yapılandırma nasıl işler?

- **Cevap / kural:** Native headless/CI, ölçüm logları ve fiziksel cihaz ayrı; ayrıntılı telemetry politikası açık.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R1, R2
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

<a id="gdd-21"></a>

## 21 · Üretim pipeline ve AI destekli iş akışı

**Bölüm özeti:** —  
**Sorumlu:** —  
**Bağımlı karar ID'leri:** —  
**Son inceleme:** 2026-12-23

### GDD-21-01 · Referans seçimi, saklama, kaynak ve lisans kayıt standardı nedir?

- **Cevap / kural:** Kaynak, lisans, sürüm/hash ve gerçek referans; eski TAMU verisinde stable IDs. AI görseli kaynak geometri değil.
- **Tasarım durumu:** `onaylı`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R1, R2
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-21-02 · Model üretiminde geometrik ve görsel kontrol sırası ne?

- **Cevap / kural:** Referans→parça onayı→gerçek düzenlenebilir geometri→aynı kamera gerçek render→UV/doku→rig→animasyon→entegrasyon.
- **Tasarım durumu:** `onaylı`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R1, R2
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-21-03 · Texture üretim promptu, referans atlası, renk normalizasyonu ve UV aşamaları ne?

- **Cevap / kural:** Referansa bağlı anatomik malzeme atlası, UV, yerel materyal kontrast eşleştirme, 256² runtime/özgün source, normal map varsayılan yok.
- **Tasarım durumu:** `onaylı`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R1, R2; R3
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-21-04 · Rig/animasyon üretimi, hazır varlık uyarlama ve kontrol akışı nedir?

- **Cevap / kural:** O01 yerel iterasyon, gerçek video ve temas analizi; mob lisanslı donor uyarlama, onaylı klibi koru.
- **Tasarım durumu:** `onaylı`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R1, R2
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-21-05 · Export formatı, eksen, ölçek, materyal ve dosya adları nasıl doğrulanır?

- **Cevap / kural:** Native ArrayMesh/Skeleton3D, model ölçü/pivot/UV/winding ve texture hash testleri; tür bazlı arşivler.
- **Tasarım durumu:** `onaylı`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R1, R2; R3
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-21-06 · Drive kaynak dosyası ile GitHub oyun dosyası nasıl ilişkilendirilir?

- **Cevap / kural:** Tam düzenlenebilir kaynak ve özgün çözünürlük Drive, optimize native kaynak GitHub; ID, SHA256, blob ve üretici handoff ile bağlanır.
- **Tasarım durumu:** `onaylı`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R3
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-21-07 · Orijinal ve optimize edilmiş sürümler nasıl tutulur?

- **Cevap / kural:** Onaylı kaynak değiştirilmeden optimize sürüm ayrı, eski aday tarihsel. C01 1024→256 ana doku, blink/pose/geometry sabit.
- **Tasarım durumu:** `onaylı`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R3
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-21-08 · AI üretiminde varsayım ve onay ayrımı nasıl kaydedilir?

- **Cevap / kural:** Konsept, model onayı, committed source, integration, CI ve device ayrı; AI ölçü tahmini gerçek ölçü değildir.
- **Tasarım durumu:** `onaylı`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R1, R2
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-21-09 · Varlık entegrasyonu için otomatik test, görsel kontrol ve oyun içi kontrol ne?

- **Cevap / kural:** Gerçek mesh render, yerel sayısal/visual, native fixture, kullanıcı onayı, CI/Android ve fiziksel cihaz ayrı.
- **Tasarım durumu:** `onaylı`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R1, R2
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-21-10 · CI, paketleme, sürüm ve geri dönüş süreçleri nasıl işler?

- **Cevap / kural:** Aktif main, scoped non-force write, kaynak ve test/handoff; Android packaging ayrı. O01 Actions iterasyon için değil.
- **Tasarım durumu:** `onaylı`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R1, R2
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-21-11 · Tekrarlanabilir üretim için araç sürümü, seed ve komutlar nasıl tutulur?

- **Cevap / kural:** Araç sürümü/seed/hash, üretici script, Drive kaynak ve native bankanın doğrulanması.
- **Tasarım durumu:** `onaylı`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R3
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

<a id="gdd-22"></a>

## 22 · MVP, prototip ve yol haritası

**Bölüm özeti:** —  
**Sorumlu:** —  
**Bağımlı karar ID'leri:** —  
**Son inceleme:** 2026-12-23

### GDD-22-01 · Oyunun en küçük anlamlı oynanabilir sürümü hangi deneyimi kanıtlar?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

### GDD-22-02 · MVP zorunlu mekanikleri, içerikleri ve sınırları nedir?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

### GDD-22-03 · Hangi sistemler geçici yer tutucu olabilir?

- **Cevap / kural:** Balta şeması ve örnek log görevi prototip; C03/C04 aday provider. Bunlar MVP kabulü değildir.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R4, R5; R3
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-22-04 · Hangi özellikler MVP dışında kalır ve neden?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

### GDD-22-05 · Her prototip hangi tasarım hipotezini test eder?

- **Cevap / kural:** Native visual model, 100 statik mob benchmark, tür davranış fixture ve uzun ekosistem ayrı hipotezler; tam gameplay kabulü değil.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R3
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-22-06 · Vertical slice hangi kalite seviyesini ve döngüyü kanıtlar?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

### GDD-22-07 · Milestone bağımlılıkları, teslim ölçütleri ve öncelikler nedir?

- **Cevap / kural:** Mob roadmap mevcut MOB_ECOSYSTEM_PLAN.md; model→rig→terrain→provider admission→test. Genel MVP kilometre taşı açık.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R1, R2; R6, R7
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-22-08 · İş yükü ve kapsam kısıtları nedir?

- **Cevap / kural:** Android performansı öncelikli; gerçek bütçe ölçümle. Gerekçesiz LOD/triangle cap yok.
- **Tasarım durumu:** `onaylı`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R1, R2
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-22-09 · Özellik iptal veya erteleme kararları hangi ölçütle verilir?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

### GDD-22-10 · Tam sürüme geçiş ve sürüm sonrası kapsam nedir?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

<a id="gdd-23"></a>

## 23 · Oynanış testleri ve kalite

**Bölüm özeti:** —  
**Sorumlu:** —  
**Bağımlı karar ID'leri:** —  
**Son inceleme:** 2026-12-23

### GDD-23-01 · Her temel mekanik hangi davranışla doğrulanır?

- **Cevap / kural:** Native focused regression, gerçek mesafe/hasar/temas ve kayıt/işlem fixture; her sistemin tam oyuncu kabul matrisi açık.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R1, R2; R3
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-23-02 · Çekirdek döngü hangi oyuncu testiyle doğrulanır?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

### GDD-23-03 · Görsel, işitsel, teknik ve tasarım kabul kriterleri ayrı ayrı nedir?

- **Cevap / kural:** Konsept, model, görsel onay, native runtime/CI/Android paket ve gerçek cihaz ayrı kanıt.
- **Tasarım durumu:** `onaylı`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R1, R2
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-23-04 · Mob davranışları hangi kontrollü ve uzun süreli senaryolarla ölçülür?

- **Cevap / kural:** Tür özel davranış, temas, habitat, 7/65 günlük ekosistem, popülasyon/döngü ölçümleri; uzun denge tam doğrulanmış değil.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R6, R7; R3
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-23-05 · Dünya üretimi hangi seed ve sınır durumlarıyla test edilir?

- **Cevap / kural:** Deterministik seed ve sektör geçiş testleri var; tüm seed adalet kapsamı açık.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R4, R5
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-23-06 · Cihaz, performans ve uzun oturum test matrisi nedir?

- **Cevap / kural:** Statik 100 mob benchmark ile hareket/AI/terrain/full gameplay ayrı. Fiziksel Android performans doğrulaması tamamlanmış sayılmaz.
- **Tasarım durumu:** `onaylı`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R3
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-23-07 · Kayıt/yükleme ve sürüm geçişi testleri ne?

- **Cevap / kural:** V4/V3 ayrı slot smoke, busy save guard; uzun save/migration/device kapsamı açık.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R4, R5
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-23-08 · Test katılımcısı, görevler, gözlem ve görüşme yöntemi nedir?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

### GDD-23-09 · Başarı eşikleri, regresyon ve hata sınıflandırması nasıl belirlenir?

- **Cevap / kural:** Regression korunur; yalnız numerical pass görsel kabul değil.
- **Tasarım durumu:** `onaylı`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R1, R2
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-23-10 · Test verileri, video, log, commit ve tekrar üretim adımları nasıl kaydedilir?

- **Cevap / kural:** SESSION_HANDOFF ve MOB_ECOSYSTEM_PLAN kaynak commit, CI, hash, log/artefakt kanıtlarını tutar.
- **Tasarım durumu:** `onaylı`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R1, R2; R3
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

<a id="gdd-24"></a>

## 24 · Tasarım denetimi, risk ve karar yönetimi

**Bölüm özeti:** —  
**Sorumlu:** —  
**Bağımlı karar ID'leri:** —  
**Son inceleme:** 2026-12-23

### GDD-24-01 · Hangi tasarım kararları mevcut kaynaklarda açıkça belirtilmiş?

- **Cevap / kural:** Onaylı kararlar AGENTS/Handoff; erişilebilir sesli S52 D-S52 altında. Kod değeri onay gibi işaretlenmez.
- **Tasarım durumu:** `onaylı`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R1, R2; V1 — 22–23 Aralık sesli GDD oturumu, erişilebilen S52 kesiti
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-24-02 · Kodda olan ama tasarımda açıklanmayan davranışlar hangileri?

- **Cevap / kural:** Prototip XP, tarif, açlık/HP, envanter sayıları tasarımın nihai dengesi değil.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R4, R5
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-24-03 · Tasarımda olup henüz uygulanmayan özellikler hangileri?

- **Cevap / kural:** S52 beceri sistemi tasarımı; C03/C04 terrain ve canlı admission; nihai cihaz kabulü açık.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** V1 — 22–23 Aralık sesli GDD oturumu, erişilebilen S52 kesiti; R3
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-24-04 · Çelişkili doküman, kod ve kullanıcı kararları nerede?

- **Cevap / kural:** Eski TAMU 2B/insansız plazma avatarı vs güncel 3B insansı görsel; lore kimliği ayrı doğrulama gerektirir. Tarihsel hız 4,5 m/s aktif V4 değil.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R1, R2; R3; R8
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-24-05 · Hangi varsayımlar doğrulanmadı; doğrulama yöntemi ne?

- **Cevap / kural:** Hız, HP, yaşam günleri, 4:1 av oranı ve prototip ekonomi geçici; gerçek oyuncu/uzun dönem simülasyon testi gerekli.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R6, R7; R3
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-24-06 · Hangi sistemlerin bağımlılıkları henüz tanımlanmadı?

- **Cevap / kural:** Beceri katalogu→yuva/kısayol sayısı; lore→Core/ölüm ve ilerleme; çekirdek döngü→MVP. Bunlar açık bağımlılıklar.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** V1 — 22–23 Aralık sesli GDD oturumu, erişilebilen S52 kesiti
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-24-07 · En yüksek tasarım, teknik, içerik ve üretim riskleri neler?

- **Cevap / kural:** Sesli kararların eksik transkripti, ekosistem uzun denge, mobil frame time, MVP ve lore boşlukları.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** V1; R2–R7
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-24-08 · Her risk için olasılık, etki, önlem ve tetikleyici ne?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

### GDD-24-09 · Hangi kararlar yeniden açılabilir; hangi kanıt gereklidir?

- **Cevap / kural:** Model/LOD değişimi ayrı kullanıcı görsel onayı; beceri sayılarına katalogdan sonra dönülecek.
- **Tasarım durumu:** `onaylı`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R1, R2; V1 — 22–23 Aralık sesli GDD oturumu, erişilebilen S52 kesiti
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-24-10 · GDD değişikliklerini kod, test ve içerikle eşleme yöntemi nedir?

- **Cevap / kural:** GDD ID→kaynak commit→kanıt; değişiklik günlüğü ve izlenebilirlik tablosu.
- **Tasarım durumu:** `onaylı`
- **Uygulama durumu:** `uygulanmış`
- **Kaynak / kanıt:** Bu belge
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

<a id="gdd-25"></a>

## 25 · Seviye tasarımı, karşılaşmalar ve keşif

**Bölüm özeti:** —  
**Sorumlu:** —  
**Bağımlı karar ID'leri:** —  
**Son inceleme:** 2026-12-23

### GDD-25-01 · İlk bölge oyuncuya hangi becerileri hangi sırayla öğretir?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

### GDD-25-02 · Bölge tipleri, güvenli/tehlikeli alanlar ve geçiş noktaları nasıl düzenlenir?

- **Cevap / kural:** Mevcut habitatlar orman zemini, açıklık, akarsu yakını, derin orman ve nemli çim; güvenli/tehlikeli bölge tasarımı açık.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R6, R7; R3
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-25-03 · Karşılaşma yoğunluğu ve keşif ödülleri nasıl dağıtılır?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

### GDD-25-04 · Yer işaretleri, görüş çizgileri, rotalar ve alternatif yollar nasıl tasarlanır?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

### GDD-25-05 · Karşılaşmalar sabit, rastgele veya sistemik mi?

- **Cevap / kural:** Sistemik mob davranışı ve deterministik spawn adayları; authored karşılaşma kapsamı açık.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R6, R7
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-25-06 · Oyuncu aynı yerde kaldığında veya geri döndüğünde ne değişir?

- **Cevap / kural:** Mob popülasyonu ve kaynak değişimi merkezi durum; uzak simülasyon elapsed time korur.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R1, R2; R6, R7
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-25-07 · İsteğe bağlı hedefler, gizli alanlar ve keşif ipuçları var mı?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

### GDD-25-08 · Kilitler, anahtarlar, çevresel engeller ve erişim şartları nedir?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

<a id="gdd-26"></a>

## 26 · Veri, gizlilik, güvenlik ve bakım

**Bölüm özeti:** —  
**Sorumlu:** —  
**Bağımlı karar ID'leri:** —  
**Son inceleme:** 2026-12-23

### GDD-26-01 · Hangi oyun verileri yerelde veya uzakta tutulur?

- **Cevap / kural:** Oyun V4 save yerelde; üretim kaynakları GitHub/Drive. Telemetri/online ürün politikası açık.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R4, R5; R3
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-26-02 · Telemetri gerekli mi; amaç, veri minimizasyonu ve izin kuralları nedir?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

### GDD-26-03 · Kayıt ve ayarların yedeklenmesi, dışa aktarımı ve silinmesi nasıl işler?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

### GDD-26-04 · Mod desteği veya harici veri girişi var mı; güven sınırı nedir?

- **Cevap / kural:** Eski TAMU-K-K AGENTS kullanıcı kararı: modlanabilir içerik, namespaced ID, data-only mod güven sınırı, TOML + görsel varlık hedefi. Aktif 3B kabulü/loader doğrulanmadı; eski mimari kopyalanmaz.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** R8
- **Bağımlılık / öncelik / not:** Tarihsel tasarım, güncel kapsam doğrulanacak.

### GDD-26-05 · Çökme, bellek yetersizliği ve kesintide kurtarma davranışı nedir?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

### GDD-26-06 · Güvenlik açıkları, bağımlılık güncellemeleri ve lisans denetimi nasıl ele alınır?

- **Cevap / kural:** Üçüncü taraf kaynak lisansı, hash, provenans ve güvenli import; mod/oyuncu veri güvenliği ayrıntıları açık.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R1, R2; R8
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-26-07 · Destek, hata bildirimi ve sorun tekrar üretimi hangi süreçle yürür?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

<a id="gdd-27"></a>

## 27 · İsteğe bağlı sistemler ve kapsam kapıları

**Bölüm özeti:** —  
**Sorumlu:** —  
**Bağımlı karar ID'leri:** —  
**Son inceleme:** 2026-12-23

### GDD-27-01 · NPC, sosyal ilişkiler ve görev sistemleri kapsam dahilinde mi?

- **Cevap / kural:** Örnek görev mevcut; NPC sosyal sistemler ve nihai quest kapsamı açık.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R4, R5
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-27-02 · İnşa, üs, evcilleştirme ve tarım sistemleri kapsam dahilinde mi?

- **Cevap / kural:** Kabin ve terrain inşa prototipi; üs, tarım, evcilleştirme nihai kapsamı açık.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R4, R5
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-27-03 · Çok oyuncu, kooperatif veya rekabet kapsam dahilinde mi?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

### GDD-27-04 · Modlama, harita editörü veya kullanıcı üretimli içerik kapsam dahilinde mi?

- **Cevap / kural:** Tarihsel modlanabilirlik kullanıcı kararı GDD-26-04. Aktif 3B uygulama ve kapsam teyidi açık.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R8
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-27-05 · Binek, araç, uçuş ve gelişmiş seyahat kapsam dahilinde mi?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

### GDD-27-06 · Boss, zindan veya yapılandırılmış karşılaşmalar kapsam dahilinde mi?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

### GDD-27-07 · Dinamik olay, fraksiyon veya dünya ekonomisi kapsam dahilinde mi?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

### GDD-27-08 · Her aday özellik hangi tasarım ilkesini ve çekirdek döngüyü destekliyor?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

### GDD-27-09 · Her aday özelliğin bağımlılığı, maliyeti ve kabul/ret gerekçesi ne?

- **Cevap / kural:** —
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `bilinmiyor`
- **Kaynak / kanıt:** —
- **Bağımlılık / öncelik / not:** —

<a id="gdd-28"></a>

## 28 · Terimler, dokümantasyon ve sürüm yönetimi

**Bölüm özeti:** —  
**Sorumlu:** —  
**Bağımlı karar ID'leri:** —  
**Son inceleme:** 2026-12-23

### GDD-28-01 · Oyundaki temel terimler ve kesin tanımları nedir?

- **Cevap / kural:** Voxel = görsel yön ve authoring; Core = geçmiş tasarım terimi, güncel işlev açık; mob = yaşayan oyun varlığı; slot ≠ shortcut.
- **Tasarım durumu:** `açık`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R1, R2; V1 — 22–23 Aralık sesli GDD oturumu, erişilebilen S52 kesiti; R8
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-28-02 · Birim, ID ve adlandırma sözlüğü nedir?

- **Cevap / kural:** m/s, HP, s, stable model IDs O01/C01–C05; 5/20/80 cm standardı.
- **Tasarım durumu:** `onaylı`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R1, R2
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-28-03 · Kanonik GDD konumu, bakım sorumlusu ve güncelleme kuralı nedir?

- **Cevap / kural:** Kanonik living GDD bu repo main/GDD.md; tek belge, aynı ID korunur, yeni kararlar aynı alan ve günlükte güncellenir.
- **Tasarım durumu:** `onaylı`
- **Uygulama durumu:** `uygulanmış`
- **Kaynak / kanıt:** Kullanıcının GitHub'a kaydetme talebi
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-28-04 · Tasarım değişikliğini kim ve nasıl onaylar?

- **Cevap / kural:** Kullanıcı tasarım/görsel kabul yetkilisi; öneri, varsayım, kod uygulaması ve onay ayrı. Ayrıntılı proje kuralı AGENTS.
- **Tasarım durumu:** `onaylı`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R1, R2
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-28-05 · Sürüm geçmişi ve eski kararların korunması nasıl yapılır?

- **Cevap / kural:** Git geçmişi, aşağıdaki B13; yeni karar eskisini sessizce silmez.
- **Tasarım durumu:** `onaylı`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R1, R2; bu belge
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-28-06 · Kaynaklar, commitler, referanslar ve test kanıtları nasıl bağlantılanır?

- **Cevap / kural:** Kaynak dizini ve GDD ID ile izlenebilirlik; source commit, test ve gerçek cihaz ayrımı.
- **Tasarım durumu:** `onaylı`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** R1, R2; bu belge
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

### GDD-28-07 · Belge kapsamı ne zaman tamamlanmış sayılır?

- **Cevap / kural:** Tüm sorular yanıtlanmalı, gerekçeli ertelenmiş/kapsam dışı veya açık iş olarak izlenmeli; tasarım kapanışı uygulama tamamlanması değildir.
- **Tasarım durumu:** `onaylı`
- **Uygulama durumu:** `kısmi`
- **Kaynak / kanıt:** Kabul edilen Living GDD şablonu
- **Bağımlılık / öncelik / not:** Kalan ayrıntılar açık.

<a id="mob-records"></a>

# MOB / BAL — mevcut prototip ve aday değerleri

R6/R7 ve R3 kaynakları; hız m/s, HP ve porsiyonlar geçici oyun dengesi, doğrudan kullanıcı nihai sayı onayı değildir. C03 ve C04 normal spawn kabulü değildir.

| Tür | HP | Yürüme / diğer hızlar | Rol / habitat | Başlangıç / olası slot | Leş | XP |
|---|---:|---|---|---|---:|---:|
| Orman Geyiği | 45 | 0,30 / trot 0,62 / run 1,15 / yetişkin kaçış 2,70, yorgun 2,35, yavru 1,65, yaşlı 1,85 | temkinli sosyal otçul | 2 / 4 | 2 | 15 |
| C01 Fısıltı Tavşanı | 24 | 0,36/1,08 ≈0,33; hop 0,62/0,86; run 0,90/0,70; flee 1,04/0,60≈1,73 | temkinli otçul, orman zemini | 2 / 4 | 1 | 8 |
| C02 Kabuk Sırtı | 120 | 0,45 / trot 0,80 / charge 1,25 | sürü savunması, akarsu yakını | 5 / 10 | 3 | 25 |
| C03 Taşkabuk | 180 | 0,40 / run 0,95 | yalnız savunmacı otçul, açıklık; trial | 0 / 1 | 6 | 50 |
| C04 Yosun Gezginciği | 52 | 0,15 / kaçış 0,425 (boyut adayı) | nemli orman zemini, küçük otçul; registry dışında | aday 1 / 2 | 2 | — |
| C05 İz Avcısı | 85 | 0,85 / stalk 0,58 / trot 1,25 / run 2,20 | derin orman, etçil | 1 / 2 | 2 | — |
| O01 insan | 100 | 1,40 kuru / 0,77 sığ / 0,48 swim | oyuncu | — | — | — |

C02: 14 plaka ×24 HP, alarm 5,5 m, panik 3 m, bellek 8 s, 2,05 m savunma, 12 hasar; sürü davranışı. C05: görüş 10, işitme 18, koku 12 m; menzil 1,8 m, hasar 22, ısırma temas 0,43 s ve klip 1,2 s; meal 120 s. C03: 24 strike, 3 m menzil, %30 HP altında kaçış; ivme 0,75, kaçış ivmesi 1,0, fren 1,1, dönüş 0,9 rad/s; saldırı teması 1,041667 s, klip 2,083333 s; ot koparma 1,85 s, tüketim 3,6 s, klip 5 s. C04: 0,50 uniform staged scale, 1,0855×0,7403×0,6082 m, 0,625 m çene hasar menzili, 7+7 iki temas, %35 HP altında kaçış, 7 s bellek, 0,395/0,38 m ot/çiğ menzili, 12 m yuva, 96 spawn adayı, 4 m içinde ağaç ve nemli terrain material 6; 60 s regrowth. C04 küçük boyut source grid değişimi değildir; kullanıcı görsel kabulü, step_up/down ve gerçek canlı spawn/save açık.

| Tür | Olgun / yaşlı / ölüm günü | Doğum aralığı (gün) |
|---|---|---|
| Geyik | 6 / 30 / 42 | 3 |
| C01 | 3 / 15 / 22 | 3 |
| C02 | 10 / 45 / 60 | 5 |
| C03 | 18 / 70 / 90 | 12 |
| C04 | 6 / 24 / 34 (aday) | — |
| C05 | 8 / 36 / 48 | 7 |

Geçici av:avcı oranı 4; uzun süreli nesil dengesi açık. Fiziksel Android performansı bu doküman çalışmasında ölçülmedi.

## Varlık kanıtı

C03: onaylı V4 3336 üçgen, 8745 UV-split vertex, 93 ownership grubu, 256² albedo; 18 kemik, 8 klip; bir native mesh/material, normal map ve otomatik LOD yok. C04: 3276 tri, 7004 UV vertex, 103 part/kemik, 256² albedo, 8 klip (idle/walk/run/feed/drink/defend/hurt/death); Naturalist 2.0.7 MIT animasyon tanımları uyarlaması; step_up/down açık. C01: 2258 tri, 4516 vertex, 31 kemik/parça, 17 klip, ana albedo 256², blink atlas 128×1152 ayrı. Tam kaynaklar ve hashler R3'te.

<a id="record-templates"></a>

# Ek A · Tekrar kullanılabilir kayıt şablonları

Yeni kayıt açarken mevcut ID ve kaynağı koru; alanlar boşsa — kullan. Bu 13 şablon kompakt alan sözleşmesi biçiminde tutulur.

| Tür | Alanlar |
|---|---|
| MEC | ID; amaç; tetikleyici; önkoşul; girdi/çıktı; süre; maliyet; durum geçişi; iptal; edge case; UI; bağımlılık; denge; kaynak; kabul/test; tasarım ve uygulama durumu |
| MOB | ID; ad; rol; habitat; boyut; HP; hız/ivme; algı; davranış; beslenme; sosyal; saldırı; yaşam evreleri; üreme/göç; leş/ödül; kaynak model; animasyon; performans; kayıt; kabul |
| BIO | ID; iklim; topoğrafya; malzeme; flora/fauna; su; kaynak; risk; geçiş; keşif; dağılım; seed; kabul |
| ITEM | ID; ad; tür; elde etme; kullanım; slot/yığın; ağırlık; dayanıklılık; değer; üretim; kaynak; görsel; test |
| REC | ID; girdi; çıktı; miktar; istasyon; süre; önkoşul; iptal; XP; hata; kaynak; kabul |
| ASSET | ID; referans; source; sahiplik; pivot; ölçü; tri/vertex; UV; albedo; malzeme; runtime; lisans; SHA; onay; test |
| ANIM | ID; rig; klip; süre; hız; stride; temas; olay; geçiş; ikincil hareket; donor/lisans; render; kabul |
| AI | ID; durum; öncelik; algı; koşul; hedef; eylem; çıkış; bellek; budget; distant sim; test |
| BAL | ID; parametre; değer/birim; alt/üst sınır; gerekçe; varsayım; kaynak; test; onay |
| UI | ID; ekran; amaç; bilgi; girdi; akış; hata; erişilebilirlik; çözünürlük; kabul |
| LORE | ID; olay/varlık; tarih; gerçek; karakter/oyuncu bilgisi; kaynak; çelişki; mekanik ilişki; onay |
| TEST | ID; hipotez; commit; ortam; hazırlık; adım; beklenti; sonuç; kanıt; hata; tekrar |
| MILE | ID; amaç; kapsam; kapsam dışı; bağımlılık; çıktı; kabul; sahip; durum; kanıt |

<a id="ledgers"></a>

# Ek B · Yaşayan kayıtlar ve denetim tabloları

## B1. Karar günlüğü

| ID | Tarih | Karar | Durum | İlgili GDD | Kanıt |
|---|---|---|---|---|---|
| D-S52 | 2026-12-22/23 | sınırlı beceri slotu, daha sınırlı aktif kısayol; pasifler HUD kısayolunda yok | onaylı kısım; sayılar ertelendi | 11-02, 11-03, 18-01, 18-02, 18-08 | V1 |
| D-STYLE | 2026-12-22 | organik mesh model bazlı onay; 256² başlangıç runtime albedo | onaylı | 15-02, 15-05, 15-08 | R2,R3 |
| D-ARCH | 2026-12-12 | tek ECS-Lite mob otoritesi, exact critical interaction | onaylı | 08-12, 20-04 | R2,R6 |
| D-ANIM | 2026-12-12 | kara moblarında step_up/down admission | onaylı | 16-02 | R2 |

## B2. Açık sorular

| ID | Konu | Durum | Bağımlılık |
|---|---|---|---|
| Q-RECOVER | Sesli S1–S51 cevaplarını tam kaynak metinden kurtar | açık, kaynak erişimi yok | GDD ID eşleme |
| Q-S52 | Pasif etkinin yuva/etkinleştirme şartı ve slot adetleri | ertelenmiş/belirsiz | beceri kataloğu |
| Q-S53 | Ölüm, yeniden doğma, eşya ve Core kaybı | açık, yanıt verilmedi | lore/ilerleme |
| Q-CORE | Core ve Büyük Sistem hakkında yeni görüşme kararları | açık, özgün cevap erişilemedi | hikâye kanonu |
| Q-MVP | Nihai oyuncu hedefi, çekirdek loop ve MVP | açık | 01–03, 11–12, 22 |

Tüm diğer açık sorular kendi GDD ID'sinde tutulur.

## B3. Varsayımlar
| ID | Varsayım | Kaynak | Doğrulama |
|---|---|---|---|
| A-BAL | HP, hız, XP, tarif, yaşam günleri prototip değerleri | R3–R7 | gerçek gameplay ve uzun simülasyon |
| A-C04 | 0,50 boyut, staged davranış | R3 | gerçek Godot/terrain ve görsel kabul |

## B4. Çelişki kaydı
| ID | Çelişki | Geçerli yaklaşım | Durum |
|---|---|---|---|
| C-01 | eski 2B plan vs güncel 3B | güncel R1/R2 otoritatif | çözülmüş mimari |
| C-02 | geçmiş plazma avatar vs O01 insansı görsel | görsel kimlik belli, lore açık | açık |
| C-03 | C03 visual-only eski metin vs yeni trial provider | trial normal spawn 0, admission açık | kısmi |
| C-04 | eski 4,5 m/s V3 vs V4 1,4 | aktif V4, eski test korunur | çözülmüş |

## B5. Tasarım → kod → test izlenebilirliği
| GDD ID | Kaynak | Uygulama | Test/kanıt |
|---|---|---|---|
| 11-02,18-01 | V1 | bilinmiyor | onaylı tasarım, kod testi yok |
| 04-03 | R3,R4 | V4 hız seçimi | R3 smoke raporu; fiziksel cihaz açık |
| 08-12 | R2,R6 | mob_runtime.gd | mevcut regression, bu oturumda çalıştırılmadı |
| 16-02 | R2,R3 | C03/C04 admission açık | kaynak ve görsel ayrımı |

## B6. Sistem etkileşim matrisi
| Kaynak | Hedef | İlişki | Durum |
|---|---|---|---|
| beceri kataloğu | yuva/kısayol | sayıları belirler | ertelenmiş |
| nav | animasyon | gerçek mesafe/temas | mevcut |
| ihtiyaç | HP | sıfırda hasar | prototip |
| avcı | leş/otçul popülasyonu | gerçek tüketim/ölüm | kısmi |
| kaynak | craft/inşa | atomik girdi/çıktı | prototip |

## B7. Risk kaydı
| Risk | Etki | Önlem | Tetikleyici |
|---|---|---|---|
| Kayıp görüşme metni | tasarım kaybı | doğrulanmış cevapları sakla, eksikleri açık tut | özgün metin bulununca |
| Ekosistem dengesizliği | yerel yok oluş | uzun test, tür ayarı | nesil düşüşü |
| Android bütçesi | düşük FPS/bellek | gerçek cihaz ölçümü | frametime/thermal |
| Geometri/rig uyumsuzluğu | clipping/terrain hata | gerçek poz ve terrain gate | her aday |

## B8. İçerik ve varlık envanteri
MOB tablosu ile R3/R6'da tutulan aktif kaynak kayıtlarına bak; yeni paralel katalog oluşturma.

## B9. Denge değerleri
MOB/BAL tablosu ve GDD-04/05/06/09/10/14 değerleri; nihai onaylar açık.

## B10. Kapsam ve öncelik matrisi
| Konu | Kapsam | Öncelik |
|---|---|---|
| sesli karar kurtarma | dokümantasyon | P0 |
| vizyon/lore/çekirdek loop | açık | P0 |
| beceri slot sayıları | katalog sonrası | P1/P2 ayrımı açık |
| animated mob impostor | ölçüm ve ayrı onay olmadan kapsam dışı | — |

## B11. Kaynak dizini

- R1: [README.md](https://github.com/TheOsmanYILDIRIM/TAMU-Voxel/blob/497c446a2b70e1c88d485dc8f96ddeadd0b32d81/README.md).
- R2: [AGENTS.md](https://github.com/TheOsmanYILDIRIM/TAMU-Voxel/blob/497c446a2b70e1c88d485dc8f96ddeadd0b32d81/AGENTS.md), [voxel3d/README.md](https://github.com/TheOsmanYILDIRIM/TAMU-Voxel/blob/497c446a2b70e1c88d485dc8f96ddeadd0b32d81/voxel3d/README.md).
- R3: [SESSION_HANDOFF.md](https://github.com/TheOsmanYILDIRIM/TAMU-Voxel/blob/497c446a2b70e1c88d485dc8f96ddeadd0b32d81/SESSION_HANDOFF.md), 22 Aralık güncel C01/C03/C04/O01 kayıtları.
- R4: [voxel3d/game.gd](https://github.com/TheOsmanYILDIRIM/TAMU-Voxel/blob/497c446a2b70e1c88d485dc8f96ddeadd0b32d81/voxel3d/game.gd), [project.godot](https://github.com/TheOsmanYILDIRIM/TAMU-Voxel/blob/497c446a2b70e1c88d485dc8f96ddeadd0b32d81/project.godot); kod özeti önceki inceleme.
- R5: [voxel3d/scale.gd](https://github.com/TheOsmanYILDIRIM/TAMU-Voxel/blob/497c446a2b70e1c88d485dc8f96ddeadd0b32d81/voxel3d/scale.gd), [voxel3d/world_rules.gd](https://github.com/TheOsmanYILDIRIM/TAMU-Voxel/blob/497c446a2b70e1c88d485dc8f96ddeadd0b32d81/voxel3d/world_rules.gd), [voxel3d/world.gd](https://github.com/TheOsmanYILDIRIM/TAMU-Voxel/blob/497c446a2b70e1c88d485dc8f96ddeadd0b32d81/voxel3d/world.gd); önceki inceleme.
- R6: [voxel3d/MOB_ECOSYSTEM_PLAN.md](https://github.com/TheOsmanYILDIRIM/TAMU-Voxel/blob/497c446a2b70e1c88d485dc8f96ddeadd0b32d81/voxel3d/MOB_ECOSYSTEM_PLAN.md), [voxel3d/mob_config.gd](https://github.com/TheOsmanYILDIRIM/TAMU-Voxel/blob/497c446a2b70e1c88d485dc8f96ddeadd0b32d81/voxel3d/mob_config.gd); önceki inceleme.
- R7: [voxel3d/taskabuk_population.gd](https://github.com/TheOsmanYILDIRIM/TAMU-Voxel/blob/497c446a2b70e1c88d485dc8f96ddeadd0b32d81/voxel3d/taskabuk_population.gd), [voxel3d/yosun_gezgincigi_population.gd](https://github.com/TheOsmanYILDIRIM/TAMU-Voxel/blob/497c446a2b70e1c88d485dc8f96ddeadd0b32d81/voxel3d/yosun_gezgincigi_population.gd), R3; prototip/aday.
- R8: [TAMU-K-K/AGENTS.md](https://github.com/TheOsmanYILDIRIM/TAMU-K-K/blob/main/AGENTS.md), tarihsel tasarım; güncel 3B mimari otoritesi değildir.
- V1: 22–23 Aralık 2026 sesli GDD görüşmesinin erişilebilir S52 kullanıcı ifadeleri ve S53'ün yanıtsız soru kaydı.

## B12. Terimler sözlüğü
Slot: kullanılabilir beceri yuvası; shortcut: savaş HUD üzerinde aktif becerinin daha sınırlı hızlı erişimi. Core: güncel lore işlevi henüz kurtarılmamış eski tasarım terimi. Trial: normal dünya spawn yetkisi olmayan aday. Native: gerçek Godot kaynak/uygulama, görsel render tek başına kanıt değil.

## B13. Belge değişiklik geçmişi
| Sürüm | Tarih | Değişiklik |
|---|---|---|
| 0.1.0-template | 2026-12-22 | 28 bölüm, 285 soru, boş şablon |
| 0.2.0-recovery | 2026-12-23 | erişilebilir S52 kararı, repo ilk doldurma, tüm soru ID'leri, kompakt ekler; S1–S51 kaynak eksikliği açık |

## B14. Bölüm kapanış kontrolü
- [ ] Tüm sorular yanıtlandı veya gerekçeli ertelendi/kapsam dışı.
- [ ] Çelişkiler kapatıldı ya da açık kaydı var.
- [ ] Kararlar gerçek kullanıcı veya yetkili kaynağa bağlı.
- [ ] Uygulama ve test kanıtları tasarımdan ayrı.
- [ ] Sesli S1–S51 cevapları kurtarıldı ve kaynak eşlemesi tamamlandı.

<a id="sources"></a>

# Ek C · Metodoloji
Kullanıcı tarafından kabul edilen Living GDD yaklaşımı: [Game Doc Forge](https://github.com/MisterVitoPro/gdd), [GDD Living Template System](https://github.com/AbdullahAsaadGhaliHamza/GDD-System). Bu belge onların özgün parser formatı değildir; proje için uyarlanmış 285 soru şablonudur.
