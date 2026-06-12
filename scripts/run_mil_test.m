function result = run_mil_test(componentName, harnessName, vectorFile, resultDir, fixedStepStr, matListStr)
%RUN_MIL_TEST  테스트 벡터 1개를 MIL(Normal 모드)로 실행하고 허용오차 판정한다.
%
%   run_mil_test('LowbeamController', 'LowbeamController_MILHarness', ...
%                'C:\...\03_vectors\TC_LowbeamController_001_vectors.csv', ...
%                'C:\...\04_results\20260612_1530', '0.005', 'C:\...\BusDefs.mat;...')
%
%   인자
%     componentName : 모델 이름
%     harnessName   : create_mil_harness가 만든 하네스 이름
%     vectorFile    : 테스트 벡터 CSV/Excel (스키마: references/vector_schema.md)
%     resultDir     : 결과 저장 폴더 (런 단위 폴더 — 이미 타임스탬프 포함)
%     fixedStepStr  : 기본 레이트 문자열 (예: '0.005') — 시간 격자 검증 기준
%     matListStr    : ';' 구분 .mat 의존성 목록 (매 TC마다 재로드 — 멱등이라 안전)
%
%   산출물 (resultDir 아래)
%     <TC>_verdict.json  : 신호별/전체 판정 (mode="MIL")
%     <TC>_signals.mat   : 시간 격자 + 신호별 expected/actual 원자료
%     <TC>_<신호>.png    : 신호별 expected vs actual 비교 플롯
%
%   판정은 compare_tolerance.m이 유일한 권위다.

result = struct('status','ok', 'tc','', 'overall','', 'verdictPath','', 'message','');
mdl = char(componentName);
hn  = char(harnessName);
[~, tcName] = fileparts(char(vectorFile));
result.tc = tcName;
try
    dep = load_dependencies(char(matListStr));
    if strcmp(dep.status, 'error')
        error('의존성 로드 실패: %s', dep.message);
    end
    fixedStep = str2double(fixedStepStr);
    rd = char(resultDir);
    if ~isfolder(rd), mkdir(rd); end

    % --- 1. 벡터 파싱 + 시간 격자 검증 -------------------------------------
    [hdr, dataMat, meta] = parse_vector_file(char(vectorFile));
    tCol = find(strcmpi(hdr, 'time'), 1);
    if isempty(tCol)
        error('벡터 파일에 time 열이 없음: %s', vectorFile);
    end
    t = dataMat(:, tCol);
    validate_time_grid(t, fixedStep);

    isExp   = startsWith(hdr, 'EXP_');
    isInput = ~isExp & (1:numel(hdr)) ~= tCol;

    % --- 2. 입력 Dataset 구성 (버스 leaf -> struct-of-timeseries) ----------
    load_system(mdl);
    inNames = root_inport_names(mdl);
    ds = build_input_dataset(hdr(isInput), dataMat(:, isInput), t, meta, inNames);

    % --- 3. 하네스 로드 + 컴포넌트 출력 로깅 설정 ---------------------------
    sltest.harness.load(mdl, hn);
    outNames = root_outport_names(mdl);
    set_output_logging(hn, mdl, outNames);

    % --- 4. SimulationInput 구성 및 실행 (Normal 모드 = MIL) ----------------
    simIn = Simulink.SimulationInput(hn);
    simIn = simIn.setExternalInput(ds);
    simIn = simIn.setModelParameter( ...
        'SimulationMode',    'normal', ...
        'LoadExternalInput', 'on', ...
        'StopTime',          num2str(t(end)), ...
        'SaveOutput',        'on', ...
        'SaveFormat',        'Dataset', ...
        'SignalLogging',     'on', ...
        'SignalLoggingName', 'logsout');
    for i = 1:numel(meta.params)
        p = meta.params{i};
        try
            simIn = simIn.setVariable(p.name, p.value);
        catch
            % 모델 레퍼런스 워크스페이스 소속 변수 폴백
            simIn = simIn.setVariable(p.name, p.value, 'Workspace', mdl);
        end
    end

    out = sim(simIn);
    logsout = out.logsout;

    % --- 5. EXP_ 열별 비교 판정 + 플롯 --------------------------------------
    expIdx  = find(isExp);
    if isempty(expIdx)
        error('벡터 파일에 EXP_ 기대값 열이 없음 — 판정 불가: %s', vectorFile);
    end
    signals = {};
    signalsData = struct('time', t);
    for i = 1:numel(expIdx)
        col     = expIdx(i);
        sigName = extractAfter(hdr{col}, 'EXP_');
        expVals = dataMat(:, col);
        [absTol, relTol] = tolerance_of(meta, hdr{col});

        s = struct('name', sigName, 'absTol', absTol, 'relTol', relTol);
        try
            actVals = extract_actual(logsout, sigName, t);
            cmp     = compare_tolerance(actVals, expVals, t, absTol, relTol);
            s.verdict       = cmp.verdict;
            s.maxError      = cmp.maxError;
            s.firstFailTime = cmp.firstFailTime;
            s.failCount     = cmp.failCount;
            s.numSamples    = cmp.numSamples;
            if isfield(cmp, 'message'), s.message = cmp.message; end

            save_plot(rd, tcName, sigName, t, expVals, actVals, s.verdict);
            fld = matlab.lang.makeValidName(sigName);
            signalsData.(fld) = struct('expected', expVals, 'actual', actVals);
        catch ME2
            s.verdict = 'ERROR';
            s.message = ME2.message;
        end
        signals{end+1} = s; %#ok<AGROW>
    end

    % --- 6. 전체 판정 + 산출물 저장 -----------------------------------------
    verdicts = cellfun(@(x) string(x.verdict), signals);
    if any(verdicts == "ERROR")
        overall = 'ERROR';
    elseif any(verdicts == "FAIL")
        overall = 'FAIL';
    else
        overall = 'PASS';
    end

    verdict = struct('mode','MIL', 'tc',tcName, 'model',mdl, 'harness',hn, ...
                     'vectorFile',char(vectorFile), ...
                     'runAt',datestr(now,'yyyy-mm-dd HH:MM:SS'), ...
                     'overall',overall, 'signals',{signals});
    vPath = fullfile(rd, [tcName '_verdict.json']);
    write_json_file(vPath, verdict);
    save(fullfile(rd, [tcName '_signals.mat']), 'signalsData');

    result.overall     = overall;
    result.verdictPath = vPath;
