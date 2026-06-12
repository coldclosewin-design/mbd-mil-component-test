---
name: mbd-mil-component-test
description: >
  Run MIL (Model-in-the-Loop) component-level I/O tests for MATLAB Simulink
  models (.slx) using pure Normal-mode simulation with a Simulink Test harness
  — no code generation involved. Use this skill when the user asks to test an
  internal ASW component model against its requirements (e.g. "run MIL test",
  "MIL 테스트 실행", "test LowbeamController", "컴포넌트 시뮬레이션 테스트",
  "테스트케이스 만들어줘", "verify the component model against SRS",
  "사양서대로 동작하는지 검증해줘"). Covers: fetching SRS/SADS/SUDS
  requirements from Polarion (read-only), resolving .mat interface/calibration
  dependencies, drafting test case specs (.md) and test vectors (CSV), building
  a Normal-mode test harness, running tolerance-based pass/fail comparison via
  MATLAB MCP, and writing local reports (Markdown + JSON + plots).
---

# MBD MIL 컴포넌트 테스트 스킬

램프 ECU ASW의 **내부 컴포넌트 모델**(.slx)을 단독 분리하여 **MIL(Model-in-the-Loop,
Normal 모드 시뮬레이션)** 입출력 테스트를 수행하는 스킬이다.

최상위 모델(ILCU/IRCU/FLDM/RLDM 등)이 Model Reference로 참조하는 컴포넌트
(예: LowbeamController, AdcDetector, Actuator)는 서로 거미줄처럼 연결되어 있다 —
이 스킬은 컴포넌트를 하네스로 격리하고, **형제 컴포넌트가 주던 입력을 root Inport에
테스트 벡터로 스텁**하여 단독 검증한다. Polarion에서 SRS/SADS/SUDS 요구사항을 읽어
TestCase를 도출하고, 허용오차 기반 Pass/Fail 판정 후 결과를 **로컬 리포트로만** 정리한다
(외부 시스템 게시 없음).

> **범위**: 순수 MIL 전용. 코드 생성·SIL/PIL·하드웨어는 일절 다루지 않는다.

## 전제 조건 (시작 전 반드시 확인)

1. **MATLAB MCP** 연결됨. MATLAB R2023a 이상 + Simulink, Simulink Test 라이선스.
   (Embedded Coder·C 컴파일러 **불필요** — MIL은 시뮬레이션만 한다.)
2. **Polarion MCP** 연결됨 (요구사항 **읽기 전용**).
3. 모델 리포 구조는 프로젝트마다 다르다 — 최초 실행 시 사용자에게 질문하여
   `project_config.json`에 저장하고 이후 재사용한다:
   - 모델 루트 경로(들) — 컴포넌트/최상위 .slx 폴더
   - .mat 소스(인터페이스·캘리브레이션) 폴더/파일(들)
   - Polarion 프로젝트명
4. 컴포넌트는 .mat에 정의된 Bus/인터페이스/캘리브레이션이 로드되어야 단독 컴파일된다 —
   의존성은 자동 해석된다: [references/mat-dependency-workflow.md](references/mat-dependency-workflow.md)

## 워크플로우: 5 Phase + 1 Gate

전체 흐름: `Phase 0 셋업 → Phase 1 요구사항 → Phase 2 TC 초안 → [Gate A: TC 리뷰]
→ Phase 3 MIL 실행 → Phase 4 로컬 리포트 (종료)`

### Phase 0 — 셋업 & 의존성 해석 & 인트로스펙션

1. `TestArtifacts/_config/project_config.json` 확인 — 있으면 재사용(경로 유효성만 재검),
   없으면 위 전제조건 3의 항목을 질문 후 생성.
   산출물 구조와 config 스키마: [references/folder-structure.md](references/folder-structure.md)
2. 대상 컴포넌트 .slx를 모델 루트에서 검색. 후보 복수 시 사용자 확인.
   `.slxp`(보호 모델)만 존재하면 단독 테스트 불가 — 보고.
3. **기존 산출물이 있으면** 진행 단계를 판별하고 재진입(resume)을 먼저 제안한다
   (판별 표: folder-structure.md).
