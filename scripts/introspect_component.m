function result = introspect_component(componentName, matListStr, outJsonPath)
%INTROSPECT_COMPONENT  컴포넌트 모델의 I/O 인터페이스·샘플타임을 수집한다.
%
%   introspect_component('LowbeamController', 'C:\...\BusDefs.mat;...', ...
%                        'C:\...\00_setup\model_interface.json')
%
%   인자
%     componentName : 모델 이름 (확장자 없이 — 모델 폴더가 MATLAB 경로에 있어야 함)
%     matListStr    : ';' 구분 .mat 의존성 목록 (verify_mil_prereqs의 resolvedMatFiles)
%     outJsonPath   : model_interface.json 저장 경로
%
%   수집 항목: Inport/Outport (이름, 선언/컴파일 타입, 차원, 샘플타임),
%             버스 leaf(dot-notation 재귀 평탄화), 솔버/고정스텝,
%             멀티레이트 여부와 기본 레이트(fundamental rate), 데이터 딕셔너리.
%
%   주의: 컴파일 모드 진입 후 'term'은 onCleanup으로 보장한다.

result = struct('status','ok', 'model',char(componentName), ...
                'numInports',0, 'numOutports',0, 'interfacePath',char(outJsonPath), ...
                'message','');
mdl = char(componentName);
try
    dep = load_dependencies(char(matListStr));
    if strcmp(dep.status, 'error')
        error('의존성 로드 실패: %s', dep.message);
    end

    load_system(mdl);   % open_system 금지 (헤드리스 안전)

    info = struct();
    info.model            = mdl;
    info.solverType       = get_param(mdl, 'SolverType');
    info.fixedStep        = get_param(mdl, 'FixedStep');
    info.systemTargetFile = get_param(mdl, 'SystemTargetFile');
    info.dataDictionary   = get_param(mdl, 'DataDictionary');

    if ~strcmp(info.solverType, 'Fixed-step')
        error('SolverType이 Fixed-step이 아님 (%s) — 이 스킬은 고정주기 모델 전용', info.solverType);
    end

    inBlks  = sort_by_port(find_system(mdl, 'SearchDepth',1, 'BlockType','Inport'));
    outBlks = sort_by_port(find_system(mdl, 'SearchDepth',1, 'BlockType','Outport'));

    % --- 컴파일 모드에서 타입/차원/샘플타임 수집 (term을 onCleanup으로 보장) ---
    feval(mdl, [], [], [], 'compile');
    termGuard = onCleanup(@() safe_term(mdl)); %#ok<NASGU>

    info.inports  = collect_ports(inBlks,  'in',  info.dataDictionary);
    info.outports = collect_ports(outBlks, 'out', info.dataDictionary);

    clear termGuard;   % 즉시 term

    % --- 샘플타임 집계: 멀티레이트 판별 + 기본 레이트 ---
    periods = [];
    allPorts = [info.inports, info.outports];
    for k = 1:numel(allPorts)
        st = allPorts{k}.sampleTime;
        if ~isempty(st) && st(1) > 0
            periods(end+1) = st(1); %#ok<AGROW>
        end
    end
    periods = unique(periods);
    info.sampleTimes = periods;
    info.multirate   = numel(periods) > 1;
    if ~isempty(periods)
        info.fundamentalRate = min(periods);
    else
        info.fundamentalRate = str2double(info.fixedStep);
    end

    write_json_file(char(outJsonPath), info);
    result.numInports  = numel(info.inports);
    result.numOutports = numel(info.outports);
    result.multirate   = info.multirate;
    result.fundamentalRate = info.fundamentalRate;
catch ME
    result.status  = 'error';
    result.message = ME.message;
end

emit_result_json(result);
end

% -------------------------------------------------------------------------
function blks = sort_by_port(blks)
nums = cellfun(@(b) str2double(get_param(b, 'Port')), blks);
[~, ix] = sort(nums);
blks = blks(ix);
end

function ports = collect_ports(blks, direction, ddName)
ports = {};
for i = 1:numel(blks)
    b = blks{i};
    p = struct();
    p.name         = get_param(b, 'Name');
    p.port         = str2double(get_param(b, 'Port'));
    p.declaredType = get_param(b, 'OutDataTypeStr');

    cpt = get_param(b, 'CompiledPortDataTypes');
    cpd = get_param(b, 'CompiledPortDimensions');
    if strcmp(direction, 'in')   % Inport 블록은 출력측이 신호
        p.compiledType = first_or_empty(cpt.Outport);
        p.dimensions   = cpd.Outport;
    else                          % Outport 블록은 입력측이 신호
        p.compiledType = first_or_empty(cpt.Inport);
        p.dimensions   = cpd.Inport;
    end
    cst = get_param(b, 'CompiledSampleTime');
    if iscell(cst), cst = cst{1}; end
    p.sampleTime = cst;

    % 버스면 leaf로 재귀 평탄화 (dot-notation)
    p.busLeaves = {};
    busName = bus_name_of(p.declaredType, p.compiledType);
    if ~isempty(busName)
        p.busLeaves = resolve_bus_leaves(busName, p.name, ddName);
    end
    ports{end+1} = p; %#ok<AGROW>
end
end

function v = first_or_empty(c)
if iscell(c) && ~isempty(c), v = c{1};
elseif ischar(c),            v = c;
else,                        v = '';
end
end

function nm = bus_name_of(declared, compiled)
nm = '';
if startsWith(declared, 'Bus:')
    nm = strtrim(extractAfter(declared, 'Bus:'));
elseif ~isempty(compiled) && evalin('base', sprintf( ...
        'exist(''%s'',''var'') && isa(%s,''Simulink.Bus'')', compiled, compiled))
    nm = compiled;   % 컴파일 타입이 버스 객체명인 경우
end
end

function leaves = resolve_bus_leaves(busName, prefix, ddName)
busObj = find_bus_object(busName, ddName);
leaves = {};
for i = 1:numel(busObj.Elements)
    el = busObj.Elements(i);
    nm = [prefix '.' el.Name];
    dt = el.DataType;
    if startsWith(dt, 'Bus:')
        sub = strtrim(extractAfter(dt, 'Bus:'));
        leaves = [leaves, resolve_bus_leaves(sub, nm, ddName)]; %#ok<AGROW>
    else
        leaves{end+1} = struct('name', nm, 'dataType', dt, ...
                               'dimensions', el.Dimensions); %#ok<AGROW>
    end
end
end

function obj = find_bus_object(busName, ddName)
if evalin('base', sprintf('exist(''%s'',''var'')', busName)) == 1
    obj = evalin('base', busName);
elseif ~isempty(ddName)
    d   = Simulink.data.dictionary.open(ddName);
    sec = getSection(d, 'Design Data');
    obj = getValue(getEntry(sec, busName));
else
    error(['버스 객체를 찾을 수 없음: %s — 버스 정의 .mat이 로드되었는지 확인 ' ...
           '(verify_mil_prereqs 재실행)'], busName);
end
if ~isa(obj, 'Simulink.Bus')
    error('%s는 Simulink.Bus가 아님 (%s)', busName, class(obj));
end
end

function safe_term(mdl)
try
    feval(mdl, [], [], [], 'term');
catch
    % 이미 term된 상태면 무시
end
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
