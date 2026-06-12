function cmp = compare_tolerance(actVals, expVals, timeGrid, absTol, relTol)
%COMPARE_TOLERANCE  허용오차 기반 Pass/Fail 판정 — 이 스킬의 유일한 판정 권위.
%
%   cmp = compare_tolerance(actVals, expVals, timeGrid, absTol, relTol)
%
%   판정 (신호별, 샘플별):
%       pass  <=>  모든 샘플에서  |act - exp| <= absTol + relTol * |exp|
%
%   인자
%     actVals  : 실제 출력 값 벡터 (기대값과 동일 시간 격자로 리샘플 완료 상태)
%     expVals  : 기대값 벡터
%     timeGrid : 시간 격자 벡터 (firstFailTime 산출용)
%     absTol   : 절대 허용오차 (boolean/enum/정수 신호 기본 0 = 정확 일치)
%     relTol   : 상대 허용오차 (기본 0)
%
%   반환 struct
%     verdict       : 'PASS' | 'FAIL' | 'ERROR'
%     maxError      : 최대 절대 오차
%     firstFailTime : 최초 실패 시각 (실패 없으면 [])
%     failCount     : 실패 샘플 수
%     numSamples    : 비교 샘플 수
%
%   주의: 이 함수의 판정 의미를 변경하지 말 것. 다른 스크립트/리포트는 모두
%   이 함수의 결과를 그대로 신뢰한다.

cmp = struct('verdict','PASS', 'maxError',0, 'firstFailTime',[], ...
             'failCount',0, 'numSamples',numel(expVals));

act  = double(actVals(:));
expv = double(expVals(:));
t    = double(timeGrid(:));

if numel(act) ~= numel(expv)
    cmp.verdict = 'ERROR';
    cmp.message = sprintf('샘플 수 불일치: actual=%d, expected=%d', numel(act), numel(expv));
    return;
end
if numel(t) ~= numel(expv)
    cmp.verdict = 'ERROR';
    cmp.message = sprintf('시간 격자 길이 불일치: time=%d, expected=%d', numel(t), numel(expv));
    return;
end

err   = abs(act - expv);
limit = absTol + relTol .* abs(expv);
fails = err > limit;

if ~isempty(err)
    cmp.maxError = max(err);
end
cmp.failCount = sum(fails);
if any(fails)
    cmp.verdict       = 'FAIL';
    cmp.firstFailTime = t(find(fails, 1, 'first'));
end
end
