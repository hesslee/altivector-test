# altivector-test 실행기 (Windows PowerShell)
#   Linux / Git Bash 에서는 같은 기능의 avtest.sh 를 사용한다.
#
# 사용법: .\avtest.cmd <명령> [인자]        (또는  powershell -ExecutionPolicy Bypass -File .\avtest.ps1 <명령> [인자])
#
#   config                 현재 설정과 각 장비의 Docker 상태 확인
#   pull                   altivector 서버 이미지 내려받기
#   build                  테스트용(벤치) 이미지 빌드
#   up                     컨테이너 기동 (db, repl -> 서버 장비 / bench -> 클라이언트 장비)
#   test all               전체 테스트 + 종합 결과표
#   test search            지표 1,2  검색 응답 속도 / Recall@10
#   test streaming         지표 3    스트리밍 검색 처리량
#   test repl-sync         지표 4    Failover 후 정합성
#   test repl-lag          지표 5    복제 지연 시간
#   report                 종합 결과표 생성 + 결과를 .\results 로 복사
#   collect                결과(원천자료 포함)를 .\results 로 복사
#   status                 컨테이너 상태
#   logs <db|repl|bench>   컨테이너 로그
#   shell <db|repl|bench>  컨테이너 안으로 들어가기
#   sql <db|repl1|repl2>   isql 접속 (db: 벤치마크 DB, repl1: 마스터, repl2: 대기)
#   down                   컨테이너 종료 (데이터/결과 유지)
#   clean [--all]          컨테이너 + DB 데이터 + 결과 볼륨 삭제 (--all: 내려받은 데이터셋도 삭제)
#   extract-package        서버 이미지에서 Altibase 패키지(tar.gz)를 꺼내 .\dist 에 저장 (수동 설치용)

$ErrorActionPreference = 'Continue'
try { [Console]::OutputEncoding = [System.Text.Encoding]::UTF8 } catch {}
$Root = Split-Path -Parent $MyInvocation.MyCommand.Path
Set-Location $Root
$Conf = 'config/test.env'
$Cfg = @{}

function Die([string]$msg) { Write-Host "오류: $msg" -ForegroundColor Red; exit 1 }
function Say([string]$msg) { Write-Host ''; Write-Host "==> $msg" -ForegroundColor Cyan }

function Show-Usage {
    Get-Content -Encoding UTF8 $MyInvocation.ScriptName | Select-Object -Skip 1 -First 23 |
        ForEach-Object { $_ -replace '^# ?', '' }
}

function Read-Config {
    if (-not (Test-Path $Conf)) {
        Die "$Conf 파일이 없습니다. 먼저 실행하세요:  Copy-Item config\test.env.example config\test.env"
    }
    foreach ($line in (Get-Content -Encoding UTF8 $Conf)) {
        $t = $line.Trim()
        if ($t -eq '' -or $t.StartsWith('#')) { continue }
        $i = $t.IndexOf('=')
        if ($i -lt 1) { continue }
        $k = $t.Substring(0, $i)
        if ($k -notmatch '^[A-Za-z0-9_]+$') { continue }
        $script:Cfg[$k] = $t.Substring($i + 1)
    }
    foreach ($d in @(@('SERVER_DOCKER_HOST', ''), @('CLIENT_DOCKER_HOST', ''), @('NETWORK_MODE', 'bridge'),
                     @('ALTIVECTOR_IMAGE', 'hesslee/altivector:latest'), @('ALTIBASE_PORT', '21121'),
                     @('ALTIBASE_HOST', ''), @('REPEAT', '10'), @('VDBBENCH_REPO', ''), @('VDBBENCH_REF', ''),
                     @('LOCAL_ROLE', 'all'))) {
        if (-not $script:Cfg.ContainsKey($d[0]) -or $script:Cfg[$d[0]] -eq '') { $script:Cfg[$d[0]] = $d[1] }
    }
    if ($script:Cfg['NETWORK_MODE'] -notin @('bridge', 'host')) {
        Die "NETWORK_MODE 는 bridge 또는 host 여야 합니다 (현재: $($script:Cfg['NETWORK_MODE']))"
    }
    if ($script:Cfg['LOCAL_ROLE'] -notin @('all', 'server', 'client')) {
        Die "LOCAL_ROLE 은 all, server, client 중 하나여야 합니다 (현재: $($script:Cfg['LOCAL_ROLE']))"
    }
    $script:Files = @('--env-file', $Conf, '-f', 'docker/compose.yaml', '-f', "docker/net-$($script:Cfg['NETWORK_MODE']).yaml")
}

