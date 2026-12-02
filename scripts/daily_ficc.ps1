# Daily_FICC_News_Bot - 매일 19시 로컬 자동 실행 러너
#
# 구조: claude -p (헤드리스)로 수집·작성 → 파일 저장 → send_telegram.py로 전송
#   - Claude에는 WebSearch/WebFetch/Read/Write만 허용(Bash 미사용: 이 PC는 Bash가 exit 5로 고장)
#   - 전송은 검증된 파이썬 스크립트가 담당 → 실패해도 이 스크립트가 반드시 알림을 보낸다
#
# 수동 실행:  powershell -ExecutionPolicy Bypass -File daily_ficc.ps1
# 특정 날짜:  ... -File daily_ficc.ps1 -TargetDate 2026-07-23

param(
    [string]$TargetDate = ""
)

$ErrorActionPreference = "Continue"

# 스킬 루트는 이 스크립트의 위치에서 역산한다(scripts/ 의 부모).
$SkillRoot = Split-Path -Parent $PSScriptRoot
$SendScript = Join-Path $SkillRoot "scripts\send_telegram.py"

# python 은 절대경로로 지정해야 한다. PATH 의 `python` 이 Microsoft Store 스텁이면
# 아무 동작 없이 exit 9009 를 반환한다(2026-11-26 런은 캡션까지 만들고 전송만 실패했다).
# FICC_PYTHON 환경변수로 재정의할 수 있고, 없으면 흔한 설치 경로를 탐색한 뒤 PATH 로 폴백한다.
$PythonExe = $env:FICC_PYTHON
if (-not $PythonExe) {
    $cands = @(
        (Join-Path $env:LOCALAPPDATA "Programs\Python\Python311\python.exe"),
        (Join-Path $env:LOCALAPPDATA "Programs\Python\Python312\python.exe"),
        (Join-Path $env:LOCALAPPDATA "Programs\Python\Python313\python.exe")
    )
    $PythonExe = $cands | Where-Object { Test-Path $_ } | Select-Object -First 1
}
if (-not $PythonExe) { $PythonExe = "python" }

# --- 대상 날짜 결정 (따라잡기 로직) --------------------------------------------
# PC가 19시에 꺼져 있으면 이 작업은 StartWhenAvailable로 "다음에 켤 때" 뒤늦게 실행된다.
# 그때 Get-Date를 그대로 쓰면 토요일 아침엔 "주말-종료", 다음날 오전엔 "아직 장중"으로
# 실패해서 놓친 날 요약이 영영 안 만들어졌다(2026-08 로그 실측).
# → 항상 "마감 기사가 이미 나온 가장 최근 영업일"을 대상으로 잡는다.
$CloseReadyHour = 16   # 15:30 마감 + 마감기사 게재 여유
$CloseReadyMinute = 30

function Get-LastBusinessDay([datetime]$from) {
    $d = $from.Date
    while ($d.DayOfWeek -eq [DayOfWeek]::Saturday -or $d.DayOfWeek -eq [DayOfWeek]::Sunday) {
        $d = $d.AddDays(-1)
    }
    return $d
}

if ($TargetDate -ne "") {
    $Date = [datetime]::ParseExact($TargetDate, "yyyy-MM-dd", $null)
} else {
    $now = Get-Date
    $ready = $now.Date.AddHours($CloseReadyHour).AddMinutes($CloseReadyMinute)
    # 마감기사 나오기 전이면 오늘 종가는 아직 없다 → 하루 뒤로 물린 뒤 영업일로 스냅
    if ($now -lt $ready) { $anchor = $now.Date.AddDays(-1) } else { $anchor = $now.Date }
    $Date = Get-LastBusinessDay $anchor
}

$Ymd = $Date.ToString("yyyyMMdd")
$DateStr = $Date.ToString("yyyy-MM-dd")
$DowKo = @("일","월","화","수","목","금","토")[[int]$Date.DayOfWeek]
$DateLabel = $Date.ToString("yyyy.MM.dd") + " ($DowKo)"

# 출력은 반드시 ~/.claude 밖에 둔다 — Claude Code가 자기 설정 디렉터리 쓰기를 보호하기 때문에
# 헤드리스 세션은 .claude 안에 파일을 만들지 못한다 (2026-07-23 실측).
# FICC_OUT_ROOT 환경변수로 재정의할 수 있다.
$OutRoot = if ($env:FICC_OUT_ROOT) { $env:FICC_OUT_ROOT } else { Join-Path $env:USERPROFILE "ficc" }
$CaptionDir = Join-Path $OutRoot "captions"
$Caption = Join-Path $CaptionDir "$Ymd.txt"
$LogDir = Join-Path $OutRoot "logs"
foreach ($d in @($CaptionDir, $LogDir)) {
    if (-not (Test-Path $d)) { New-Item -ItemType Directory -Force -Path $d | Out-Null }
}
$Log = Join-Path $LogDir "$Ymd.log"

# 주의: Write-Output을 쓰면 함수 반환값에 섞여 exit code 판정이 깨진다. Write-Host를 쓸 것.
function Write-Log([string]$msg) {
    $line = "[" + (Get-Date -Format "yyyy-MM-dd HH:mm:ss") + "] $msg"
    Write-Host $line
    Add-Content -Path $Log -Value $line -Encoding utf8
}

