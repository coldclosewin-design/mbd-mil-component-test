# MATLAB / Simulink API 레퍼런스 — MIL 컴포넌트 테스트 (R2023a+ 기준)

`scripts/*.m`이 사용하는 API의 배경 지식, 함정(pitfall), 트러블슈팅을 담는다.
스크립트가 처리하지 못하는 상황을 진단할 때 참조한다.

## 0. MATLAB MCP 호출 규약

- 모든 스크립트는 **문자열 인자만** 받는다 (경로/모델명/숫자도 문자열). 경로 다수는
  `;` 구분. MCP 호출 간 워크스페이스 상태에 의존하지 않는다 — 필요한 .mat은
  매 호출 시작에 다시 로드된다 (멱등).
- 모든 스크립트는 결과를 단일 JSON으로 출력한다:
  ```
  ===RESULT_JSON_BEGIN===
  { "status": "ok" | "error", ... , "message": "..." }
  ===RESULT_JSON_END===
  ```
  MATLAB 콘솔 경고/로그와 무관하게 센티넬 사이만 파싱한다.
- 최초 실행 시 스킬의 `scripts/`를 `TestArtifacts/_scripts/`로 복사하고:
  ```matlab
  addpath('<TestArtifacts>/_scripts');
  addpath('<컴포넌트 .slx 폴더>');   % 모델은 이름으로 로드되므로 경로 필수
  ```
- 작업 디렉터리는 모델 리포 **밖**(`TestArtifacts/<컴포넌트>/` 아래)으로 —
  시뮬레이션 캐시(slprj 등)가 모델 폴더를 오염시키지 않도록.

## 1. MIL 실행 체인

```
load_dependencies(.mat 목록)            % base workspace에 버스/인터페이스/캘리브레이션
→ sltest.harness.load(model, harness)   % 외부 저장 하네스
→ Simulink.SimulationInput(harness)
   .setExternalInput(Dataset)            % 벡터 → 하네스 루트 Inport
   .setModelParameter('SimulationMode','normal', ...)
   .setVariable(...)                     % #PARAM 오버라이드 (sim 범위 한정)
→ sim(simIn) → logsout에서 컴포넌트 출력 추출 → compare_tolerance 판정
```

이 스킬은 **Normal 모드 전용**이다. SIL/PIL 모드 전환, 코드 생성, 코드 캐시를
일절 사용하지 않는다 — Embedded Coder/C 컴파일러가 없어도 동작한다.

## 2. 모델 인트로스펙션 (`introspect_component.m`)

- `load_system(modelName)` 사용 (`open_system` 금지 — 헤드리스 안전). 모델은
  **이름으로** 로드한다 — 모델 폴더가 MATLAB 경로에 있어야 한다.
- 컴파일 정보(타입/차원/샘플타임)는 **컴파일 모드**에서만 읽을 수 있다:
  ```matlab
  feval(model,[],[],[],'compile');
  % 각 포트 블록에서 CompiledPortDataTypes / CompiledPortDimensions / CompiledSampleTime
  feval(model,[],[],[],'term');   % 반드시 — 스크립트는 onCleanup으로 보장
  ```
  **함정**: `'term'`이 안 불리면 모델이 컴파일 상태에 갇혀 이후 모든 호출이 실패한다.
  수동 실험 후 이상하면 `feval(model,[],[],[],'term')`을 직접 호출할 것.
- 버스 해석: `OutDataTypeStr`이 `Bus: <이름>`이면 base workspace → 데이터 딕셔너리
  순으로 `Simulink.Bus` 객체를 찾고, 중첩 버스는 재귀적으로 leaf까지 풀어
  dot-notation(`In_Bus.Leaf`)으로 기록한다.
- 샘플 타임: `SolverType`은 **Fixed-step 필수** (스크립트가 강제). 포트별
  `CompiledSampleTime`을 모아 5ms/10ms 혼재(멀티레이트)면 `multirate: true` —
  벡터는 **기본 레이트(가장 빠른 주기)** 격자로 작성한다.

## 3. 하네스 (`create_mil_harness.m`)

- 재사용 우선: `sltest.harness.find(model)`에서 `<모델>_MILHarness`를 찾는다.
- 신규 생성:
  ```matlab
  sltest.harness.create(model, 'Name',[model '_MILHarness'], ...
      'SaveExternally',true, 'HarnessPath',harnessDir, 'Source','Inport');
  ```
  - `'SaveExternally',true` **필수** — 내부 저장 하네스는 원본 .slx를 수정한다(금지).
  - `'Source','Inport'` — 하네스 루트 Inport가 생겨 `setExternalInput(Dataset)`으로
    벡터를 주입할 수 있다. Dataset 요소는 **컴포넌트 Inport 포트 순서대로, Inport
    블록 이름으로** 추가한다 (run_mil_test가 자동 수행).
  - `VerificationMode`는 지정하지 않는다 (기본 Normal). **SIL 지정 금지.**
- Model Reference로 참조되는 컴포넌트라도 `sltest.harness.create`는 컴포넌트 모델
  자체에 직접 적용된다 — 하네스가 컴포넌트를 Model 블록으로 감싼다.
- **함정**: 하네스 작업 전 의존성 .mat이 로드되어 있어야 한다 (생성 시 컴파일 유발).
- **함정**: 생성 직후 `sltest.harness.close`로 닫고 필요 시점에 다시 load하는 편이
  상태 꼬임이 적다 (스크립트 기본 동작).