# 지정한 장비(서버/클라이언트)의 Docker 를 대상으로 docker 실행
function Invoke-DockerOn([string]$dockerHost, [object[]]$dockerArgs) {
    $old = $env:DOCKER_HOST
    try {
        if ($dockerHost -ne '') { $env:DOCKER_HOST = $dockerHost }
        & docker @dockerArgs
    } finally {
        if ($null -eq $old) { Remove-Item Env:DOCKER_HOST -ErrorAction SilentlyContinue } else { $env:DOCKER_HOST = $old }
    }
}
function Dsrv { Invoke-DockerOn $Cfg['SERVER_DOCKER_HOST'] $args }
function Dcli { Invoke-DockerOn $Cfg['CLIENT_DOCKER_HOST'] $args }
function Csrv { Invoke-DockerOn $Cfg['SERVER_DOCKER_HOST'] (@('compose') + $Files + $args) }
function Ccli { Invoke-DockerOn $Cfg['CLIENT_DOCKER_HOST'] (@('compose') + $Files + $args) }
function Test-SameHost { return $Cfg['SERVER_DOCKER_HOST'] -eq $Cfg['CLIENT_DOCKER_HOST'] }
# LOCAL_ROLE: 이 장비에서 서버 쪽/클라이언트 쪽 컨테이너를 다루는가
function Test-HasServer { return $Cfg['LOCAL_ROLE'] -ne 'client' }
function Test-HasClient { return $Cfg['LOCAL_ROLE'] -ne 'server' }
function Assert-Server([string]$what) { if (-not (Test-HasServer)) { Die "LOCAL_ROLE=client 입니다. 이 작업($what)은 서버 장비에서 실행하세요." } }
function Assert-Client([string]$what) { if (-not (Test-HasClient)) { Die "LOCAL_ROLE=server 입니다. 이 작업($what)은 클라이언트 장비에서 실행하세요." } }
function Test-SrvContainer([string]$name) { Dsrv container inspect $name *> $null; return $LASTEXITCODE -eq 0 }
function Test-CliContainer([string]$name) { Dcli container inspect $name *> $null; return $LASTEXITCODE -eq 0 }

function Cmd-Config {
    Say "설정 ($Conf)"
    $s = $Cfg['SERVER_DOCKER_HOST']; if ($s -eq '') { $s = '(이 장비)' }
    $c = $Cfg['CLIENT_DOCKER_HOST']; if ($c -eq '') { $c = '(이 장비)' }
    Write-Host "  서버 장비 Docker       : $s"
    Write-Host "  클라이언트 장비 Docker : $c"
    Write-Host "  DB 접속 주소           : $($Cfg['ALTIBASE_HOST']):$($Cfg['ALTIBASE_PORT'])"
    Write-Host "  네트워크 방식          : $($Cfg['NETWORK_MODE'])"
    Write-Host "  서버 이미지            : $($Cfg['ALTIVECTOR_IMAGE'])"
    Write-Host "  VectorDBBench          : $($Cfg['VDBBENCH_REPO']) ($($Cfg['VDBBENCH_REF']))"
    Write-Host "  반복 횟수              : $($Cfg['REPEAT'])"
    Write-Host "  이 장비의 역할         : $($Cfg['LOCAL_ROLE'])"
    if (Test-HasServer) {
        Say '서버 장비 Docker 확인'
        Dsrv version --format '  Docker {{.Server.Version}} ({{.Server.Os}}/{{.Server.Arch}})'
        if ($LASTEXITCODE -ne 0) { Die '서버 장비의 Docker 에 접속할 수 없습니다' }
        Dsrv info --format '  CPU {{.NCPU}} 코어, 메모리 {{.MemTotal}} bytes'
    }
    if (Test-HasClient) {
        Say '클라이언트 장비 Docker 확인'
        Dcli version --format '  Docker {{.Server.Version}} ({{.Server.Os}}/{{.Server.Arch}})'
        if ($LASTEXITCODE -ne 0) { Die '클라이언트 장비의 Docker 에 접속할 수 없습니다' }
        Dcli info --format '  CPU {{.NCPU}} 코어, 메모리 {{.MemTotal}} bytes'
    }
}

