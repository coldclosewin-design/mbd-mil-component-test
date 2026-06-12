function result = verify_mil_prereqs(componentName, componentPath, matListStr, matIndexJsonPath, outJsonPath)
%VERIFY_MIL_PREREQS  MIL 전제조건 검사 + .mat 의존성 자동 해석 루프.
%
%   verify_mil_prereqs('LowbeamController', 'C:\proj\ASW\LowbeamController.slx', ...
%                      '', 'C:\...\_config\mat_index.json', 'C:\...\00_setup\prereqs.json')
%
%   인자
%     componentName    : 모델 이름
%     componentPath    : 컴포넌트 .slx 전체 경로
%     matListStr       : ';' 구분 — 이미 알려진 .mat 목록 (없으면 '')
%     matIndexJsonPath : index_mat_files가 만든 mat_index.json 경로 (없으면 '')
%     outJsonPath      : 검사 결과 JSON 저장 경로
%
%   동작
%     1. 라이선스 검사 (Simulink, Simulink Test — MIL이므로 코더/컴파일러 불필요)
%     2. 보호 모델(.slxp) 검사
%     3. 의존성 자동 해석 루프 (최대 10회):
%        알려진 .mat 로드 -> 단독 컴파일 시도 -> 실패 시 에러에서 미해결 심볼 추출
%        -> mat_index에서 조회 -> 로드 목록에 추가 -> 재시도
%     4. 성공 시 데이터 딕셔너리 연결 여부 + base workspace 접근 설정 보고
%
%   결과의 resolvedMatFiles를 component_config.json에 저장하여 이후 실행에서 재사용한다.

MAX_ITER = 10;

result = struct('status','ok', ...
                'checks', struct('licenseSimulink',false, 'licenseSimulinkTest',false, ...
                                 'notProtected',false, 'compileOk',false), ...
                'resolvedMatFiles',{{}}, 'autoAdded',{{}}, 'unresolvedSymbols',{{}}, ...
                'dataDictionary','', 'baseWsAccess',[], 'message','');
mdl = char(componentName);
try
    % 1. 라이선스 ----------------------------------------------------------
    result.checks.licenseSimulink     = license('test', 'SIMULINK') == 1;
    result.checks.licenseSimulinkTest = license('test', 'SIMULINK_TEST') == 1;
    if ~result.checks.licenseSimulink
        error('Simulink 라이선스 없음');
    end
    if ~result.checks.licenseSimulinkTest
        error('Simulink Test 라이선스 없음 (하네스 생성에 필요)');
    end

    % 2. 모델 파일 / 보호 모델 ----------------------------------------------
    cp = char(componentPath);
    if endsWith(lower(cp), '.slxp')
        error('보호 모델(.slxp)은 단독 MIL 테스트 불가 — 원본 .slx 위치를 확인할 것');
    end
    if ~isfile(cp)
        error('컴포넌트 모델 파일이 존재하지 않음: %s', cp);
    end
    result.checks.notProtected = true;
    addpath(fileparts(cp));

    % 3. mat_index 로드 (선택) ----------------------------------------------
    varIndex = struct();
    if ~isempty(char(matIndexJsonPath)) && isfile(char(matIndexJsonPath))
        idx = jsondecode(fileread(char(matIndexJsonPath)));
        if isfield(idx, 'varIndex'), varIndex = idx.varIndex; end
    end

    % 4. 의존성 자동 해석 루프 ----------------------------------------------
    current   = split_path_list(matListStr);
    autoAdded = {};
    lastErr   = '';
    for iter = 1:MAX_ITER
        if ~isempty(current)
            dep = load_dependencies(strjoin(current, ';'));
            if strcmp(dep.status, 'error')
                error('의존성 로드 실패: %s', dep.message);
            end
        end

        try
            load_system(mdl);
            feval(mdl, [], [], [], 'compile');
            safe_term(mdl);
            result.checks.compileOk = true;
            break;
        catch ME
            safe_term(mdl);
            lastErr = ME.message;
            syms = extract_missing_symbols(ME.message, mdl);
            [newFiles, stillMissing] = lookup_symbols(syms, varIndex, current);
            if isempty(newFiles)
                result.unresolvedSymbols = stillMissing;
                break;   % 인덱스로 더 해석 불가 — 사용자 개입 필요
            end
            current   = [current, newFiles];   %#ok<AGROW>
            autoAdded = [autoAdded, newFiles]; %#ok<AGROW>
        end
    end

    result.resolvedMatFiles = current;
    result.autoAdded        = autoAdded;

    if ~result.checks.compileOk
        if isempty(result.unresolvedSymbols)
            error('단독 컴파일 실패 (자동 해석 %d회 초과): %s', MAX_ITER, lastErr);
        else
            error(['단독 컴파일 실패 — mat_index에서 해석 불가 심볼: %s. ' ...
                   '추가 .mat 경로 또는 enum 정의 .m 폴더를 사용자에게 질문할 것. 원인: %s'], ...
                  strjoin(result.unresolvedSymbols, ', '), lastErr);
        end
    end

    % 5. 데이터 딕셔너리 ----------------------------------------------------
    dd = get_param(mdl, 'DataDictionary');
    result.dataDictionary = dd;
    if ~isempty(dd)
        try
            d = Simulink.data.dictionary.open(dd);
            result.baseWsAccess = d.EnableAccessToBaseWorkspace;
        catch
            result.baseWsAccess = [];
        end
    end
