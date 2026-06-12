# Polarion 요구사항 워크플로우 (읽기 전용)

## 절대 원칙

**Polarion에는 어떤 것도 쓰지 않는다.** 워크아이템 생성/수정/링크/코멘트 전부 금지.
이 스킬에서 Polarion MCP는 SRS/SADS/SUDS를 **읽기 위해서만** 사용한다.
테스트 결과도 Polarion에 기록하지 않는다 (로컬 리포트 전용).

## 검색 진입점: 사용자 제공 프로젝트명

1. `project_config.json`의 `polarion.projectName`을 읽는다. 비어 있으면
   **사용자에게 Polarion 프로젝트명을 질문**하고 저장한다.
2. 해당 프로젝트 안에서 SRS / SADS / SUDS 문서(또는 워크아이템 타입)를 대상으로
   컴포넌트 키워드 검색을 수행한다.

## 컴포넌트 키워드 도출

컴포넌트 모델명에서 기능 키워드를 도출하고 **반드시 사용자에게 확인**받는다.
사용자가 워크아이템 ID 목록을 직접 주면 검색을 건너뛰고 그것을 우선한다.

| 컴포넌트 모델명 예 | 키워드 후보 |
|---|---|
| `LowbeamController` | "Lowbeam", "Low beam" |
| `AdcDetector` | "ADC", "Adc" |
| `Actuator` | "Actuator" |
| `HighbeamController` | "Highbeam", "High beam" |

확정된 키워드는 `component_config.json`의 `polarionKeyword`에 저장하여 재사용한다.

## 수집 절차

1. SRS → SADS → SUDS 순으로 키워드 검색. 각 결과에서 ID/제목/설명/상태를 수집.
2. 검색 결과(ID + 제목 목록)를 사용자에게 보여주고 **범위를 확인**받는다 —
   무관한 항목 제외, 누락 항목 추가(ID 직접 제공).
3. 확정 범위의 워크아이템 본문을 읽어 `01_requirements/requirements_summary.md`에
   정리한다 (템플릿: [requirements_summary_template.md](../templates/requirements_summary_template.md)).

## MIL 테스트 가능 여부(Y/N) 판정 기준

요구사항마다 "이 컴포넌트의 단독 MIL I/O 테스트로 검증 가능한가"를 판정해 기록한다:

- **Y**: 컴포넌트의 root Inport 입력(형제 컴포넌트가 주던 신호 포함 — 벡터로 스텁
  가능)과 root Outport 출력만으로 합부 판정이 가능한 기능/로직 요구사항.
- **N (사유 명기)**:
  - 생성 코드 동작·코드 효율 요구 (MIL 범위 밖)
  - us/인터럽트 수준 정밀 타이밍, 하드웨어 특성(전류·온도 실측 등) 요구
  - 여러 컴포넌트의 협조 동작이 본질인 요구 (통합/최상위 모델 테스트 영역)
  - 요구사항이 모델 인터페이스와 불일치 (이 경우 "비고"에 불일치 내용을 기록 —
    정적 검토 발견사항으로 사용자에게 보고)

판정 결과 요약(전체/Y/N 수)을 사용자에게 간단히 확인받은 후 Phase 2로 진행한다
(가벼운 확인 — Gate 아님).