function Cmd-Pull {
    if (Test-HasServer) {
        Say "서버 이미지 내려받기 (서버 장비): $($Cfg['ALTIVECTOR_IMAGE'])"
        Dsrv pull $Cfg['ALTIVECTOR_IMAGE']
        if ($LASTEXITCODE -ne 0) { Die '이미지를 내려받지 못했습니다' }
    }
    if ((Test-HasClient) -and ((-not (Test-SameHost)) -or (-not (Test-HasServer)))) {
        Say "서버 이미지 내려받기 (클라이언트 장비): $($Cfg['ALTIVECTOR_IMAGE'])"
        Dcli pull $Cfg['ALTIVECTOR_IMAGE']
        if ($LASTEXITCODE -ne 0) { Die '이미지를 내려받지 못했습니다' }
    }
}

function Cmd-Build {
    if (Test-HasServer) {
        Say '벤치 이미지 빌드 (서버 장비)'
        Csrv build repl
        if ($LASTEXITCODE -ne 0) { Die '빌드 실패' }
    }
    if ((Test-HasClient) -and ((-not (Test-SameHost)) -or (-not (Test-HasServer)))) {
        Say '벤치 이미지 빌드 (클라이언트 장비)'
        Ccli build bench
        if ($LASTEXITCODE -ne 0) { Die '빌드 실패' }
    }
}

function Up-Db {
    if (-not (Test-HasServer)) {
        Write-Host '(LOCAL_ROLE=client: DB 컨테이너는 서버 장비에서 이미 기동되어 있어야 합니다)'
        return
    }
    Say 'DB 컨테이너 기동 (서버 장비, 준비될 때까지 대기)'
    Csrv up -d --wait db
    if ($LASTEXITCODE -ne 0) { Die 'avt-db 기동 실패  (.\avtest.cmd logs db 로 확인)' }
}
function Up-Repl {
    Assert-Server '이중화 테스트'
    Say '이중화 컨테이너 기동 (서버 장비, 인스턴스 2개 준비될 때까지 대기)'
    Csrv up -d --wait repl
    if ($LASTEXITCODE -ne 0) { Die 'avt-repl 기동 실패  (.\avtest.cmd logs repl 로 확인)' }
}
function Up-Bench {
    Assert-Client '검색/스트리밍 테스트, 결과표 생성'
    Say '벤치 컨테이너 기동 (클라이언트 장비)'
    Ccli up -d bench
    if ($LASTEXITCODE -ne 0) { Die 'avt-bench 기동 실패' }
}

function Cmd-Status {
    if (Test-HasServer) { Say '서버 장비'; Csrv ps -a db repl }
    if (Test-HasClient) { Say '클라이언트 장비'; Ccli ps -a bench }
}

function Cmd-Up {
    if (Test-HasServer) { Up-Db; Up-Repl }
    if (Test-HasClient) { Up-Bench }
    Cmd-Status
}

$script:TestOk = $false
function Run-Test([string]$name) {
    $script:TestOk = $false
    switch ($name) {
        { $_ -in @('search', 'streaming') } {
            Up-Db; Up-Bench
            Say 'DB 접속 확인'
            Dcli exec avt-bench avt check 120
            if ($LASTEXITCODE -ne 0) {
                Die "클라이언트 컨테이너에서 DB($($Cfg['ALTIBASE_HOST']):$($Cfg['ALTIBASE_PORT']))에 접속할 수 없습니다"
            }
            Dcli exec avt-bench avt run $name
            $script:TestOk = ($LASTEXITCODE -eq 0)
        }
        { $_ -in @('repl-lag', 'repl-sync') } {
            Up-Repl
            Dsrv exec avt-repl avt run $name
            $script:TestOk = ($LASTEXITCODE -eq 0)
        }
        default { Die "알 수 없는 테스트: $name  (all|search|streaming|repl-sync|repl-lag)" }
    }
}

