function result = create_mil_harness(componentName, matListStr, harnessDir)
%CREATE_MIL_HARNESS  컴포넌트용 MIL(Normal 모드) 하네스를 생성하거나 재사용한다.
%
%   create_mil_harness('LowbeamController', 'C:\...\BusDefs.mat;...', ...
%                      'C:\...\TestArtifacts\LowbeamController\harness')
%
%   인자
%     componentName : 모델 이름
%     matListStr    : ';' 구분 .mat 의존성 목록
%     harnessDir    : 하네스 외부 저장 폴더
%
%   정책
%     - 하네스명 <컴포넌트>_MILHarness. 이미 있으면 재사용.
%     - 'SaveExternally', true 필수 — 원본 .slx를 절대 수정하지 않는다.
%     - 'Source','Inport' — 하네스 루트 Inport를 통해 SimulationInput의
%       setExternalInput(Dataset)으로 벡터를 주입한다 (run_mil_test 참조).
%     - VerificationMode는 지정하지 않는다 (기본 = Normal 모드 = MIL).
%       이 스킬은 SIL/PIL 모드를 절대 사용하지 않는다.

result = struct('status','ok', 'harness','', 'reused',false, 'message','');
mdl = char(componentName);
try
    dep = load_dependencies(char(matListStr));
    if strcmp(dep.status, 'error')
        error('의존성 로드 실패: %s', dep.message);
    end

    load_system(mdl);
    harnessName = [mdl '_MILHarness'];

    % 기존 하네스 재사용 검사 ------------------------------------------------
    existing = false;
    hl = sltest.harness.find(mdl);
    if ~isempty(hl)
        if isfield(hl, 'name')
            names = {hl.name};
        elseif isfield(hl, 'Name')
            names = {hl.Name};
        else
            names = {};
        end
        existing = any(strcmp(names, harnessName));
    end

    if existing
        result.reused = true;
    else
        hd = char(harnessDir);
        if ~isfolder(hd), mkdir(hd); end
        sltest.harness.create(mdl, ...
            'Name',           harnessName, ...
            'SaveExternally', true, ...
            'HarnessPath',    hd, ...
            'Source',         'Inport');
        % 생성 직후 닫아 상태 꼬임 방지 — run_mil_test가 필요 시 load한다
        sltest.harness.close(mdl, harnessName);
    end

    result.harness = harnessName;
catch ME
    result.status  = 'error';
    result.message = ME.message;
end

emit_result_json(result);
end

function emit_result_json(s)
fprintf('===RESULT_JSON_BEGIN===\n%s\n===RESULT_JSON_END===\n', jsonencode(s));
end