function Send-File([string]$path) {
    Write-Log "sending: $path"
    $o = & $PythonExe $SendScript $path 2>&1
    $code = $LASTEXITCODE
    $o | ForEach-Object {
        Write-Host $_
        Add-Content -Path $Log -Value $_ -Encoding utf8
    }
    return $code
}

function Send-Text([string]$text) {
    $tmp = Join-Path $env:TEMP "ficc_notice_$Ymd.txt"
    Set-Content -Path $tmp -Value $text -Encoding utf8
    Send-File $tmp | Out-Null
}

Write-Log "=== FICC 자동 실행 시작 (대상일 $DateStr, 실행시각 $(Get-Date -Format 'yyyy-MM-dd HH:mm')) ==="

# -TargetDate로 주말을 직접 지정한 경우만 걸린다(자동 실행은 위에서 이미 영업일로 스냅됨)
if ($Date.DayOfWeek -eq "Saturday" -or $Date.DayOfWeek -eq "Sunday") {
    Write-Log "대상일이 주말 - 종료"
    exit 0
}

# 이미 그날 파일이 있으면 재생성하지 않고 그대로 전송하지 않음(중복 방지)
if (Test-Path $Caption) {
    Write-Log "이미 $Caption 존재 - 재생성 건너뜀(중복 발송 방지). 다시 만들려면 파일을 지우고 실행."
    exit 0
}

$prompt = @"
$DateStr ($DateLabel) 국내 FICC 마감 요약 텔레그램 메시지를 만들어 파일로 저장하는 작업이다.
전송은 하지 마라 - 별도 스크립트가 보낸다.

⚠️ 대상일은 $DateStr 이다. 실행 시점의 '오늘'과 다를 수 있다(PC가 꺼져 있어 늦게 실행되는 경우).
   '오늘'이 아니라 반드시 **$DateStr 기준**으로 마감 데이터와 기사를 수집한다.

1) 먼저 아래 두 파일을 Read로 읽고 그 지침을 그대로 따른다:
   - $SkillRoot\SKILL.md  (2단계 데이터 수집, 3단계 리서치, 4단계 섹션 작성)
   - $SkillRoot\references\content-style.md  (문체 + '텔레그램 메시지 포맷' 절)
2) $SkillRoot\state\last_close.json 을 Read로 읽어 직전 영업일 종가를 파악하고 전일대비 계산에 쓴다.
3) WebSearch/WebFetch로 $DateStr 자 채권마감·환율마감·증시마감 기사에서 데이터를 수집한다.
   차단 소스(시도 금지): einfomax.co.kr, yna.co.kr, finance.naver.com, www.smbs.biz, kofiabond.or.kr, data.krx.co.kr
   IRS는 https://www.kmbco.com/ (근사치). CRS는 되면 넣고 안 되면 '확인 불가'로.
4) 7개 섹션(표지·오늘의 숫자·채권·금리파생·환율·증시·마무리) HTML 메시지를 완성해
   **반드시 Write 도구로 정확히 이 경로에 저장**한다: $Caption
   (이 경로는 .claude 밖이라 쓰기가 허용된다. 다른 경로에 저장하지 마라.)
   - parse_mode=HTML 기준. 섹션 헤더는 이모지 + <b></b>. 증감은 양수 🔺 음수 🔻(부호 기준).
   - 마이너스는 하이픈 '-' 사용. <b> 외의 <,>,& 는 이스케이프.
   - 맨 끝에 출처 블록 + '투자 권유가 아닌 정보 제공 목적입니다.'
5) $DateStr 이 공휴일 휴장이라 마감 기사가 아예 없으면 파일을 만들지 말고 마지막에 HOLIDAY 라고만 답해라.
6) 데이터를 끝내 못 모으면 파일을 만들지 말고 마지막에 FAILED 라고만 답해라.
7) 정상 저장했으면 마지막에 SAVED 라고만 답해라.
"@

Write-Log "claude 헤드리스 실행 중..."
$claudeOut = ""
# 작업 디렉터리를 스킬 루트로 두고 상대경로에 쓰게 한다.
# 권한 모드는 파일 편집만 자동 승인하는 acceptEdits (셸 실행은 allowedTools에서 이미 제외).
Push-Location $SkillRoot
try {
    $claudeOut = & claude -p $prompt --allowedTools "WebSearch,WebFetch,Read,Write" --permission-mode acceptEdits --output-format text 2>&1 | Out-String
} catch {
    $claudeOut = "claude 실행 예외: $_"
} finally {
    Pop-Location
}
Add-Content -Path $Log -Value "--- claude output ---" -Encoding utf8
Add-Content -Path $Log -Value $claudeOut -Encoding utf8

$hasFile = (Test-Path $Caption) -and ((Get-Item $Caption).Length -gt 200)

if ($hasFile) {
    Write-Log "메시지 파일 생성 확인 - 전송 시작"
    $code = Send-File $Caption
    if ($code -eq 0) { Write-Log "전송 성공" } else { Write-Log "전송 실패(exit=$code)" }
    exit 0
}

if ($claudeOut -match "HOLIDAY") {
    Write-Log "휴장 판정 - 전송 없이 종료"
    exit 0
}

# 여기까지 왔으면 실패 - 침묵하지 않고 반드시 알린다
Write-Log "수집/작성 실패 - 실패 알림 전송"
Send-Text "⚠️ $DateLabel FICC 마감 요약 자동수집 실패 — 데이터 확보되는 대로 다시 정리해 보낼게. (로그: $Log)"
exit 1
