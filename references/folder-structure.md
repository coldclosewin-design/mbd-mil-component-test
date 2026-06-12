# 산출물 폴더 구조 및 config 스키마

## TestArtifacts 트리

산출물 루트 `TestArtifacts/`는 **모델 리포 폴더 밖**(권장: 모델 루트의 형제 폴더)에 둔다.
위치는 최초 실행 시 사용자에게 확인하고 `project_config.json`이 위치한 곳이 곧 루트다.

```
TestArtifacts/
├── _config/
│   ├── project_config.json        # 프로젝트 공용 설정 (아래 스키마)
│   └── mat_index.json             # index_mat_files 산출물 (변수→.mat 역인덱스)
├── _scripts/                      # 스킬의 scripts/*.m 복사본 (MATLAB 경로에 추가)
└── <컴포넌트명>/                   # 예: LowbeamController/
    ├── 00_setup/
    │   ├── component_config.json  # 컴포넌트별 설정 (아래 스키마)
    │   ├── prereqs.json           # verify_mil_prereqs 결과
    │   └── model_interface.json   # introspect_component 결과
    ├── 01_requirements/
    │   └── requirements_summary.md
    ├── 02_testcases/
    │   ├── TC_<컴포넌트>_<NNN>.md
    │   └── traceability_matrix.md
    ├── 03_vectors/
    │   └── TC_<컴포넌트>_<NNN>_vectors.csv
    ├── 04_results/
    │   └── <yyyymmdd_HHMM>/       # 런 단위 폴더 — 절대 삭제/덮어쓰기 금지
    │       ├── TC_..._verdict.json
    │       ├── TC_..._signals.mat
    │       ├── TC_..._<신호>.png
    │       └── run_summary.json   # export_results 산출물 (mode="MIL")
    ├── 05_reports/
    │   └── <컴포넌트>_MIL_report_<yyyymmdd>.md
    └── harness/
        └── <컴포넌트>_MILHarness.slx   # 외부 저장 하네스 (원본 모델 비수정)
```

명명 규칙: TC 번호는 3자리 0패딩(`001`), 런 폴더는 `yyyymmdd_HHMM`.

## project_config.json (프로젝트 공용, `_config/`)

```json
{
  "schemaVersion": 1,
  "modelRoots": [
    "C:/Work/LampProj/ASW/Components",
    "C:/Work/LampProj/ASW/Top"
  ],
  "matSources": {
    "dirs": ["C:/Work/LampProj/Interface", "C:/Work/LampProj/Calibration"],
    "extraFiles": []
  },
  "enumClassDirs": [],
  "polarion": { "projectName": "" }
}
```

- `modelRoots`: 컴포넌트/최상위 .slx가 있는 폴더들 (재귀 검색 대상)
- `matSources`: .mat 인터페이스/캘리브레이션 소스 (인덱싱 대상)
- `enumClassDirs`: 열거형 .m 클래스 정의 폴더 (있으면 MATLAB 경로에 추가)
- `polarion.projectName`: Polarion 프로젝트명 (요구사항 검색 진입점)
- **빈 문자열/빈 배열 = 미설정** → 해당 값이 필요한 시점에 사용자에게 질문하고 저장한다.
- 파일이 이미 있으면 질문 없이 재사용하되, 경로 존재 여부만 재확인한다.

## component_config.json (컴포넌트별, `00_setup/`)

```json
{
  "componentName": "LowbeamController",
  "componentPath": "C:/Work/LampProj/ASW/Components/LowbeamController.slx",
  "topModels": ["ILCU"],
  "resolvedMatFiles": [
    "C:/Work/LampProj/Interface/BusDefs_Common.mat",
    "C:/Work/LampProj/Interface/IF_Lowbeam.mat",
    "C:/Work/LampProj/Calibration/Cal_Lowbeam.mat"
  ],
  "polarionKeyword": "Lowbeam",
  "fixedStep": 0.005,
  "fundamentalRate": 0.005
}
```

- `resolvedMatFiles`: `verify_mil_prereqs`의 자동 해석 결과 — **로드 순서 보존**.
  이후 모든 스크립트 호출의 `matListStr` 인자로 `;` 연결하여 그대로 전달한다.
- `topModels`: 이 컴포넌트를 참조하는 최상위 모델(참고 정보, Polarion 검색 보조).

## 재진입(resume) 규칙

`TestArtifacts/<컴포넌트>/`가 이미 존재하면 **무조건 덮어쓰지 말고** 아래 표로 진행
단계를 판별한 후, 사용자에게 "이어서 진행 vs 처음부터"를 제안한다:

| 존재하는 산출물 | 판별되는 완료 단계 | 이어서 할 일 |
|---|---|---|
| `00_setup/prereqs.json` (resolvedMatFiles 포함) | 의존성 해석 완료 | 인트로스펙션부터 |
| `00_setup/model_interface.json` | Phase 0 완료 | Phase 1부터 |
| `01_requirements/requirements_summary.md` | Phase 1 완료 | Phase 2부터 |
| `02_testcases/*.md` + `03_vectors/*.csv` | Phase 2 완료 | **Gate A부터** (기존 TC 재리뷰) |
| `04_results/<런>/run_summary.json` | 과거 실행 이력 있음 | 새 런 폴더로 Phase 3, 또는 리포트만 재생성 |

- "처음부터"를 선택해도 **기존 `04_results/` 런 폴더는 절대 삭제하지 않는다** —
  새 런은 항상 새 타임스탬프 폴더에 쌓인다.
- 사용자가 TC/벡터 파일을 직접 수정한 흔적이 있으면(Gate A 안내대로) 재검증
  (시간격자·leaf 전수 검사) 후 진행한다.
