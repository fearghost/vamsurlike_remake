# UI Asset Generation Prompts (dark-fantasy menu overhaul)

`vamsurlike_remake/assets/ui/`의 프로그래매틱(PIL) 에셋 5종을 AI 이미지 생성 서버
(ComfyUI / A1111 / SDXL / Flux / SD3 등 표준 T2I 백엔드)에서 교체 생성하기 위한
프롬프트 모음. 프롬프트는 영어(모델 호환성), 설명은 한국어.

## 사용법 (교체 절차)

1. 아래 프롬프트로 이미지 생성.
2. **파일명·최종 픽셀 크기 유지**하고 `vamsurlike_remake/assets/ui/`의 동명 파일을 교체:

   | 파일 | 최종 크기 | 사용 방식 |
   |------|-----------|-----------|
   | `menu_bg.png` | 1280×720 (16:9면 아무거나) | 전체 화면 배경 (STRETCH_SCALE) |
   | `title_logo.png` | 1000×300 비율 유지 | 너비 620px으로 스케일, 화면 중앙 (640,168) |
   | `emblem_sword.png` | 120×170 비율 유지 | 너비 **28px**로 축소 렌더 — 실루엣 단순하게 |
   | `button_frame.png` | 96×64 (또는 4:1 예: 512×128) | 버튼 9-slice(마진 8) 또는 전체 배경 |
   | `card_frame.png` | **320×455 정확히** | 1:1 붙여넣기 (9-slice 금지 — 비율 틀어지면 장식 왜곡) |

3. Git에 반영 → push → CI(Godot 재임포트 자동). 코드 수정 불필요 — 경로는
   `res://assets/ui/*.png`로 고정 참조.
4. 배경(menu_bg)은 코드 위에 타이틀(y≈75–260)·버튼(y≈300–490)이 얹히므로
   **중앙 수평대는 어둡고 한산하게** 생성. 아치 프레임은 양쪽 끝에 닿게.

## 공통 스타일 앵커 (모든 에셋에 동일하게 붙여 세트를 통일)

```
dark fantasy, gothic, 90s Korean PC SRPG aesthetic (Genesis 2 style),
muted desaturated palette of deep blue-black night with aged gold and dark
steel accents, painterly matte-painting quality, dramatic soft lighting,
atmospheric haze, melancholic solemn mood, highly detailed, no text, no watermark
```

공통 팁:
- 5종은 **같은 seed + 같은 스타일 앵커**로 생성하면 세트 통일이 잘 됨.
- 투명 배신이 필요한 에셋(title_logo, emblem_sword)은 단색 배경
  (`#00FF00` 또는 `#FF00FF`)으로 생성 → 크로마 키(GIMP/ImageMagick/PIL) →
  PNG 저장. 메탈릭 에셋은 초록 스크린 스피일 주의 — despeckle/despill 후처리.
- 생성 해상도는 SDXL 권장값(아래 각 항목)으로 받고 **LANCZOS로 다운스케일** —
  최종 크기가 작을수록 선명해짐.
- 타이포가 못 쓰는 모델(SDXL base)은 title_logo의 B안(플레이트만 생성 +
  텍스트 합성) 사용.

---

## 1. menu_bg.png — 메인 메뉴 배경 (1280×720)

**용도**: 메인 메뉴/캐릭터 선택/게임 오버 전체 배경. 밤 대성당 + 보름달 +
성 실루엣 + 고딕 아치 프레임 + 포그 + 브레이저 2개.

**Positive**

```
dark fantasy game main menu background, wide night landscape, a majestic
gothic cathedral fortress silhouette rising on dark cliffs, tall pointed
spires and slim towers, one large glowing rose window and a few small amber
lit windows, an enormous pale full moon with a soft halo high in the upper
right sky, dense starry night sky, layered bands of low mist drifting around
the castle base, two small braziers with warm orange flames glowing in the
lower left and lower right foreground, the whole scene framed by a dark
ornate gothic pointed arch with stone pillars along both edges, deep
blue-black and aged gold palette, painterly matte painting, atmospheric
perspective, melancholic solemn mood, 90s PC SRPG aesthetic, extremely
detailed, central area kept dark and uncluttered
```

**Negative**

```
text, letters, words, watermark, signature, characters, people, faces,
creatures, bright daylight, oversaturated colors, neon, modern city,
anime style, flat vector, low quality, blurry, jpeg artifacts, crooked
frame, busy center
```

**설정**: SDXL 1344×768 → 1280×720 다운스케일 (또는 1280×720 직접). steps 30–40,
CFG 6–8, DPM++ 2M Karras.
**체크**: 아치기둥이 양 끝 x=0/1280에 닿을 것 · 달이 우상단(아치 안쪽) ·
장미창/불빛 창이 중앙 y<300 영역에 몰리지 않을 것.

---

## 2. title_logo.png — 타이틀 로고 (1000×300, 투명)

**용도**: "GENESIS 2 REMAKE" 메탈릭 로고. 화면 (640,168) 중앙, 너비 620px.

