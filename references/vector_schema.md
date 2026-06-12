# 테스트 벡터 스키마 (CSV / Excel)

테스트 벡터는 TC 1개당 1파일: `03_vectors/TC_<컴포넌트>_<NNN>_vectors.csv` (또는 .xlsx).
`run_mil_test.m`이 이 스키마대로 파싱한다. 템플릿: [vector_template.csv](../templates/vector_template.csv)

## 열(column) 규칙

| 열 | 의미 |
|---|---|
| `time` | 시뮬레이션 시각 [s]. **필수, 첫 위치 권장** |
| `<입력신호>` | 컴포넌트 root Inport로 주입되는 입력. 스칼라 Inport는 Inport 블록 이름 그대로 |
| `<Inport명>.<leaf>` | 버스 Inport의 leaf 신호 — **dot-notation**. 중첩 버스는 `In_Bus.Sub.Leaf` |
| `EXP_<출력신호>` | 기대 출력. `EXP_` 접두사 뒤는 Outport 이름(버스면 dot-notation leaf) |

- 입력 열은 **모든 Inport를 빠짐없이** 커버해야 한다. 형제 컴포넌트가 주던 입력도
  전부 Inport이므로 여기서 스텁된다. 버스 Inport는 `model_interface.json`의
  `busLeaves` 목록 기준으로 **leaf 전수**를 포함해야 한다 (누락 시 실행 전 에러).
- 열 이름은 모델의 Inport/Outport 블록 이름과 **대소문자 포함 정확히 일치**해야 한다.
- 값은 전부 **숫자**로 적는다 (boolean은 0/1, enum은 기반 정수값).

## 메타행(meta row) 규칙

헤더 다음에 첫 셀이 `#`으로 시작하는 행을 둘 수 있다 (순서 무관, 데이터 행 사이 금지 권장):

| 태그 | 형식 | 의미 |
|---|---|---|
| `#TYPE` | 열별 셀에 타입 문자열 | 해당 열의 캐스팅 타입: `double`(기본)/`single`/`boolean`/`int8`~`uint32`/열거형 클래스명 |
| `#ABSTOL` | `EXP_` 열별 셀에 숫자 | 절대 허용오차. **기본 0 (정확 일치)** |
| `#RELTOL` | `EXP_` 열별 셀에 숫자 | 상대 허용오차. **기본 0** |
| `#PARAM` | 2열=파라미터명, 3열=값 | 캘리브레이션 오버라이드. 행을 여러 개 둘 수 있음. `setVariable`로 sim 범위에만 적용 (base workspace 비파괴) |

- boolean/enum/정수 신호는 `#ABSTOL`/`#RELTOL`을 비워 정확 일치(0/0)로 두는 것이 기본.
- float 신호는 모델 특성에 맞는 허용오차를 TC 명세(.md)와 함께 정한다.

## 시간 격자 규칙

- `time`은 **단조 증가**해야 하며, 모든 값이 컴포넌트의 **기본 레이트(fundamental rate,
  멀티레이트 모델이면 가장 빠른 주기 — `model_interface.json`의 `fundamentalRate`)의
  정수배**여야 한다. 위반 시 `run_mil_test`가 실행 전에 에러로 중단한다.
- 입력은 **zoh(zero-order hold)** 의미다 — 행과 행 사이에서 값이 보간되지 않고
  계단형으로 유지된다. 천이를 표현하려면 천이 시각의 행을 명시적으로 넣는다.
- 기대값 비교도 같은 격자에서 수행된다: 실제 출력을 zoh로 이 격자에 리샘플한 뒤
  `compare_tolerance`로 샘플별 판정한다.

## 예시

```csv
time,In_SwitchSts,In_VehSpd,In_DiagBus.VoltOk,EXP_Out_LampCmd,EXP_Out_PwmDuty
#TYPE,boolean,double,boolean,boolean,double
#ABSTOL,,,,,0.5
#PARAM,K_FadeTime,0.2
0.000,0,0,1,0,0
0.005,1,30,1,0,0
0.100,1,30,1,1,85.0
1.000,0,30,1,0,0
```
