function result = load_dependencies(matFileListStr)
%LOAD_DEPENDENCIES  .mat 파일 목록을 순서대로 base workspace에 로드한다.
%
%   load_dependencies('C:\proj\IF\BusDefs.mat;C:\proj\Cal\Cal_Lowbeam.mat')
%
%   인자
%     matFileListStr : ';' 구분 .mat 전체 경로 목록 (문자열)
%
%   동작
%     - 목록 순서대로 base workspace에 load (멱등 — 반복 호출 안전)
%     - base workspace를 절대 clear 하지 않는다 (스킬 절대 규칙)
%     - 직접 호출(nargout==0) 시 센티넬 JSON 출력,
%       다른 스크립트에서 result = load_dependencies(...) 호출 시 struct만 반환

result = struct('status','ok', 'loaded',{{}}, 'missingFiles',{{}}, 'message','');
try
    files = split_path_list(matFileListStr);
    loaded  = {};
    missing = {};
    for i = 1:numel(files)
        f = files{i};
        if ~isfile(f)
            missing{end+1} = f; %#ok<AGROW>
            continue;
        end
        info = whos('-file', f);
        evalin('base', sprintf('load(''%s'');', strrep(f, '''', '''''')));
        loaded{end+1} = struct('file', f, 'varCount', numel(info)); %#ok<AGROW>
    end
    result.loaded       = loaded;
    result.missingFiles = missing;
    if ~isempty(missing)
        result.status  = 'error';
        result.message = sprintf('%d개 .mat 파일을 찾을 수 없음: %s', ...
            numel(missing), strjoin(missing, '; '));
    end
catch ME
    result.status  = 'error';
    result.message = ME.message;
end

if nargout == 0
    emit_result_json(result);
end
end

function parts = split_path_list(s)
parts = strtrim(strsplit(char(s), ';'));
parts = parts(~cellfun(@isempty, parts));
end

function emit_result_json(s)
fprintf('===RESULT_JSON_BEGIN===\n%s\n===RESULT_JSON_END===\n', jsonencode(s));
end