catch ME
    result.status  = 'error';
    msg = ME.message;
    if ~isempty(regexpi(msg, 'undefined (variable|function)|unresolved|bus object', 'once'))
        msg = ['[HINT: .mat 의존성 누락 의심 — verify_mil_prereqs 재실행 권장] ' msg];
    end
    result.message = msg;
end

emit_result_json(result);
end

% =========================================================================
% 벡터 파싱
% =========================================================================
function [hdr, dataMat, meta] = parse_vector_file(f)
% 1행 = 헤더. 이후 첫 열이 '#'으로 시작하는 행은 메타행(#TYPE/#ABSTOL/#RELTOL/#PARAM).
C = readcell(f);
hdr = cellfun(@(x) strtrim(char(string(x))), C(1, :), 'UniformOutput', false);

meta = struct('typeRow',{{}}, 'absRow',{{}}, 'relRow',{{}}, 'params',{{}}, 'hdr',{hdr});
dataRows = [];
for r = 2:size(C, 1)
    c1 = C{r, 1};
    if (ischar(c1) || isstring(c1)) && startsWith(strtrim(char(c1)), '#')
        tag = upper(strtrim(char(c1)));
        switch tag
            case '#TYPE',   meta.typeRow = C(r, :);
            case '#ABSTOL', meta.absRow  = C(r, :);
            case '#RELTOL', meta.relRow  = C(r, :);
            case '#PARAM'
                pname = strtrim(char(string(C{r, 2})));
                pval  = to_number(C{r, 3});
                if isempty(pname) || isnan(pval)
                    error('#PARAM 메타행 형식 오류 (행 %d): 2열=이름, 3열=숫자값', r);
                end
                meta.params{end+1} = struct('name', pname, 'value', pval);
            otherwise
                error('알 수 없는 메타행 태그: %s (행 %d)', tag, r);
        end
    else
        dataRows(end+1) = r; %#ok<AGROW>
    end
end

if isempty(dataRows)
    error('벡터 파일에 데이터 행이 없음: %s', f);
end
dataMat = nan(numel(dataRows), numel(hdr));
for i = 1:numel(dataRows)
    for j = 1:numel(hdr)
        dataMat(i, j) = to_number(C{dataRows(i), j});
    end
end
if any(isnan(dataMat(:)))
    [bi, bj] = find(isnan(dataMat), 1);
    error('벡터 데이터에 숫자가 아닌/빈 셀 존재: 행 %d, 열 "%s"', ...
          dataRows(bi), hdr{bj});
end
end

function v = to_number(c)
if isnumeric(c)
    v = double(c);
elseif islogical(c)
    v = double(c);
elseif ischar(c) || isstring(c)
    v = str2double(c);
else
    v = NaN;   % missing 등
end
end

function validate_time_grid(t, fixedStep)
if any(diff(t) <= 0)
    error('time 열이 단조 증가하지 않음');
end
if isnan(fixedStep) || fixedStep <= 0
    error('fixedStep 값이 유효하지 않음');
end
ratio = t / fixedStep;
if any(abs(ratio - round(ratio)) > 1e-9)
    bad = t(find(abs(ratio - round(ratio)) > 1e-9, 1));
    error('time 값 %.6g 이 기본 레이트 %.6g 의 정수배가 아님', bad, fixedStep);
end
end

% =========================================================================
% 입력 Dataset 구성
% =========================================================================
function names = root_inport_names(mdl)
blks = find_system(mdl, 'SearchDepth',1, 'BlockType','Inport');
nums = cellfun(@(b) str2double(get_param(b,'Port')), blks);
[~, ix] = sort(nums);
names = cellfun(@(b) get_param(b,'Name'), blks(ix), 'UniformOutput', false);
end

function names = root_outport_names(mdl)
blks = find_system(mdl, 'SearchDepth',1, 'BlockType','Outport');
nums = cellfun(@(b) str2double(get_param(b,'Port')), blks);
[~, ix] = sort(nums);
names = cellfun(@(b) get_param(b,'Name'), blks(ix), 'UniformOutput', false);
end

function ds = build_input_dataset(cols, vals, t, meta, inNames)
% cols의 루트(첫 '.' 이전)별로 그룹핑: 단순 신호는 timeseries,
% 버스는 struct-of-timeseries로 재조립하여 Inport명으로 Dataset에 추가.
roots = cellfun(@(c) first_token(c), cols, 'UniformOutput', false);
uRoots = unique(roots, 'stable');

% 모든 루트가 실제 Inport인지 / 모든 Inport가 커버되는지 검증
unknown = setdiff(uRoots, inNames);
if ~isempty(unknown)
    error('벡터 열의 루트 "%s" 가 Inport 목록(%s)에 없음 — model_interface.json과 대조할 것', ...
          strjoin(unknown, ', '), strjoin(inNames, ', '));
end
missing = setdiff(inNames, uRoots);
if ~isempty(missing)
    error('Inport "%s" 에 해당하는 벡터 열이 없음 — 모든 입력(스텁 포함)을 채워야 함', ...
          strjoin(missing, ', '));
end

ds = Simulink.SimulationData.Dataset;
for r = 1:numel(inNames)           % Inport 포트 순서대로 추가
    root = inNames{r};
    sel  = strcmp(roots, root);
    selCols = cols(sel);
    selVals = vals(:, sel);
    if numel(selCols) == 1 && ~contains(selCols{1}, '.')
        elem = make_ts(selVals(:, 1), t, type_of(meta, selCols{1}));
    else
        elem = struct();
        for k = 1:numel(selCols)
            parts = strsplit(selCols{k}, '.');
            if numel(parts) < 2
                error('버스 입력 "%s" 에 단순 열 "%s" 혼재 — leaf는 dot-notation 필수', ...
                      root, selCols{k});
            end
            ts = make_ts(selVals(:, k), t, type_of(meta, selCols{k}));
            elem = set_nested(elem, parts(2:end), ts);
        end
    end
    ds = ds.addElement(elem, root);
end
end

function tok = first_token(c)
p = strsplit(c, '.');
tok = p{1};
end

function s = set_nested(s, fieldPath, ts)
if numel(fieldPath) == 1
    s.(fieldPath{1}) = ts;
else
    if ~isfield(s, fieldPath{1}), s.(fieldPath{1}) = struct(); end
    s.(fieldPath{1}) = set_nested(s.(fieldPath{1}), fieldPath(2:end), ts);
end
end

function ts = make_ts(vals, t, typeStr)
switch lower(typeStr)
    case {'', 'double'}
        cv = double(vals);
    case 'single'
        cv = single(vals);
    case {'boolean', 'logical'}
        cv = logical(vals);
    case {'int8','uint8','int16','uint16','int32','uint32'}
        cv = cast(vals, lower(typeStr));
    otherwise
        % 열거형 등 사용자 정의 타입: 클래스 생성자 시도
        try
            cv = feval(typeStr, vals);
        catch
            error(['지원하지 않는 #TYPE "%s" — 열거형이면 정의 .m 클래스가 ' ...
                   'MATLAB 경로에 있어야 함'], typeStr);
        end
end
ts = timeseries(cv, t);
ts.DataInfo.Interpolation = tsdata.interpolation('zoh');   % 스텝 의미 — 보간 금지
end

function typeStr = type_of(meta, colName)
typeStr = meta_cell(meta.typeRow, meta.hdr, colName, '');
if ~ischar(typeStr), typeStr = char(string(typeStr)); end
typeStr = strtrim(typeStr);
end

function [absTol, relTol] = tolerance_of(meta, colName)
absTol = to_number_default(meta_cell(meta.absRow, meta.hdr, colName, 0), 0);
relTol = to_number_default(meta_cell(meta.relRow, meta.hdr, colName, 0), 0);
end

function v = meta_cell(row, hdr, colName, default)
v = default;
if isempty(row), return; end
j = find(strcmp(hdr, colName), 1);
if isempty(j) || j > numel(row), return; end
c = row{j};
if (ischar(c) && isempty(strtrim(c))) || any(ismissing(string(c)))
    return;
end
v = c;
end

function v = to_number_default(c, default)
v = to_number(c);
if isnan(v), v = default; end
end

% =========================================================================
% 출력 로깅 / 추출
% =========================================================================
function set_output_logging(hn, mdl, outNames)
% 하네스 안의 컴포넌트 블록 출력 포트에 신호 로깅을 건다.
% 로깅 이름 = 컴포넌트 Outport 블록 이름 (포트 순서 일치).
compBlk = find_component_block(hn, mdl);
ph = get_param(compBlk, 'PortHandles');
if numel(ph.Outport) ~= numel(outNames)
    error('컴포넌트 블록 출력 포트 수(%d)와 Outport 수(%d) 불일치', ...
          numel(ph.Outport), numel(outNames));
end
for k = 1:numel(ph.Outport)
    set_param(ph.Outport(k), 'DataLogging', 'on', ...
              'DataLoggingNameMode', 'Custom', ...
              'DataLoggingName', outNames{k});
end
end

function blk = find_component_block(hn, mdl)
cand = find_system(hn, 'SearchDepth',1, 'BlockType','ModelReference');
for i = 1:numel(cand)
    if strcmpi(get_param(cand{i}, 'ModelName'), mdl)
        blk = cand{i};
        return;
    end
end
% Model 블록이 아닌 형태(변환 서브시스템 등)면 모델명과 같은 이름의 블록 폴백
h = getSimulinkBlockHandle([hn '/' mdl]);
if h ~= -1
    blk = [hn '/' mdl];
    return;
end
error('하네스 %s 안에서 컴포넌트 블록(%s)을 찾을 수 없음', hn, mdl);
end

function actVals = extract_actual(logsout, sigName, tGrid)
parts = strsplit(sigName, '.');
root  = parts{1};
el = [];
loggedNames = cell(1, logsout.numElements);
for i = 1:logsout.numElements
    e = logsout.getElement(i);
    loggedNames{i} = e.Name;
    if strcmp(e.Name, root)
        el = e;
        break;
    end
end
if isempty(el)
    error('로깅된 출력에서 "%s" 를 찾을 수 없음 (로깅된 이름: %s)', ...
          root, strjoin(loggedNames, ', '));
end
v = el.Values;
for k = 2:numel(parts)        % 버스 출력: struct-of-timeseries 내비게이션
    if ~isstruct(v) || ~isfield(v, parts{k})
        error('버스 출력 "%s" 안에 leaf "%s" 가 없음', root, parts{k});
    end
    v = v.(parts{k});
end
if ~isa(v, 'timeseries')
    error('신호 "%s" 의 로깅 값이 timeseries가 아님 (%s)', sigName, class(v));
end
v.DataInfo.Interpolation = tsdata.interpolation('zoh');
v = resample(v, tGrid);
actVals = double(squeeze(v.Data));
actVals = actVals(:);
end

% =========================================================================
% 산출물
% =========================================================================
function save_plot(rd, tcName, sigName, t, expVals, actVals, verdict)
fig = figure('Visible', 'off');
c = onCleanup(@() close(fig));
stairs(t, double(expVals), 'b-',  'LineWidth', 1.2); hold on;
stairs(t, double(actVals), 'r--', 'LineWidth', 1.0);
grid on;
legend({'expected', 'actual'}, 'Location', 'best');
xlabel('time [s]');
title(sprintf('%s : %s [%s]', tcName, sigName, verdict), 'Interpreter', 'none');
safe = regexprep(sigName, '[^\w]', '_');
exportgraphics(fig, fullfile(rd, sprintf('%s_%s.png', tcName, safe)));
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
