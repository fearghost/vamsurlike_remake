# 그래픽 개선 Asset 이미지 분석 기록

- 분석일: 2026-12-24
- 대상 커밋: a5f0da0 "Restyle menus with dark-fantasy cathedral theme"
- 분석 방법: vision_analyze (비전 모델) + PIL 프로그래밍 검증 (치수/알파/9-slice 균일성)
- 목적: 수정 작업 전 baseline 기록. LLM 서버 context size 늘린 뒤 후속 수정 작업 수행용.

## 대상 Asset 목록

| 파일 | 치수 | 모드 | 비고 |
|------|------|------|------|
| `vamsurlike_remake/assets/ui/menu_bg.png` | 1280×720 | RGB | 메인 배경, 불투명 |
| `vamsurlike_remake/assets/ui/title_logo.png` | 1000×300 | RGBA (투명 57.5%) | 제목 로고, 화면에서 ~620px 폭으로 렌더 |
| `vamsurlike_remake/assets/ui/emblem_sword.png` | 120×170 | RGBA (투명 76.3%) | 검 문양 구분선, 화면에서 ~28px 폭으로 렌더 |
| `vamsurlike_remake/assets/ui/button_frame.png` | 96×64 | RGBA | 9-slice 버튼 프레임, ~200×50으로 stretch |
| `vamsurlike_remake/assets/ui/card_frame.png` | 320×455 | RGBA | 캐릭터 카드 프레임, 1:1 사용 |
| `~/.hermes/cache/scratch/mock_main_menu.png` | 1280×720 | — | 메인 메뉴 목업 (scratch, 비커밋) |
| `~/.hermes/cache/scratch/mock_character_select.png` | 1280×720 | — | 캐릭터 셀렉 목업 (scratch, 비커밋) |

---

## 1. menu_bg.png (1280×720) — 가장 큰 asset

### 잘 된 점
- 달(크레이터 + halo)이 선명하고 강함. 가장 효과적인 요소
- 성 카라 silhouette 읽힘: central keep + red pennant(≈x365,y255) + rose window(≈x360,y410) + lit windows(≈x260~460, y445~480)
- 별 밀도 표현 양호 (상반부 더 조밀)

### 문제점
1. **전경 프레임이 고딕 송곳 아치가 아님** — 의도는 pointed arch(ogive apex)인데 실제로는 완만한 세그먼트 아크(peak ≈x640,y45). 측면 "기둥"은 장식이 없는 평평한 레터박스 여백(left x0~85, right x1195~1280)에 불과함
2. **안개 밴드가 댕딩 아티팩트처럼 보임** — y520~620 구간의 수평 그라디언트 띠가 질감/불규칙 엣지 없이smooth한 полоса라 compression artifact로 오인됨
3. **8-bit 그라디언트 댕딩** — 좌우 검은 테두리에 y290/360/430/500/570/640 부근 faint step
4. **하드 실** — 프레임-하늘 경계(≈x85, x1195)에 페더링 없음, 하단 bar(y710~720)가 clipped edge처럼 보임
5. **우측 타워 클러스터 소실** — x960~1090, y410~510의セカンダ리 타워가 hill 실루엣에 묻혀 사실상 안 보임

### 개선 권고
- 진성 ogival apex + 모델링된 side pier 추가
- 그라디언트에 dither/noise 추가, 프레임 엣지 페더링
- 안개를 textured volumetric mist로

---

## 2. title_logo.png (1000×300, RGBA)

### 잘 된 점
- 메탈 그라디언트(champagne→bronze) + dark outline + inner highlight로 embossed metal 인상
- 620px 축소 시 "GENESIS 2" 본title 가독성 유지 (stroke가 굵음)

