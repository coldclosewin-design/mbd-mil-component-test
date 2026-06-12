# <컴포넌트명> MIL 테스트 리포트 — <YYYY-MM-DD>

| 항목 | 내용 |
|---|---|
| 대상 컴포넌트 | <컴포넌트명>.slx (<componentPath>) |
| 테스트 모드 | MIL (Normal 모드 시뮬레이션, Simulink Test 하네스) |
| 런 ID | 04_results/<yyyymmdd_HHMM>/ |
| 실행일 | YYYY-MM-DD HH:MM |
| MATLAB 버전 | <ver> |

## 요약

| 전체 TC | PASS | FAIL | ERROR |
|---|---|---|---|
| <n> | <p> | <f> | <e> |

<한 줄 총평 — 예: 전 TC PASS / FAIL n건은 아래 상세 참조>

## 재현성 — 의존성 .mat 목록 (로드 순서)

1. <BusDefs_xxx.mat>
2. <IF_xxx.mat>
3. <Cal_xxx.mat>

## TC별 결과

| TC ID | 제목 | 대상 ReqID | 판정 | 실패 신호 | 비고 |
|---|---|---|---|---|---|
| TC_..._001 | <제목> | <ReqID> | PASS | - | - |

## FAIL/ERROR 상세

### TC_<컴포넌트>_<NNN> — <신호명>

- 판정: FAIL (maxError=<v>, 최초 실패 시각=<t>s, 실패 샘플 <k>/<n>)
- 허용오차: absTol=<a>, relTol=<r>
- 플롯: [TC_..._<신호>.png](../04_results/<런ID>/TC_..._<신호>.png)
- 분석: <요구사항 위반인지 / TC·벡터 결함인지 / 모델 결함 의심인지>

## 추적성

추적성 매트릭스: [traceability_matrix.md](../02_testcases/traceability_matrix.md)

| ReqID | TC | 판정 |
|---|---|---|
| <ReqID> | TC_..._001 | PASS |