catch ME
    result.status  = 'error';
    result.message = ME.message;
end

if ~isempty(char(outJsonPath))
    try
        write_json_file(char(outJsonPath), result);
    catch
    end
end
emit_result_json(result);
end

% -------------------------------------------------------------------------
function syms = extract_missing_symbols(msg, mdl)
% 에러 메시지에서 따옴표로 감싼 식별자 후보를 추출한다.
% 예: Undefined variable 'K_Lowbeam', Unresolved Bus object "LampCmdBus" 등
tok  = regexp(msg, '[''"]([A-Za-z][A-Za-z0-9_]*)[''"]', 'tokens');
syms = unique(cellfun(@(c) c{1}, tok, 'UniformOutput', false));
% 모델명 자신과 이미 base에 존재하는 변수는 제외
keep = true(size(syms));
for i = 1:numel(syms)
    if strcmp(syms{i}, mdl) || ...
       evalin('base', sprintf('exist(''%s'',''var'')', syms{i})) == 1
        keep(i) = false;
    end
end
syms = syms(keep);
end

function [newFiles, stillMissing] = lookup_symbols(syms, varIndex, current)
newFiles     = {};
stillMissing = {};
for i = 1:numel(syms)
    f = matlab.lang.makeValidName(syms{i});
    if isfield(varIndex, f)
        files = varIndex.(f).files;
        if ischar(files), files = {files}; end
        if iscell(files) && ~isempty(files)
            % 충돌(다중 정의) 시 첫 파일 사용 — index의 conflicts 목록을
            % 에이전트가 사전에 사용자와 정리했어야 한다.
            cand = files{1};
            if ~any(strcmpi(current, cand)) && ~any(strcmpi(newFiles, cand))
                newFiles{end+1} = cand; %#ok<AGROW>
            end
            continue;
        end
    end
    stillMissing{end+1} = syms{i}; %#ok<AGROW>
end
end

function safe_term(mdl)
try
    feval(mdl, [], [], [], 'term');
catch
end
end

function parts = split_path_list(s)
parts = strtrim(strsplit(char(s), ';'));
parts = parts(~cellfun(@isempty, parts));
end

function write_json_file(p, s)
d = fileparts(p);
if ~isempty(d) && ~isfolder(d), mkdir(d); end
fid = fopen(p, 'w', 'n', 'UTF-8');
if fid < 0, error('JSON 파일을 쓸 수 없음: %s', p); end
c = onCleanup(@() fclose(fid));
fwrite(fid, jsonencode(s, 'PrettyPrint', true), 'char');
end

function emit_result_json(s)
fprintf('===RESULT_JSON_BEGIN===\n%s\n===RESULT_JSON_END===\n', jsonencode(s));
end