function Get-ServerResults {
    if (-not (Test-HasServer)) { return }
    if (-not (Test-SrvContainer 'avt-repl')) { return }
    New-Item -ItemType Directory -Force results | Out-Null
    Dsrv cp 'avt-repl:/results/.' 'results/' *> $null
}
function Get-ClientResults {
    if (-not (Test-HasClient)) { return }
    if (-not (Test-CliContainer 'avt-bench')) { return }
    New-Item -ItemType Directory -Force results | Out-Null
    Dcli cp 'avt-bench:/results/.' 'results/' *> $null
}

function Cmd-Collect {
    Say '결과를 .\results 로 복사'
    Get-ServerResults
    Get-ClientResults
    Write-Host "  $Root\results"
}

function Cmd-Report {
    Up-Bench
    if ((-not (Test-SameHost)) -or (-not (Test-HasServer))) {
        Say '이중화 테스트 결과(.\results\repl_*)를 벤치 컨테이너로 전달'
        Get-ServerResults
        foreach ($d in @('repl_lag', 'repl_sync', 'env')) {
            if (Test-Path "results/$d") { Dcli cp "results/$d" 'avt-bench:/results/' *> $null }
        }
    }
    Say '종합 결과표 생성'
    Dcli exec avt-bench avt report
    if ($LASTEXITCODE -ne 0) { Die '결과표 생성 실패' }
    Cmd-Collect
    Write-Host ''
    Write-Host "종합 결과표: $Root\results\REPORT.md  (웹 브라우저용: results\REPORT.html)"
}

function Cmd-Test([string]$what) {
    if (-not $what) { Die '테스트 이름이 필요합니다: all|search|streaming|repl-sync|repl-lag' }
    if ($what -eq 'all') {
        if ($Cfg['LOCAL_ROLE'] -ne 'all') { Die 'test all 은 LOCAL_ROLE=all 일 때만 쓸 수 있습니다. 장비별로 개별 테스트를 실행하세요.' }
        $failed = @()
        foreach ($t in @('search', 'streaming', 'repl-lag', 'repl-sync')) {
            Run-Test $t
            if (-not $script:TestOk) { $failed += $t }
        }
        Cmd-Report
        if ($failed.Count -gt 0) {
            Write-Host ''
            Write-Host "완료되지 않았거나 실패한 테스트: $($failed -join ' ')" -ForegroundColor Yellow
            exit 1
        }
        return
    }
    Run-Test $what
    Write-Host ''
    Write-Host '종합 결과표를 갱신하려면:  .\avtest.cmd report'
    if (-not $script:TestOk) { exit 1 }
}

function Cmd-Logs([string]$svc) {
    switch ($svc) {
        'db'    { Csrv logs --tail 200 db }
        'repl'  { Csrv logs --tail 200 repl }
        'bench' { Ccli logs --tail 200 bench }
        default { Die 'logs <db|repl|bench>' }
    }
}

function Cmd-Shell([string]$svc) {
    switch ($svc) {
        'db'    { Dsrv exec -it avt-db bash }
        'repl'  { Dsrv exec -it avt-repl bash }
        'bench' { Dcli exec -it avt-bench bash }
        default { Die 'shell <db|repl|bench>' }
    }
}

function Cmd-Sql([string]$target) {
    switch ($target) {
        'db'    { Dsrv exec -it avt-db isql -s 127.0.0.1 -port $Cfg['ALTIBASE_PORT'] -u sys -p MANAGER }
        'repl1' { Dsrv exec -it avt-repl isql -s 127.0.0.1 -port 21121 -u sys -p MANAGER }
        'repl2' { Dsrv exec -it avt-repl isql -s 127.0.0.1 -port 21122 -u sys -p MANAGER }
        default { Die 'sql <db|repl1|repl2>' }
    }
}