4. 스킬의 `scripts/*.m`을 `TestArtifacts/_scripts/`로 복사하고 MATLAB 경로에 추가.
5. `index_mat_files.m` 실행 → 변수→.mat 역인덱스 생성. **충돌 목록이 있으면
   사용자에게 우선 파일을 확인**받는다.
6. `verify_mil_prereqs.m` 실행 → 라이선스 + **의존성 자동 해석 루프** + 단독 컴파일 검증.
   결과의 `resolvedMatFiles`를 `00_setup/component_config.json`에 저장 — 이후 모든
   스크립트 호출에 그대로 전달한다. 해석 불가 심볼이 남으면 사용자에게 질문
   (추가 .mat 경로 / enum 정의 .m 폴더).
7. `introspect_component.m` 실행 → Inport/Outport, 타입, 버스 leaf, 샘플타임(5ms/10ms),
   멀티레이트·기본 레이트 → `00_setup/model_interface.json`.

### Phase 1 — 요구사항 분석 (Polarion, 읽기 전용)

1. `project_config.json`의 Polarion 프로젝트명 안에서 컴포넌트 키워드로
   SRS/SADS/SUDS를 검색한다. 키워드는 사용자에게 확인받고, 사용자가 워크아이템 ID를
   직접 주면 그것을 우선한다.
   상세 절차: [references/polarion-workflow.md](references/polarion-workflow.md)
2. `01_requirements/requirements_summary.md` 작성
   (템플릿: [templates/requirements_summary_template.md](templates/requirements_summary_template.md)).
   요구사항별 "컴포넌트 MIL 테스트 가능 여부(Y/N+사유)"를 판정한다.
   요구사항↔모델 인터페이스 불일치를 발견하면 비고에 기록하고 사용자에게 보고한다.
3. 요구사항 범위를 사용자에게 간단히 확인받는다 (가벼운 확인 — Gate 아님).

### Phase 2 — TestCase 초안 작성

1. 범위 내 요구사항마다 1개 이상의 TC를 도출한다.
   커버 관점: **nominal(정상), boundary(경계값), timing/state(주기·디바운스·상태 천이)**.
2. TC 명세: `02_testcases/TC_<컴포넌트>_<NNN>.md`
   (템플릿: [templates/TC_template.md](templates/TC_template.md)).
3. 테스트 벡터: `03_vectors/TC_<컴포넌트>_<NNN>_vectors.csv`
   (스키마: [references/vector_schema.md](references/vector_schema.md),
   예시: [templates/vector_template.csv](templates/vector_template.csv)).
   - 시간 격자는 **기본 레이트의 정수배** (Phase 0의 `fundamentalRate`).
   - 버스 Inport는 `model_interface.json`의 leaf 목록 기준 **전수 포함**.
   - 캘리브레이션 오버라이드는 `#PARAM` 메타행 사용.
4. `02_testcases/traceability_matrix.md` 작성 (ReqID ↔ TC ↔ 벡터 파일).

### Gate A — TC 리뷰 (필수 정지, 생략 불가)

다음을 사용자에게 제시한다:
- TC 목록 요약 (TC ID, 제목, 대상 요구사항, 커버 관점)
- 추적성 매트릭스
- 대표 벡터 파일 미리보기 1~2개

그리고 **명시적으로 질문한다**: "이 TestCase들로 MIL 실행을 승인하시겠습니까?
실행 전에 .md/.csv 파일을 직접 수정하셔도 됩니다."

- 명시적 승인 전에는 절대 Phase 3로 진행하지 않는다.
- 사용자가 파일을 수정했다면 다시 읽어 벡터↔샘플타임·leaf 전수 정합성을 재검증한다.

### Phase 3 — MIL 실행

1. `create_mil_harness.m` 실행 — 기존 `<컴포넌트>_MILHarness` 재사용, 없으면
   **외부 저장**(`SaveExternally`) 방식으로 생성. 원본 .slx는 절대 수정되지 않는다.
