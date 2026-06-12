# .mat 의존성 워크플로우

램프 ASW 컴포넌트 모델은 단독으로 컴파일/시뮬레이션되기 전에 .mat 파일에 정의된
**Bus/Signal 객체, 모델 간 인터페이스 정의, 캘리브레이션 파라미터**가 base workspace에
로드되어 있어야 한다. 어떤 컴포넌트가 어떤 .mat을 필요로 하는지는 프로젝트마다 다르고
명시적 매핑이 없으므로, 이 스킬은 **3단 전략(인덱싱 → 자동 해석 → 영속화)**으로 해결한다.

## 1단계 — 인덱싱 (`index_mat_files.m`)

`project_config.json`의 `matSources`(폴더 목록 + 개별 파일 목록)를 재귀 스캔하여
**변수명 → .mat 파일 역인덱스**를 만든다 (`TestArtifacts/_config/mat_index.json`).

- 각 .mat에 `whos('-file')`을 수행 — 파일을 로드하지 않고 변수명/클래스/크기만 수집한다.
- 클래스 필드로 `Simulink.Bus` / `Simulink.Parameter` / `Simulink.Signal` / 숫자형을 구분할 수 있다.
- **충돌 처리**: 같은 변수가 여러 .mat에 정의되어 있으면 `conflicts` 목록에 기록된다.
  에이전트는 인덱싱 직후 conflicts가 비어 있지 않으면 **사용자에게 목록을 제시하고
  어느 파일을 우선할지 확인**해야 한다 (자동 해석 루프는 목록의 첫 파일을 사용한다).
- **재인덱싱 트리거**: 인덱스의 `matFiles[].mtime`과 실제 파일 수정 시각을 비교하여
  변경된 파일이 있을 때만 다시 인덱싱한다. 변경이 없으면 기존 인덱스를 재사용.

## 2단계 — 자동 해석 루프 (`verify_mil_prereqs.m`)

```
알려진 .mat 로드 → 컴포넌트 단독 컴파일 시도 → 실패 시:
  에러 메시지에서 미해결 심볼 추출 (따옴표 식별자 패턴)
  → mat_index에서 조회 → 로드 목록에 추가 → 재시도 (최대 10회)
```

- 컴파일은 `feval(model,[],[],[],'compile')`로 시도하고 성공/실패와 무관하게
  즉시 `'term'`을 보장한다 (term 누락 시 모델이 컴파일 상태에 갇힘).
- 미해결 심볼 추출은 에러 메시지의 따옴표 감싼 식별자(`'BusName'`, `"K_Param"`)를
  후보로 잡고, base workspace에 이미 존재하는 것과 모델명 자신을 제외한다.
- **인덱스에 없는 심볼이 남으면 루프를 멈추고 사용자에게 질문한다**:
  - 추가 .mat 경로가 있는가? → `project_config.json`의 `matSources.extraFiles`에 추가 후 재인덱싱
  - 열거형(enum)이 `.m` 클래스 파일로 정의되어 있는가? → 해당 폴더를 MATLAB 경로에
    추가하면 해결된다 (`addpath`). 경로를 `project_config.json`의 `enumClassDirs`에 기록.
- 성공 시 최종 로드 목록이 결과 JSON의 `resolvedMatFiles`로 반환된다.

## 3단계 — 영속화

- `resolvedMatFiles`(로드 **순서 보존**)를 `00_setup/component_config.json`에 저장한다.
- 이후 모든 실행(introspect/harness/run)은 이 목록을 `matListStr` 인자로 그대로 전달한다.
- 시뮬레이션이 의존성 관련 에러(`Undefined variable`, `Unresolved Bus`)로 실패하면
  그때만 `verify_mil_prereqs`를 재실행하여 목록을 갱신한다.

## 로드 규칙

- **로드 순서**: 버스/타입 정의 → 인터페이스 정의 → 캘리브레이션. 자동 해석 루프가
  추가한 파일은 발견 순서대로 뒤에 붙는다 (`load`는 같은 이름 변수를 덮어쓰므로
  캘리브레이션이 마지막이어야 튜닝값이 유효하다).
- **멱등성**: `load_dependencies`는 반복 호출해도 안전하다. `run_mil_test`는 매 TC마다
  로드를 다시 수행한다 — MATLAB 세션이 재시작되어도 안전하게 하기 위함이다.
- **base workspace `clear` 금지 (절대 규칙)**: 다른 모델/세션 상태를 깨뜨릴 수 있다.
  테스트별 파라미터 변경은 base를 건드리지 않고 `SimulationInput.setVariable`
  (sim 범위 한정, 벡터 파일의 `#PARAM` 메타행)로만 한다.

## 폴백 — 전체 일괄 로드 모드

.mat 파일 수가 적은 프로젝트에서는 자동 해석 대신 **설정된 폴더의 모든 .mat을 일괄
로드**해도 된다 (사용자가 요청한 경우에만). 이 경우에도 `index_mat_files`를 먼저 실행해
**변수 충돌 목록을 확인하고 사용자에게 경고**한 뒤 진행한다.

## 데이터 딕셔너리(.sldd) 병용 모델 주의

컴포넌트가 데이터 딕셔너리에 연결되어 있으면(`get_param(model,'DataDictionary')` 비어
있지 않음) 정의 탐색 우선순위가 달라진다:

- 딕셔너리의 `EnableAccessToBaseWorkspace`가 **off**면 모델은 base workspace의 .mat
  변수를 보지 못한다. 이때 필요한 정의가 딕셔너리 안에 이미 있으면 정상이고,
  .mat에만 있으면 컴파일이 실패한다 — **원본 모델/딕셔너리 설정을 변경하지 말고
  사용자에게 보고**한다.
- 같은 이름이 딕셔너리와 .mat 양쪽에 정의된 경우 딕셔너리가 우선한다.
  캘리브레이션 오버라이드(`setVariable`)가 효과 없으면 이 케이스를 의심하고
  `Simulink.findVars`로 변수의 실제 소속을 확인한다.
