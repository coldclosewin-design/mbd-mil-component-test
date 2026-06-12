function result = index_mat_files(matDirsStr, extraFilesStr, outJsonPath)
%INDEX_MAT_FILES  .mat 폴더들을 스캔하여 변수명 -> 파일 역인덱스를 생성한다.
%
%   index_mat_files('C:\proj\IF;C:\proj\Cal', '', 'C:\...\TestArtifacts\_config\mat_index.json')
%
%   인자
%     matDirsStr    : ';' 구분 .mat 폴더 목록 (재귀 스캔)
%     extraFilesStr : ';' 구분 개별 .mat 파일 목록 (없으면 '')
%     outJsonPath   : 인덱스 JSON 저장 경로
%
%   출력 JSON(파일): { generatedAt, matFiles:[{path,mtime,vars:[{name,class,size}]}],
%                      varIndex:{<var>:{name,class,files:[...]}}, conflicts:[{var,files}] }
%   콘솔 센티넬 JSON: 요약(파일 수/변수 수/충돌 목록)만 출력한다.

result = struct('status','ok', 'matFileCount',0, 'varCount',0, ...
                'conflicts',{{}}, 'indexPath',char(outJsonPath), 'message','');
try
    dirs   = split_path_list(matDirsStr);
    extras = split_path_list(extraFilesStr);

    files = {};
    for i = 1:numel(dirs)
        d = dirs{i};
        if ~isfolder(d)
            error('mat 소스 폴더가 존재하지 않음: %s', d);
        end
        L = dir(fullfile(d, '**', '*.mat'));
        for k = 1:numel(L)
            files{end+1} = fullfile(L(k).folder, L(k).name); %#ok<AGROW>
        end
    end
    for i = 1:numel(extras)
        if ~isfile(extras{i})
            error('mat 파일이 존재하지 않음: %s', extras{i});
        end
        files{end+1} = extras{i}; %#ok<AGROW>
    end
    files = unique(files, 'stable');

    matFiles   = {};
    varNames   = {};
    varFiles   = {};
    varClasses = {};
    for i = 1:numel(files)
        f  = files{i};
        fi = dir(f);
        entry = struct('path', f, 'mtime', fi.date);
        try
            w = whos('-file', f);
        catch ME2
            entry.vars  = {};
            entry.error = ME2.message;   % 읽기 불가 파일은 기록만 하고 계속
            matFiles{end+1} = entry; %#ok<AGROW>
            continue;
        end
        vars = cell(1, numel(w));
        for k = 1:numel(w)
            vars{k} = struct('name', w(k).name, 'class', w(k).class, 'size', w(k).size);
            varNames{end+1}   = w(k).name;   %#ok<AGROW>
            varFiles{end+1}   = f;           %#ok<AGROW>
            varClasses{end+1} = w(k).class;  %#ok<AGROW>
        end
        entry.vars = vars;
        matFiles{end+1} = entry; %#ok<AGROW>
    end

    varIndex  = struct();
    conflicts = {};
    [uNames, ~, ic] = unique(varNames);
    for k = 1:numel(uNames)
        fl    = varFiles(ic == k);
        fname = matlab.lang.makeValidName(uNames{k});
        varIndex.(fname) = struct('name', uNames{k}, ...
                                  'class', varClasses{find(ic == k, 1)}, ...
                                  'files', {fl});
        if numel(fl) > 1
            conflicts{end+1} = struct('var', uNames{k}, 'files', {fl}); %#ok<AGROW>
        end
    end

    idx = struct('generatedAt', datestr(now, 'yyyy-mm-dd HH:MM:SS'), ...
                 'matFiles', {matFiles}, ...
                 'varIndex', varIndex, ...
                 'conflicts', {conflicts});
    write_json_file(char(outJsonPath), idx);

    result.matFileCount = numel(matFiles);
    result.varCount     = numel(uNames);
    result.conflicts    = conflicts;
catch ME
    result.status  = 'error';
    result.message = ME.message;
end

emit_result_json(result);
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