## 4. 출력 로깅과 추출 (`run_mil_test.m`)

- 하네스 안의 컴포넌트 블록(Model 블록, `ModelName==컴포넌트`) 출력 포트에
  프로그램으로 로깅을 건다:
  ```matlab
  set_param(portHandle, 'DataLogging','on', ...
            'DataLoggingNameMode','Custom', 'DataLoggingName',outportName);
  ```
  로깅 이름 = 컴포넌트 Outport 블록 이름 → `out.logsout.getElement(name)`으로 추출.
  (하네스 .slx가 수정되지만 하네스는 이 스킬의 산출물이므로 허용 — **원본 모델은
  여전히 비수정**.)
- 버스 출력은 struct-of-timeseries로 로깅된다 — `EXP_Out_Bus.Leaf`는 struct 필드
  내비게이션으로 추출.
- 실제 출력을 벡터 격자에 **zoh로 리샘플**한 뒤 비교한다:
  ```matlab
  ts.DataInfo.Interpolation = tsdata.interpolation('zoh');
  ts = resample(ts, tGrid);
  ```

## 5. `setVariable` 의미론 (#PARAM 오버라이드)

- `simIn.setVariable(name, value)`는 **해당 sim 1회에만** 적용되고 base workspace의
  원본 값은 변하지 않는다 (Normal 모드) — 테스트 간 간섭이 없다.
- 변수가 컴포넌트(참조 모델)의 **모델 워크스페이스** 소속이면 글로벌 오버라이드가
  적용되지 않을 수 있다 — 스크립트는 `setVariable(name, value, 'Workspace', 컴포넌트명)`
  폴백을 try/catch로 시도한다. 그래도 효과가 없으면 `Simulink.findVars`로 변수의
  실제 소속(base/모델 워크스페이스/데이터 딕셔너리)을 확인한다.
- 변수가 **데이터 딕셔너리** 소속이면 sim 단위 오버라이드가 불가한 경우가 있다 —
  딕셔너리 수정은 금지이므로 해당 TC는 사용자에게 보고한다.

## 6. 트러블슈팅

| 증상 (에러 메시지 패턴) | 원인 | 조치 |
|---|---|---|
| `Unresolved Bus object 'X'` | 버스 정의 .mat 미로드 | mat_index에서 X 조회 → resolvedMatFiles 추가 → verify_mil_prereqs 재실행 |
| `Undefined variable 'X'` / `Undefined function or variable` | 캘리브레이션/인터페이스 .mat 누락 | 동일. 전수 확인은 `Simulink.findVars(model,'SourceType','base workspace')` |
| 열거형 타입을 찾을 수 없음 | enum이 `.m` 클래스로 정의됨 | 해당 .m 폴더를 MATLAB 경로에 추가 (`project_config.json`의 `enumClassDirs`) — 사용자에게 위치 질문 |
| 모델 파일이 `.slxp`만 존재 | 보호 모델 | 단독 테스트 불가 — 원본 .slx 위치를 사용자에게 질문 |
| 딕셔너리 모델이 base 변수를 못 봄 | `EnableAccessToBaseWorkspace=off` | 원본 설정 변경 금지 — 이중정의/누락 내용을 사용자에게 보고 ([mat-dependency-workflow.md](mat-dependency-workflow.md) 참조) |
| 샘플타임 상속(-1) 관련 단독 컴파일 실패 | 통합 모델에서 레이트를 상속받던 포트 | 하네스 입력 신호에 명시 레이트 지정, 또는 모델 기본 레이트 확인 — introspection 결과로 진단 |
| "model is in compiled state" 류 | 이전 compile의 term 누락 | `feval(model,[],[],[],'term')` 후 재시도 |
| 외부 입력 매핑 에러 (포트 수/타입 불일치) | 벡터 열 ↔ Inport 불일치 | `model_interface.json`과 벡터 헤더 대조 — 버스 leaf 누락/대소문자 확인 |
| 버스 입력 거부 | struct 필드명 ≠ Bus 요소명 | 대소문자 포함 정확히 일치시킬 것 |
| logsout에서 신호를 못 찾음 | 로깅 미설정 / Outport 이름 불일치 | run_mil_test가 자동 로깅하므로, 에러 메시지의 "로깅된 이름" 목록과 EXP_ 열 이름 대조 |
| `setVariable` 효과 없음 | 변수가 모델 워크스페이스/딕셔너리 소속 | §5 — `Simulink.findVars`로 소속 확인 |
| Excel 읽기에서 메타행 깨짐 | 셀 타입 혼재 | 스크립트는 `readcell` 기반이라 대부분 안전 — 빈 셀/문자 셀이 데이터 행에 섞이면 에러 메시지의 행/열 확인 |
| 멀티레이트 출력 시간격자 불일치 | 5ms/10ms 혼재 | 기본 레이트 격자로 zoh 리샘플 후 비교 — 의도된 동작 |
| 플롯 저장 실패 (headless) | figure 표시 불가 환경 | `figure('Visible','off')` + `exportgraphics` (스크립트 기본값) |
| .mat 간 동일 변수 충돌 | 다중 정의 | mat_index.json의 `conflicts` 목록을 사용자에게 제시, 우선 파일 선택 요청 |