### 문제점
1. **"REMAKE" 서브타이틀이 620px에서 소실 위험** — 얇은 세리프 + 넓은 트래킹(y230~260), 옆 gold rule(≈x280~350, x650~720)과 diamond cap(≈x278, x775)은 축소 시 사실상 사라짐
2. **G/N swash 꼬리 충돌** — G 꼬리(≈x130~230, y150~200), N 대각 overshoot(≈x300~470)가 gold plate 경계와 충돌하며 하단 실루엣을 울퉁불퉁하게 만듦. 의도장식인지 glyph overrun인지 모호
3. **stray mark 1개** — S와 "2" 사이(≈x830, y105~120)에 떠 있는 dark tick
4. **E–N 커닝 간격 좁음** (≈x250~300), plate lobe가 글자 간uneven
5. 메탈 효과는 flat gradient에 불과 — specular glow/chrome reflection/drop shadow 없음. backing plate도 단일 gold 톤

### 개선 권고
- 서브타이틀 크기↑ 또는 stroke 굵게, rule/diamond은 620px 기준 생존 확인
- swash 꼬리 정리 또는 plate形状에 맞춤
- stray mark 제거

---

## 3. emblem_sword.png (120×170, RGBA) — 28px 렌더,최악 asset

### 핵심 문제: 28px에서 검 소환 기능 수행 못함
- 실루엣이 "gold 원 + 짧은 꼬리"로 읽힘 — 원이 검보다 dominant
- pommel 원과 배경 원이 28px에서 Nearly same size → hilt 정체성 소실
- blade tip이 원 아래로 돌출되는 길이가 2~4px, base 1~2px → aliasing으로 stray pixel처럼 보임

### 구체적 결함 (28px 기준)
- 그립 hatching(1~2px 간격)이 muddy dark 얼룩으로 뭉침
- blade center highlight가 2~3px → 소실 또는 break된 점선으로 aliasing
- pommel/crossguard의 dark outline이 proportionally 너무 두꺼워 hilt가 dark blob
- blade tip finest point ≈1px → 소실 가능
- crossguard rounded ends가 원 밖으로 거의 안 나옴 → 실루엣 기여 0

### 개선 권고
1. 배경 gold 원 축소 또는 제거
2. 그립 hatching 제거 (solid tone)
3. blade를 2-toneiplain하게 (light edge 1개 + dark edge 1개)
4. blade tip을 원 바깥으로 더 길게 돌출 — 원 실루엣을 명확히 break
5. dark outline тон하게

---

## 4. button_frame.png (96×64, RGBA) — 9-slice 검증 통과

### 프로그래밍 검증 결과 (PIL)
- interior(64×32): R[8,13] G[10,15] B[16,24] A[255] — 사실상 균일한 어두운 그라디언트, 장식 없음 ✓
- 코너 4곳 모두 gold stud 존재 (R 최대 206) ✓
- 장 exterior border band에만 존재 → 9-slice 규칙 충족 확인됨

### 남는 리스크 (검증 필요)
- 코너 diamond와 edge bar 사이 gold keyline 연결 불량이면 stretch 시 1px seam 발생 가능 (특히 좌상/우상 코너 접합부)
- 좌우 edge band 두께와 상하 band 두께 일치 여부 — 불일치 시 200×50 stretch에서 코너 과대 보임
- interior 그라디언트가 hard-edged band이면 scale 시 seam line — smooth 확인 완료

### 비전 평가
- "다크 메탈 플레크" 느낌은 살지만 minimal — filigree/inner glow/texture 없음. ornate하려면 코너 모티프 강화 필요 (단, 9-slice 규칙 위반 없이)

---

## 5. card_frame.png (320×455, RGBA) — 1:1 사용, 양호

