# C05 — İz Avcısı V04

Kullanıcının son onaylı tasarımının düzenlenebilir kaynak arşivi: `source_v04.zip` (SHA256 `bd3232441a4d9203c4c96cb9c080a5bb469b0350e5ff4b5b1377bba3eb673f27`). 39 rijit parça, 3641 hücre, 5 cm küpler, 982 quad / 1964 üçgen. Y yukarı, +Z ileri. 512 ve 1024 atlaslar kendi UV mesh'leriyle kullanılmalı.

Arşivi bu üç özgün `painted_*.png` paftasıyla aynı geçici dizine açın; üretim ayrıntıları arşivde `README.md` ve `C05_ANIMATION.md`. PNG atlas kopyaları kayıpsız WebP'den geri üretilebilir. Paftalar değiştirilmedi; SHA256:
- üst: `624bde95ee556f320e44886cc90c16302ef9ccc9486dfe50db783a0d2286a3fa`
- yatay: `7505d3548971f140a5a5bf7385c057bb13aa0c1f0ab403e0df11e1cb692f99b5`
- alt: `edfbd08b6cfb754b56f0bd93f159b5949ef02552849982e1ea66ab1c42a4834f`

Kaynak arşivi dışında GLB/FBX/OBJ yok. Sonraki adım aynı geometri/UV korunarak native Godot rig ve animasyonları tasarlamak; eklem pivotları henüz sonlandırılmadı. Bu kaynak dizini runtime'a bağlanmaz; avcı davranışı, Godot renderı ve cihaz testi henüz yok.

## Onaylı animasyon kaynakları — 2026-12-12

Kullanıcı V04 kedi yürüyüşlerini, V05 çita esinli dönüşleri ve V06 sonrası kesintisiz oyun-kamerası önizlemesini onaylayarak kaynakların GitHub'a aktarılmasını istedi. `animations_approved.zip` — 77.709 bayt, SHA256 `62d4512d62c0f4be8745c63ee1511e112f706e5556ae1f7e3a61a8cea9ed1cc3`, Git blob `916f7071dec8319859cbb221733d571095aa3db9`. 34 klip/rota ve 18 saniyelik kesintisiz önizleme; düzenlenebilir Python hareket algoritmaları, rig/pivot verileri, kaynak parmak izleri, render ve denetim betikleri ve raporlar arşivde. Geçerli dispatch ve yeniden üretim komutları iç README.md'de. Eski V03 yürüyüş/saldırı eğrileri geçerli set yerine kullanılmaz.

39/39 hücre/renk parmak izi eşleşmesi; 39 parça, 3641 hücre, 741 parça çifti. 240 Hz örneklem: düz hareketler 1053, dönüşler 4074, davranışlar 10595, bekleme/dinleme 1346, kesintisiz akış 4320 = 21388 poz. Yeni çakışan çift, kaynak parent temas kopması, incik/pati penetrasyonu veya basan pati kayması tespit edilmedi. Akışta ilk 60 Hz taramasındaki 14 sorunlu kare için küçük sahneye özgü baş, hock, diz yönü ve kuyruk kökü düzeltmeleri yapıldı; son 240 Hz taraması temiz, kritik kareler render edildi. Kaynak geometrinin 65 mevcut örtüşen çifti ayrı tutulur. Dönüşlerde nominal havadaki IK hedefi en çok 3,483 mm, akışta 1,304 mm düzeltilir; gerçek basan hedefler korunur. Örneklemeli SAT, sürekli çarpışma garantisi değildir.

Bu commit kaynak arşivleme ve yerel önizleme kabulüdür, native Godot/Android entegrasyonu değildir. Boyalı atlasın deforme gövdeye UV aktarımı, gerçek arazi IK, genel animasyon geçiş denetleyicisi, canlı av hedefiyle bağlantı, CI ve cihaz doğrulaması açık. Ölüm pozunda kalın uyluk nedeniyle gövde yaklaşık 11 cm yukarıda kalır; beslenme/içme yükseltilmiş hedef varsayar. Orijinal model, gameplay, save/nav ve diğer varlıklar değişmedi.

## Native runtime — C05

`python tools/bake_iz_avcisi.py` checks both original archive hashes, splits only torso UV quads along the original 5 cm planes, and compiles all 34 source clips into shared native ArrayMesh/Skin transforms and the original 512 atlas. The runtime samples the approved poses; gait phase follows travel distance, with four bounded terrain/anchor corrections. Native arbitrary turns and crossfades are adaptations and not covered by the source SAT acceptance. One surface hunter uses the shared hunting/carcass authority. A 0.35 s decision interval, retained prey ID, nearest adult guard, six-second pressure timeout, three-second recovery and four local neighbor checks replace new whole-map search requests. Initial movement stays on dry equal-height patches; no new pathfinding worker. CI, visual and physical Android acceptance are separate.


## C05 — İz Avcısı V6 TOVS, onaylı 512² kaynak (2026-12-23)

Kullanıcı AI kaynaklı onarılmış iki ayaklı İz Avcısı'nın 512² TextureCraft albedosunu onayladı, GitHub ve oyun entegrasyonu istedi. Bundan sonraki yeni/revize canlı mob ana albedo standardı 512²; eski onaylı kaynaklar sessizce değiştirilmez. Kaynak GLB `tools/iz_avcisi/approved_v6_512.glb` (3.062.924 B, SHA256 `39288c756f1af12fbe1dc56af60bbf6e7a5be78df967500a2e723560b86266d3`, Git blob `f6291cb4550b74b337ad7223e5fe0020febaa6f8`). 5.774 üçgen, 17.322 UV/normal-split GPU vertex, 38 kemik, 11 klip, tek albedo, normal map yok. [512² Drive yedeği](https://drive.google.com/file/d/1t5PRYt40ulARcDSBX1XbJcb8GQ-s8sMN/view); [tam kaynak TextureCraft ZIP](https://drive.google.com/file/d/1BxTQ6bWB5OuBPR5SD8rPsjb9lM7UkfZv/view), SHA256 `2a6874d802bad8e2884ddaca977e4fface086a51084f5a8fe65a0a290c8ba240`.

Mevcut C05 native 39+ rigid transform slot, 34 klip, dört ayak IK/terrain ve avcı/save sözleşmesi farklıdır; yeni iki ayaklı V6'nın 11 klibi bunların doğrudan yerine geçemez. Yerel V6 kesişme denetiminde kalan sorunlar (özellikle çene, ölüm/ara kare ve basamak) açık; görsel kaynak onayı, hareket/terrain kabulü değildir. Yeni kaynak oyun importundan `tools/iz_avcisi/.gdignore` ile ayrıdır. Native iki-ayaklı adaptör, gait/event mapping, 20 cm terrain temas ve mevcut C05 regresyonları geçmeden canlı provider değiştirilmez. Mevcut runtime, ID, spawn, save, AI ve diğer varlıklar korunur. Beyin DirectSync snapshot/write-back doğrulanmadı; yeni görev/receipt yok.