**A안 — 텍스트 렌더 지원 모델 (Flux.1, SD3.5, Ideogram 등)**

```
metallic fantasy game title logo, the words "GENESIS 2" in large ornate
beveled serif capital letters, brushed dark steel with aged gold edges and
sharp gothic flares, subtle cold blue rim light from above, the smaller word
"REMAKE" centered below between two thin gold rules, isolated on a solid
pure green background (#00FF00), centered composition, dark fantasy logo
design, high detail, no other text
```

Negative: `misspelled words, extra letters, gibberish text, blurry lettering,
watermark, background scenery, characters, cropped letters, double exposure`

**B안 — SDXL base 등 텍스트 불가 모델 (플레이트만 + 텍스트 합성)**

```
ornate horizontal metallic plaque, dark steel and aged gold gothic filigree
frame with sharp corner flares, empty dark center panel, brushed metal
texture, isolated on a solid pure green background (#00FF00), flat frontal
view, dark fantasy UI design, high detail
```

→ 생성 후 "GENESIS 2 / REMAKE" 텍스트는 PIL/GIMP로 합성 (현재 파이프라인이
Cinzel Decorative Black 폰트로 수행 중 — 재현 가능).

**설정**: 1280×384 생성 → 1000×300. 크로마 키 후 저장.

---

## 3. emblem_sword.png — 문장/디바이더 엠블럼 (120×170, 투명)

**용도**: 타이틀 아래 디바이더 중앙, **실제 렌더 너비 28px** — 세밀한 디테일은
다 사라지므로 **단순하고 강한 실루엣**이 핵심.

**Positive**

```
heraldic game emblem, a single ornate longsword pointing straight down, dark
steel blade with a subtle fuller line, elaborate gold crossguard and pommel,
minimal gothic filigree, bold readable silhouette, centered vertical
composition, isolated on a solid bright green background (#00FF00), painterly
metallic texture, dark fantasy UI icon, no text
```

**Negative**: `text, multiple swords, crossed swords, background scenery,
hands, characters, blur, low contrast, thin delicate lines, busy detail`

**설정**: 512×724 생성 → 120×170 다운스케일. 28px에서 실루엣 확인 후 저장
(축소 미리보기로 검증).

---

## 4. button_frame.png — 버튼 프레임 (96×64 9-slice, 또는 4:1 전체 배경)

**용도**: Start/Continue/Exit·SELECT·Back 버튼 장식. 현재는 마진 8 9-slice.

**옵션 1 — AI 생성판 전체 배경 (권장, 가장 간단)**
버튼들이 모두 200×50~55(4:1에 가까움)라 **512×128(4:1)로 생성해 전체 배경으로
stretched 사용**하면 9-slice 슬라이싱 없이도 왜곡 최소(≤10% 세로).

```
dark ornate metal game UI button panel, gothic engraved steel surface with
aged gold border trim and corner filigree, hammered metal texture, deep
charcoal with gold accents, flat frontal view, even soft lighting, art
extends edge to edge, no text, no characters, dark fantasy UI
```

Negative: `text, buttons with labels, perspective, bevel shadow outside
edges, bright colors, blur, rounded corners with transparency`

**옵션 2 — 현재 결정론적 9-slice 프레임 유지**
PIL `_frame_base` 산출물(장식=테두리 밴드 전용, 내부 완전 불투명)이 이미
9-slice 안전. AI 아트를 쓸 경우에도 **장식은 8px 밴드 안에만, 내부는
단일 질감**이어야 슬라이싱 시 틈이 안 생김.

**설정**: 512×128 → 96×64 (또는 192×128 → 96×64). Godot에서 200×50 버튼으로
목업 확인 후 확정.

---

## 5. card_frame.png — 캐릭터 선택 카드 프레임 (320×455, 1:1)

**용도**: Knight 3 컬럼 뒤의 장식 카드. **정확히 320×455로 생성/다운스케일**
(1:1 붙여넣기라 비율 오류 즉시 왜곡). 내부는 어둡고 한산하게 — 그 위에
스플래시 초상화/일러스트 노드가 얹힘.

**Positive**

```
ornate vertical game card frame, gothic dark steel and aged gold border with
elaborate corner flourishes and engraved filigree, a deep blue-black velvet
interior panel, empty calm center area reserved for a character portrait,
symmetrical decoration, flat frontal view, painterly, dark fantasy UI,
no text, no characters, no portrait inside
```

**Negative**: `text, letters, characters, people, face, portrait, busy
interior, bright colors, blur, warped perspective, 3d render, photo`

**설정**: 640×896 (또는 768×1088) 세로 생성 → 320×455 LANCZOS.

---

## 후처리 체인 요약 (투명 에셋 기준)

1. 단색 배경 생성 → 크로마 키 (`#00FF00`/`#FF00FF`)
2. despeckle/despill (메탈릭 반사색 잔여물 제거)
3. LANCZOS 다운스케일 → 최종 픽셀 크기
4. PNG 저장 (알파 유지) → 동명 교체 → push → CI