### 잘 된 점
- interior가 평탄하고 어두움(≈#0a0a12) → portrait 얹기에 최적 (최강 항목)
- edge sharp, 대칭, stray pixel/broken line 없음
- gold-on-near-black + diamond stud로 다크판타지/타로 카드 무드

### 문제점
1. **"ornate"에는 부족** — corner flourish가 단순 L-bracket(칼 curl/filigree/scrollwork/tapering 없음), border는 평행 직선 2개
2. **상/하 edge에만 중앙 diamond stud** — 좌우 edge에는 없음 → 4면 디테일 불균등 (사소한 비대칭)

### 개선 권고
- 코너 filigree 추가, beveled/double-chamfer border, edge crest/rivet 모티프
- 좌우 edge에도 중앙 stud 추가 (대칭 완성)

---

## 6. 목업 분석 (mock_main_menu / mock_character_select)

### mock_main_menu.png
- **OK**: 수직 위계(제목→REMAKE→검 구분선→버튼 3개) 중앙 정렬 정확, 다크판타지 무드 살림, 버튼 라벨 가독성 완벽
- **약점**:
  - "REMEKE" 서브타이틀 contrast 부족 (dark sky 위 gray-blue)
  - sword 구분선이 너무 작아 almost lost
  - 하단 1/3 데드스페이스 (Exit 버튼 아래), 코너 brazier가 일부만 충전
  - 버튼프레임이 "clean modern vector"에 가까움 — 90s韩国 PC SRPG풍 무게감( carved stone/filigree/beveled metal) 부족
  - 제목의 "2"가 달과 가까워 달 glow가 우측 edge와 경쟁 가능

### mock_character_select.png
- **OK**: 카드 3장 수직 범위 동일(≈y160~595), 간격 대칭, Back 버튼 중앙축 정렬, 제목 "CHOOSE YOUR KNIGHT" 가독성 좋음
- **약점**:
  - **달이 우측 카드 상단 프레임을 덮침** — 대칭 깨짐, 최우선 수정 대상
  - wireframe style "preview" 플레이스홀더가 목업 느낌 남김 (실제 art投入 전 상태)
  - 카드-Back 버튼 사이 밴드와 넓은 어두운 여백이 비어 보임
  - 코너 torch 2개가 카드 레이아웃과 tie되지 않는 고립 장식

---

## 종합 우선순위 (수정 효과 큰 순)

| 순위 | 대상 | 이슈 | 성격 |
|------|------|------|------|
| 1 | emblem_sword.png | 28px 실효성最差 — 단순화 필수 | **기능 부재** 수준 |
| 2 | title_logo.png | REMAKE 서브타이틀 + rule 축소 소실, stray mark, swash 정리 | 가독성 |
| 3 | menu_bg.png | 아치 apex/기둥 modeling, 안개 댕딩, 하드 실 페더링, 댕딩 | 비주얼 결함 |
| 4 | card_frame.png | 코너 stud 좌우 비대칭, ornament 부족 | 미관 (사소) |
| 5 | button_frame.png | keyline seam continuity, band 두께 일치 | 검증만 필요 (규칙 충족 확인됨) |
| 6 | mock_character_select | 달-우측 카드 충돌 (배경 수정 시 자동 해소 가능) | 목업 전용 |

## 공통 클러스터 (3개 패턴)

1. **초소형 렌더 대응 실패** — emblem_sword (28px), title_logo 서브타이틀 (620px): 원본 해상도에서는 좋지만 실제 화면 렌더 크기에서 소실/뭉개짐
2. **8-bit 댕딩 / 하드 엣지** — menu_bg 그라디언트: dither/noise/페더링 부재
3. **ornate 의도 vs minimal 결과** — card_frame, button_frame, 버튼 목업: gold 포인트는 있으나 filigree/bevel/texture 부족

## 재현 명령 (분석 방법)

```
# 비전 분석: vision_analyze(image_url=<path>, question=< critique 프롬프트>)
# 프로그래밍 검증:
python3 -c "
from PIL import Image
im = Image.open('vamsurlike_remake/assets/ui/button_frame.png').convert('RGBA')
w,h = im.size; band = min(w,h)//4
interior = im.crop((band, band, w-band, h-band))
d = list(interior.getdata())
print('R', min(p[0] for p in d), max(p[0] for p in d))
print('G', min(p[1] for p in d), max(p[1] for p in d))
print('B', min(p[2] for p in d), max(p[2] for p in d))
"
```

## 비고
- 비전 병렬 호출(7건 동시) 시 6건 타임아웃 — 순차 호출로 재시도하여 전량 완료. 후속 분석 시 순차 권장
- 목업 2종은 scratch 디렉토리(~/.hermes/cache/scratch/)에 있어 24h idle 후 prune될 수 있음 — 보존 필요하면 repo로 이동
- 이 파일은 분석 기록용이며, asset 수정 작업은 별도 커밋으로 진행