function Cmd-Down {
    Say '컨테이너 종료 (데이터와 결과는 유지)'
    if (Test-HasClient) { Ccli stop bench *> $null; Ccli rm -f bench *> $null }
    if (Test-HasServer) { Csrv stop db repl *> $null; Csrv rm -f db repl *> $null }
}

function Cmd-Clean([string]$opt) {
    Cmd-Down
    Say '볼륨 삭제'
    $vols = @('avtest_avt_db_data', 'avtest_avt_db_logs', 'avtest_avt_results')
    if ($opt -eq '--all') { $vols += 'avtest_avt_dataset' }
    foreach ($v in $vols) {
        if (Test-HasServer) {
            Dsrv volume rm $v *> $null
            if ($LASTEXITCODE -eq 0) { Write-Host "  (서버) $v 삭제" }
        }
        if (Test-HasClient) {
            Dcli volume rm $v *> $null
            if ($LASTEXITCODE -eq 0) { Write-Host "  (클라이언트) $v 삭제" }
        }
    }
    Write-Host '이 장비의 .\results 폴더는 지우지 않았습니다.'
}

function Cmd-Extract {
    $out = 'dist/altivector-linux-x86_64.tar.gz'
    New-Item -ItemType Directory -Force dist | Out-Null
    Say "서버 이미지에서 Altibase 패키지 추출: $($Cfg['ALTIVECTOR_IMAGE'])"
    Dcli rm -f avt-extract *> $null
    $script = 'set -e; mkdir -p /tmp/pkg/altivector/openssl-1.0.2l; ' +
        'cp -a /altibase/altibase_home /tmp/pkg/altivector/altibase_home; ' +
        'cp -a /opt/deps/openssl-1.0.2l-install/lib /tmp/pkg/altivector/openssl-1.0.2l/lib; ' +
        'cd /tmp/pkg/altivector/altibase_home; rm -rf dbs/* logs/* trc/* arch_logs/* conf/altibase.properties; ' +
        'cd /tmp/pkg; tar czf /tmp/altivector-linux-x86_64.tar.gz altivector; ls -l /tmp/altivector-linux-x86_64.tar.gz'
    Dcli run --name avt-extract --entrypoint bash $Cfg['ALTIVECTOR_IMAGE'] -c $script
    if ($LASTEXITCODE -ne 0) { Die '추출 실패' }
    Dcli cp 'avt-extract:/tmp/altivector-linux-x86_64.tar.gz' $out
    if ($LASTEXITCODE -ne 0) { Die '복사 실패' }
    Dcli rm -f avt-extract *> $null
    Write-Host "패키지: $Root\$($out -replace '/', '\')"
}

$cmd = if ($args.Count -gt 0) { $args[0] } else { 'help' }
$rest = @(); if ($args.Count -gt 1) { $rest = $args[1..($args.Count - 1)] }
$arg1 = if ($rest.Count -gt 0) { [string]$rest[0] } else { '' }

if ($cmd -in @('help', '-h', '--help')) { Show-Usage; exit 0 }
if (-not (Get-Command docker -ErrorAction SilentlyContinue)) { Die 'docker 명령을 찾을 수 없습니다. Docker Desktop 을 먼저 설치하세요.' }
Read-Config
switch ($cmd) {
    'config'          { Cmd-Config }
    'pull'            { Cmd-Pull }
    'build'           { Cmd-Build }
    'up'              { Cmd-Up }
    'test'            { Cmd-Test $arg1 }
    'report'          { Cmd-Report }
    'collect'         { Cmd-Collect }
    'status'          { Cmd-Status }
    'logs'            { Cmd-Logs $arg1 }
    'shell'           { Cmd-Shell $arg1 }
    'sql'             { Cmd-Sql $arg1 }
    'down'            { Cmd-Down }
    'clean'           { Cmd-Clean $arg1 }
    'extract-package' { Cmd-Extract }
    default           { Show-Usage; exit 2 }
}
