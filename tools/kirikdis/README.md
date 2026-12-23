# Kırıkdiş — V6 TOVS, 512²

2026-12-23: Kullanıcının tür düzeltmesi: iki ayaklı T-Rex benzeri V6 model Kırıkdiş'e aittir, İz Avcısı (C05) değildir. [Kanonik konsept](https://github.com/TheOsmanYILDIRIM/TAMU-K-K/blob/main/docs/bestiary/kirikdis.md): orman kenarı, kısa kavrayıcı ön uzuvlar, digitigrad arka bacaklar, mineralize kuyruk topuzu. Kesin konsept/model görsel karşılaştırması henüz yapılmadı.

- `approved_v6_512.glb`: 3.062.924 B; SHA256 `39288c756f1af12fbe1dc56af60bbf6e7a5be78df967500a2e723560b86266d3`, Git blob `f6291cb4550b74b337ad7223e5fe0020febaa6f8`. Dosya yeniden üretilmedi; aynı blob taşındı.
- 5.774 üçgen, 17.322 GPU vertex, 38 kemik, 11 klip, 512² albedo, normal map yok. [TextureCraft kaynak ZIP](https://drive.google.com/file/d/1BxTQ6bWB5OuBPR5SD8rPsjb9lM7UkfZv/view).
- Native kaynak: `voxel3d/data/kirikdis_v6.zip`; `voxel3d/kirikdis_visual.gd`. Yeniden üretim: `node tools/kirikdis/bake_v6.js`. Önceki adayın kaynak bake ve skin parity kontrolü geçti (maksimum hata 0.0000634891112), ancak görünür dokulu önizleme testi başarısız oldu; Android adımı çalışmadı. [CI](https://github.com/TheOsmanYILDIRIM/TAMU-Voxel/actions/runs/51385323460).

Kırıkdiş bağımsız canlı tür olarak entegre edilir; iki ayaklı arazi hareketi/temas, av ve olay eşlemesi, kayıt/leş yönlendirmesi, Godot görsel/regresyon/Android kabul testleri henüz tamamlanmamıştır. V6 kaynak kesişme kusurları da açık. Gerçek C05 İz Avcısı dört ayaklı runtime ve kayıtları aynen korunur. Yeni/revize mob ana albedo standardı 512² korunur.

## Flat-ground live integration
Branch `asset/kirikdis-v6-integration`: one independent Kırıkdiş with stable ID `core:kirikdis`, shared bounded hunter planner/event/corpse/save authority, separate visual/clip mapping; provisional C05 gameplay tuning reused (not biological canon), no births, no step traversal. Android archive included and CI adds native gameplay test. Orientation, foot locking, true contact, clip impact and visible render remain unverified; The user explicitly requested main integration before full visual/regression acceptance. Default surface spawn enabled; known animation limitations remain open. Existing C05 remains separate. Candidate CI was still running at integration time: https://github.com/TheOsmanYILDIRIM/TAMU-Voxel/actions/runs/51388327574.

## CI follow-up
3D CI reported six registry/terrain contract failures: old capacity expectations predate the extra hunter; Kırıkdiş has no accepted distance-keyed terrain sampler. Update exact capacity expectations (11 default corpse slots, 12 with second C05, 13 total configured actors including legacy) and independent ID/portion assertions. Explicitly test flat-only restriction and source step clip sampling; existing species retain full terrain contract checks. This is not an approval of two-foot ledge contact. Godot gameplay and Android rerun pending.

## Population follow-up
Normal 65-day observation recorded combat death on day 10 and no replacement. Enable adult migration only, no births: target one live individual when prey supports it; capacity two records to allow one corpse alongside replacement. Generalize generated hunter ID save/restore/corpse routing and validate actual migrant save round-trip. Observation now reports all registered native species and counts both hunters as predators. Dense observation gets a longer wall-clock allowance (same 65 days and 60 Hz). Kabuk gait fixture removes every active hunter, not only C05; unchanged planted-foot tolerances. Verification pending.
