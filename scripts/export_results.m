function result = export_results(resultDir, outJsonPath)
%EXPORT_RESULTS  런 폴더의 TC별 verdict JSON을 집계하여 run_summary.json을 만든다.
%
%   export_results('C:\...\TestArtifacts\LowbeamController\04_results\20260612_1530', '')
%
%   인자
%     resultDir   : run_mil_test가 *_verdict.json을 저장한 런 폴더
%     outJsonPath : 출력 경로. ''이면 <resultDir>\run_summary.json
%
%   출력 JSON: { status, mode:"MIL", generatedAt, resultDir,
%               total, pass, fail, error, tcs:[{tc, overall, failedSignals}] }

result = struct('status','ok', 'mode','MIL', 'total',0, 'pass',0, 'fail',0, ...
                'error',0, 'summaryPath','', 'message','');
try
    rd = char(resultDir);
    if ~isfolder(rd)
        error('런 폴더가 존재하지 않음: %s', rd);
    end
    if isempty(char(outJsonPath))
        outJsonPath = fullfile(rd, 'run_summary.json');
    end

    files = dir(fullfile(rd, '*_verdict.json'));
    tcs = {};
    for i = 1:numel(files)
        f = fullfile(files(i).folder, files(i).name);
        v = jsondecode(fileread(f));
        entry = struct('tc', '', 'overall', 'ERROR', 'failedSignals', {{}});
        if isfield(v, 'tc'),      entry.tc      = v.tc;      end
        if isfield(v, 'overall'), entry.overall = v.overall; end
        if isfield(v, 'signals')
            sigs = v.signals;
            failed = {};
            for k = 1:numel(sigs)
                s = get_elem(sigs, k);
                if isfield(s, 'verdict') && ~strcmp(s.verdict, 'PASS')
                    failed{end+1} = s.name; %#ok<AGROW>
                end
            end
            entry.failedSignals = failed;
        end
        tcs{end+1} = entry; %#ok<AGROW>

        switch entry.overall
            case 'PASS', result.pass  = result.pass + 1;
            case 'FAIL', result.fail  = result.fail + 1;
            otherwise,   result.error = result.error + 1;
        end
    end
    result.total = numel(tcs);

    summary = struct('mode','MIL', ...
                     'generatedAt', datestr(now, 'yyyy-mm-dd HH:MM:SS'), ...
                     'resultDir', rd, ...
                     'total', result.total, 'pass', result.pass, ...
                     'fail', result.fail, 'error', result.error, ...
                     'tcs', {tcs});
    write_json_file(char(outJsonPath), summary);
    result.summaryPath = char(outJsonPath);
catch ME
    result.status  = 'error';
    result.message = ME.message;
end

emit_result_json(result);
end

function e = get_elem(arr, k)
% jsondecode는 동질 배열을 struct array로, 이질 배열을 cell로 반환 — 둘 다 처리
if iscell(arr), e = arr{k}; else, e = arr(k); end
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