2. 런 폴더 `04_results/<yyyymmdd_HHMM>/` 생성 후 TC마다 `run_mil_test.m` 실행:
   .mat 의존성 로드 → 벡터 로드 → Normal 모드 시뮬레이션 → 허용오차 판정 →
   verdict JSON + 신호 비교 PNG 저장.
3. 모든 스크립트 출력은 `===RESULT_JSON_BEGIN===` / `===RESULT_JSON_END===`
   센티넬 사이의 JSON을 파싱한다.
4. MATLAB 에러 발생 시: [references/matlab-api-reference.md](references/matlab-api-reference.md)의
   트러블슈팅 표로 진단한다. 특히 `Undefined variable`/`Unresolved Bus` 패턴은
   .mat 의존성 누락 — `verify_mil_prereqs` 재실행으로 목록을 갱신한다.
   해결 불가능한 실패는 TC를 조용히 건너뛰지 말고 사용자에게 보고한다.

### Phase 4 — 로컬 리포트 (종료점)

1. `export_results.m`로 TC별 판정 집계 → `04_results/<런>/run_summary.json` (mode="MIL").
2. `05_reports/<컴포넌트>_MIL_report_<날짜>.md` 작성
   (템플릿: [templates/report_template.md](templates/report_template.md)) —
   재현성을 위해 사용한 .mat 의존성 목록을 리포트에 포함한다.
3. 각 TC .md의 Result 표에 런 ID/날짜/판정을 추가한다.
4. **여기서 종료** — Confluence/Polarion 등 외부 시스템에는 아무것도 쓰지 않는다.

## 절대 규칙

1. **Polarion에 쓰기 금지** — 요구사항은 읽기만 한다. 테스트 결과도 쓰지 않는다.
2. **코드 생성 금지, Normal 모드 전용** — SIL/PIL 모드 전환, 코드 빌드를 절대 하지 않는다.
3. **Gate A 생략 금지** — 사용자 승인 없이 시뮬레이션을 실행하지 않는다.
4. **원본 .slx 수정 금지** — 하네스는 항상 외부 저장(`SaveExternally`), 작업 디렉터리는
   모델 리포 밖(`TestArtifacts/` 아래). 데이터 딕셔너리·모델 설정도 변경하지 않는다.
5. **base workspace `clear` 금지** — .mat은 로드만 반복한다(멱등). 테스트별 파라미터
   변경은 `setVariable`(sim 범위 한정)로만.
6. **기존 런 폴더 삭제 금지** — 산출물이 있는 컴포넌트는 재진입(resume)을 먼저 제안한다.
7. MATLAB 실행은 가능한 한 `scripts/`의 함수를 인자만 바꿔 호출한다.
   스크립트로 표현 불가능한 경우에만 임시 코드를 작성한다.

## 실사용 검증 가이드 (스킬 도입 시 1회 드라이런)

새 모델 리포에 처음 적용할 때는 전체 자동 실행 전에 드라이런을 권장한다:

1. 대표 컴포넌트 1개로 **Phase 0까지만** 진행: config 질문 → 인덱싱 → 의존성
   자동 해석. `resolvedMatFiles`가 실제 인터페이스/캘리브레이션 파일들과 일치하는지
   수동 확인.
2. `model_interface.json`의 Inport/Outport·버스 leaf·샘플타임을 실제 모델과 대조.
   **형제 컴포넌트로부터의 입력이 전부 root Inport로 잡히는지** 특히 확인 —
   누락되면 모델이 Goto/From이나 Data Store로 형제와 통신하는 구조일 수 있으며,
   이 경우 이 스킬의 분리 전략으로 커버되지 않으므로 사용자에게 보고한다.
3. 더미 TC 1개(상수 입력, 자명한 기대값)로 Gate A → Phase 3 → Phase 4를 끝까지
   1회 통과시켜 하네스 생성·시뮬레이션·판정·플롯·리포트 파이프라인을 검증한다.
4. 발견된 프로젝트 고유 차이(데이터 딕셔너리 사용, enum .m 정의 등)는
   [references/matlab-api-reference.md](references/matlab-api-reference.md)의
   트러블슈팅 표에 보강한다.
