# altivector-test 실행기 (Windows PowerShell)
#   Linux / Git Bash 에서는 같은 기능의 avtest.sh 를 사용한다.
#
# 사용법: .\avtest.cmd <명령> [인자]        (또는  powershell -ExecutionPolicy Bypass -File .\avtest.ps1 <명령> [인자])
#
#   doctor                 사전 점검: Docker/Compose 버전, git, 장비 사양 등 준비 사항 확인
#   config                 현재 설정과 각 장비의 Docker 상태 확인
#   pull                   altivector 서버 이미지 내려받기
#   build                  테스트용(벤치) 이미지 빌드
#   up                     컨테이너 기동 (db, repl1 -> 서버 장비 / repl2 -> 서버 또는 대기 서버 장비 / bench -> 클라이언트 장비)
#   test all               전체 테스트 + 종합 결과표
#   test search            지표 1,2  검색 응답 속도 / Recall@10
#   test streaming         지표 3    스트리밍 검색 처리량
#   test repl-sync         지표 4    Failover 후 정합성
#   test repl-lag          지표 5    복제 지연 시간
#   report                 종합 결과표 생성 + 결과를 .\results 로 복사
#   collect                결과(원천자료 포함)를 .\results 로 복사
#   status                 컨테이너 상태
#   logs <db|repl1|repl2|bench>   컨테이너 로그 (repl1: 이중화 마스터 노드, repl2: 대기 노드)
#   shell <db|repl1|repl2|bench>  컨테이너 안으로 들어가기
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
    Get-Content -Encoding UTF8 $MyInvocation.ScriptName | Select-Object -Skip 1 -First 24 |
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
                     @('LOCAL_ROLE', 'all'), @('STANDBY_DOCKER_HOST', ''), @('REPL_MASTER_ADDR', ''), @('REPL_STANDBY_ADDR', ''),
                     @('REPL_MASTER_PORT', '21131'), @('REPL_MASTER_REPL_PORT', '31131'),
                     @('REPL_STANDBY_PORT', '21132'), @('REPL_STANDBY_REPL_PORT', '31132'))) {
        if (-not $script:Cfg.ContainsKey($d[0]) -or $script:Cfg[$d[0]] -eq '') { $script:Cfg[$d[0]] = $d[1] }
    }
    if ($script:Cfg['NETWORK_MODE'] -notin @('bridge', 'host')) {
        Die "NETWORK_MODE 는 bridge 또는 host 여야 합니다 (현재: $($script:Cfg['NETWORK_MODE']))"
    }
    if ($script:Cfg['LOCAL_ROLE'] -notin @('all', 'server', 'standby', 'client')) {
        Die "LOCAL_ROLE 은 all, server, standby, client 중 하나여야 합니다 (현재: $($script:Cfg['LOCAL_ROLE']))"
    }
    $script:Files = @('--env-file', $Conf, '-f', 'docker/compose.yaml', '-f', "docker/net-$($script:Cfg['NETWORK_MODE']).yaml")
    # 이중화 노드를 서버 2대에 나눠 띄우는가 (REPL_STANDBY_ADDR 가 있으면 2대)
    if (Test-TwoServers) {
        if ($script:Cfg['REPL_MASTER_ADDR'] -eq '') { Die 'REPL_STANDBY_ADDR 를 설정했으면 REPL_MASTER_ADDR (마스터 서버의 IP)도 설정해야 합니다.' }
        $script:Files += @('-f', "docker/repl-two-$($script:Cfg['NETWORK_MODE']).yaml")
    } else {
        if ($script:Cfg['LOCAL_ROLE'] -eq 'standby') { Die 'LOCAL_ROLE=standby 는 이중화 노드를 서버 2대에 나눌 때만 씁니다. REPL_MASTER_ADDR, REPL_STANDBY_ADDR 를 설정하세요.' }
        $script:Cfg['STANDBY_DOCKER_HOST'] = $script:Cfg['SERVER_DOCKER_HOST']
    }
}
function Test-TwoServers { return ([string]$script:Cfg['REPL_STANDBY_ADDR']) -ne '' }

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
# 대기 서버 장비(이중화 대기 노드 avt-repl2 를 띄우는 곳). 서버가 1대면 서버 장비와 같다.
function Dstb { Invoke-DockerOn $Cfg['STANDBY_DOCKER_HOST'] $args }
function Csrv { Invoke-DockerOn $Cfg['SERVER_DOCKER_HOST'] (@('compose') + $Files + $args) }
function Ccli { Invoke-DockerOn $Cfg['CLIENT_DOCKER_HOST'] (@('compose') + $Files + $args) }
function Cstb { Invoke-DockerOn $Cfg['STANDBY_DOCKER_HOST'] (@('compose') + $Files + $args) }
function Test-SameHost { return $Cfg['SERVER_DOCKER_HOST'] -eq $Cfg['CLIENT_DOCKER_HOST'] }
# LOCAL_ROLE: 이 장비에서 서버 쪽/대기 서버 쪽/클라이언트 쪽 컨테이너를 다루는가
function Test-HasServer { return $Cfg['LOCAL_ROLE'] -in @('all', 'server') }
function Test-HasClient { return $Cfg['LOCAL_ROLE'] -in @('all', 'client') }
function Test-HasStandby { if (Test-TwoServers) { return $Cfg['LOCAL_ROLE'] -in @('all', 'standby') } else { return (Test-HasServer) } }
# 대기 노드가 서버 장비와 다른 Docker 에 있는가
function Test-StandbyElsewhere { return (Test-TwoServers) -and ((-not (Test-HasServer)) -or ($Cfg['STANDBY_DOCKER_HOST'] -ne $Cfg['SERVER_DOCKER_HOST'])) }
function Assert-Server([string]$what) { if (-not (Test-HasServer)) { Die "LOCAL_ROLE=$($Cfg['LOCAL_ROLE']) 입니다. 이 작업($what)은 서버 장비에서 실행하세요." } }
function Assert-Client([string]$what) { if (-not (Test-HasClient)) { Die "LOCAL_ROLE=$($Cfg['LOCAL_ROLE']) 입니다. 이 작업($what)은 클라이언트 장비에서 실행하세요." } }
function Test-SrvContainer([string]$name) { Dsrv container inspect $name *> $null; return $LASTEXITCODE -eq 0 }
function Test-CliContainer([string]$name) { Dcli container inspect $name *> $null; return $LASTEXITCODE -eq 0 }

function Cmd-Config {
    Say "설정 ($Conf)"
    $s = $Cfg['SERVER_DOCKER_HOST']; if ($s -eq '') { $s = '(이 장비)' }
    $c = $Cfg['CLIENT_DOCKER_HOST']; if ($c -eq '') { $c = '(이 장비)' }
    Write-Host "  서버 장비 Docker       : $s"
    Write-Host "  클라이언트 장비 Docker : $c"
    if (Test-TwoServers) {
        $b = $Cfg['STANDBY_DOCKER_HOST']; if ($b -eq '') { $b = '(이 장비)' }
        Write-Host "  이중화 노드 배치       : 서버 2대 (마스터 $($Cfg['REPL_MASTER_ADDR']):$($Cfg['REPL_MASTER_PORT']), 대기 $($Cfg['REPL_STANDBY_ADDR']):$($Cfg['REPL_STANDBY_PORT']))"
        Write-Host "  대기 서버 장비 Docker  : $b"
    } else {
        Write-Host '  이중화 노드 배치       : 서버 1대 (서버 장비에 컨테이너 2개: avt-repl1, avt-repl2)'
    }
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
    if ((Test-HasStandby) -and (Test-StandbyElsewhere)) {
        Say '대기 서버 장비 Docker 확인'
        Dstb version --format '  Docker {{.Server.Version}} ({{.Server.Os}}/{{.Server.Arch}})'
        if ($LASTEXITCODE -ne 0) { Die '대기 서버 장비의 Docker 에 접속할 수 없습니다' }
        Dstb info --format '  CPU {{.NCPU}} 코어, 메모리 {{.MemTotal}} bytes'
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
    if ((Test-HasStandby) -and (Test-StandbyElsewhere)) {
        Say "서버 이미지 내려받기 (대기 서버 장비): $($Cfg['ALTIVECTOR_IMAGE'])"
        Dstb pull $Cfg['ALTIVECTOR_IMAGE']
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
        Csrv build repl1
        if ($LASTEXITCODE -ne 0) { Die '빌드 실패' }
    }
    if ((Test-HasStandby) -and (Test-StandbyElsewhere)) {
        Say '벤치 이미지 빌드 (대기 서버 장비)'
        Cstb build repl2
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
# 대기 노드를 다른 장비로 옮긴 뒤(REPL_STANDBY_ADDR 를 새로 적은 뒤) 서버 장비에 남은 예전 avt-repl2 를 지운다
function Remove-StaleRepl2 {
    if ((Test-HasServer) -and (Test-StandbyElsewhere)) { Dsrv rm -f avt-repl2 *> $null }
}

function Up-Standby {
    if (-not (Test-HasStandby)) {
        Write-Host "(LOCAL_ROLE=$($Cfg['LOCAL_ROLE']): 대기 노드 컨테이너(avt-repl2)는 대기 서버 장비에서 이미 기동되어 있어야 합니다)"
        return
    }
    Remove-StaleRepl2
    if (Test-StandbyElsewhere) { Say '이중화 대기 노드 기동 (대기 서버 장비, 준비될 때까지 대기)' }
    else { Say '이중화 대기 노드 기동 (서버 장비, 준비될 때까지 대기)' }
    Cstb up -d --wait repl2
    if ($LASTEXITCODE -ne 0) { Die 'avt-repl2 기동 실패  (.\avtest.cmd logs repl2 로 확인)' }
}
function Up-Repl {
    Assert-Server '이중화 테스트'
    Up-Standby
    Say '이중화 마스터 노드 기동 (서버 장비, 준비될 때까지 대기)'
    Csrv up -d --wait repl1
    if ($LASTEXITCODE -ne 0) { Die 'avt-repl1 기동 실패  (.\avtest.cmd logs repl1 로 확인)' }
}
function Up-Bench {
    Assert-Client '검색/스트리밍 테스트, 결과표 생성'
    Say '벤치 컨테이너 기동 (클라이언트 장비)'
    Ccli up -d bench
    if ($LASTEXITCODE -ne 0) { Die 'avt-bench 기동 실패' }
}

function Cmd-Status {
    if (Test-HasServer) {
        Say '서버 장비'
        if ((Test-StandbyElsewhere) -or (-not (Test-HasStandby))) { Csrv ps -a db repl1 } else { Csrv ps -a db repl1 repl2 }
    }
    if ((Test-HasStandby) -and (Test-StandbyElsewhere)) { Say '대기 서버 장비'; Cstb ps -a repl2 }
    if (Test-HasClient) { Say '클라이언트 장비'; Ccli ps -a bench }
}

function Cmd-Up {
    if (Test-HasServer) { Up-Db; Up-Repl } elseif (Test-HasStandby) { Up-Standby }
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
            Dsrv exec avt-repl1 avt run $name
            $script:TestOk = ($LASTEXITCODE -eq 0)
        }
        default { Die "알 수 없는 테스트: $name  (all|search|streaming|repl-sync|repl-lag)" }
    }
}

function Get-ServerResults {
    if (-not (Test-HasServer)) { return }
    if (-not (Test-SrvContainer 'avt-repl1')) { return }
    New-Item -ItemType Directory -Force results | Out-Null
    Dsrv cp 'avt-repl1:/results/.' 'results/' *> $null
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
        'repl1' { Csrv logs --tail 200 repl1 }
        'repl2' { Cstb logs --tail 200 repl2 }
        'bench' { Ccli logs --tail 200 bench }
        default { Die 'logs <db|repl1|repl2|bench>' }
    }
}

# 터미널에서 실행하면 -it, 입력을 파이프로 넘기면 -i
function Get-TtyOpt { if ([Console]::IsInputRedirected) { '-i' } else { '-it' } }

function Cmd-Shell([string]$svc) {
    switch ($svc) {
        'db'    { Dsrv exec (Get-TtyOpt) avt-db bash }
        'repl1' { Dsrv exec (Get-TtyOpt) avt-repl1 bash }
        'repl2' { Dstb exec (Get-TtyOpt) avt-repl2 bash }
        'bench' { Dcli exec (Get-TtyOpt) avt-bench bash }
        default { Die 'shell <db|repl1|repl2|bench>' }
    }
}

function Cmd-Sql([string]$target) {
    switch ($target) {
        'db'    { Dsrv exec (Get-TtyOpt) avt-db isql -s 127.0.0.1 -port $Cfg['ALTIBASE_PORT'] -u sys -p MANAGER }
        'repl1' { Dsrv exec (Get-TtyOpt) avt-repl1 isql -s 127.0.0.1 -port $Cfg['REPL_MASTER_PORT'] -u sys -p MANAGER }
        'repl2' { Dstb exec (Get-TtyOpt) avt-repl2 isql -s 127.0.0.1 -port $Cfg['REPL_STANDBY_PORT'] -u sys -p MANAGER }
        default { Die 'sql <db|repl1|repl2>' }
    }
}

function Cmd-Down {
    Say '컨테이너 종료 (데이터와 결과는 유지)'
    if (Test-HasClient) { Ccli stop bench *> $null; Ccli rm -f bench *> $null }
    if (Test-HasServer) { Csrv stop db repl1 *> $null; Csrv rm -f db repl1 *> $null }
    if (Test-HasStandby) { Cstb stop repl2 *> $null; Cstb rm -f repl2 *> $null }
    # 이전 버전의 이중화 컨테이너(avt-repl)가 남아 있으면 함께 지운다
    if (Test-HasServer) { Dsrv rm -f avt-repl *> $null }
    Remove-StaleRepl2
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
    # OpenSSL 1.0.2 라이브러리는 개발용 이미지(altivector:dev)에만 있다. 있을 때만 함께 담는다.
    $script = 'set -e; mkdir -p /tmp/pkg/altivector; ' +
        'cp -a /altibase/altibase_home /tmp/pkg/altivector/altibase_home; ' +
        'if [ -d /opt/deps/openssl-1.0.2l-install/lib ]; then mkdir -p /tmp/pkg/altivector/openssl-1.0.2l; ' +
        'cp -a /opt/deps/openssl-1.0.2l-install/lib /tmp/pkg/altivector/openssl-1.0.2l/lib; fi; ' +
        'cd /tmp/pkg/altivector/altibase_home; rm -rf dbs/* logs/* trc/* arch_logs/* conf/altibase.properties; ' +
        'cd /tmp/pkg; tar czf /tmp/altivector-linux-x86_64.tar.gz altivector; ls -l /tmp/altivector-linux-x86_64.tar.gz'
    Dcli run --name avt-extract --entrypoint bash $Cfg['ALTIVECTOR_IMAGE'] -c $script
    if ($LASTEXITCODE -ne 0) { Die '추출 실패' }
    Dcli cp 'avt-extract:/tmp/altivector-linux-x86_64.tar.gz' $out
    if ($LASTEXITCODE -ne 0) { Die '복사 실패' }
    Dcli rm -f avt-extract *> $null
    Write-Host "패키지: $Root\$($out -replace '/', '\')"
}

# ---------------------------------------------------------------------------
# 사전 점검 (doctor)
# ---------------------------------------------------------------------------
$MinEngine = '24.0'     # Docker Engine 최소 버전
$MinCompose = '2.20'    # Docker Compose 플러그인 최소 버전
$ProbeImage = 'busybox:stable'   # 디스크/인터넷 점검에 쓰는 작은 이미지 (약 2 MB)
$script:DocFail = 0
$script:DocWarn = 0
function D-Ok([string]$m)   { Write-Host "  [정상] $m" -ForegroundColor Green }
function D-Note([string]$m) { Write-Host "  [참고] $m" }
function D-Warn([string]$m) { Write-Host "  [주의] $m" -ForegroundColor Yellow; $script:DocWarn++ }
function D-Bad([string]$m)  { Write-Host "  [실패] $m" -ForegroundColor Red; $script:DocFail++ }

# 버전 A 가 B 이상인가 (앞의 "숫자.숫자" 만 비교)
function Test-VerGe([string]$a, [string]$b) {
    $ma = [regex]::Match($a, '(\d+)\.(\d+)'); $mb = [regex]::Match($b, '(\d+)\.(\d+)')
    if (-not $ma.Success -or -not $mb.Success) { return $false }
    $a1 = [int]$ma.Groups[1].Value; $a2 = [int]$ma.Groups[2].Value
    $b1 = [int]$mb.Groups[1].Value; $b2 = [int]$mb.Groups[2].Value
    return ($a1 -gt $b1) -or (($a1 -eq $b1) -and ($a2 -ge $b2))
}

function Show-Disk([string]$what, [int]$free) {
    if ($free -ge 60) { D-Ok "$what 약 $free GB (필요: 60 GB 이상)" }
    elseif ($free -ge 20) { D-Note "$what 약 $free GB — 소규모 동작 확인만 가능합니다 (공식 측정: 60 GB 이상)." }
    else { D-Warn "$what 약 $free GB — 부족합니다 (소규모 20 GB, 공식 측정 60 GB 이상 필요)." }
}

# 컨테이너를 띄울 장비의 Docker 엔진 점검
function Test-Engine([string]$name, [string]$dockerHost) {
    $where = $dockerHost; if ($where -eq '') { $where = '(이 장비)' }
    Say "$name 의 Docker 엔진: $where"
    $v = [string](Invoke-DockerOn $dockerHost @('version', '--format', '{{.Server.Version}}') 2>$null)
    if ($LASTEXITCODE -ne 0 -or $v.Trim() -eq '') {
        D-Bad 'Docker 엔진에 접속할 수 없습니다. Docker 가 실행 중인지 확인하세요.'
        Write-Host '         (Windows) Docker Desktop 을 실행해 두었는지'
        Write-Host '         (원격) ssh 로 비밀번호 없이 접속되는지: ssh 계정@주소 docker version'
        return
    }
    $v = $v.Trim()
    if (Test-VerGe $v $MinEngine) { D-Ok "Docker Engine $v (필요: $MinEngine 이상)" }
    else { D-Bad "Docker Engine $v — $MinEngine 이상이 필요합니다. Docker 를 업그레이드하세요." }
    $info = [string](Invoke-DockerOn $dockerHost @('info', '--format', '{{.OSType}} {{.Architecture}} {{.NCPU}} {{.MemTotal}}') 2>$null)
    $f = @($info.Trim() -split '\s+')
    $os = ''; $arch = ''; $ncpu = 0; $mem = [int64]0
    if ($f.Count -ge 4) { $os = $f[0]; $arch = $f[1]; [void][int]::TryParse($f[2], [ref]$ncpu); [void][int64]::TryParse($f[3], [ref]$mem) }
    if ($os -eq 'linux') { D-Ok '컨테이너 종류: Linux' }
    else { D-Bad "컨테이너 종류: $os — Linux 컨테이너가 필요합니다 (Docker Desktop: 'Switch to Linux containers')." }
    if ($arch -in @('x86_64', 'amd64')) { D-Ok "CPU 아키텍처: $arch" }
    else { D-Bad "CPU 아키텍처: $arch — x86_64(amd64) 장비가 필요합니다 (서버 이미지가 linux/amd64 전용)." }
    $gb = [int][math]::Floor($mem / 1GB)
    if ($ncpu -ge 16) { D-Ok "CPU $ncpu 코어" } else { D-Note "CPU $ncpu 코어 — 공식 측정 조건은 16 코어입니다." }
    if ($gb -ge 60) { D-Ok "Docker 가 쓸 수 있는 메모리 약 $gb GB" }
    elseif ($gb -ge 14) { D-Note "Docker 가 쓸 수 있는 메모리 약 $gb GB — 소규모 동작 확인만 가능합니다 (공식 측정 조건: 64 GB)." }
    else { D-Warn "Docker 가 쓸 수 있는 메모리 약 $gb GB — 16 GB 이상을 권장합니다 (.wslconfig 로 조정)." }
    if ($os -ne 'linux') { return }

    # 디스크 여유 공간 / 인터넷 접속: 그 장비의 Docker 에서 작은 컨테이너를 실행해 확인한다.
    $probe = 'set -- $(df -kP / | tail -1); echo DF $4; m=; for x in avx2 fma; do grep -qw $x /proc/cpuinfo || m=$m.$x; done; echo CPUFLAGS ${m:-ok}; for h in registry-1.docker.io ghcr.io github.com pypi.org files.pythonhosted.org assets.zilliz.com; do if nc -w 5 $h 443 </dev/null >/dev/null 2>&1; then echo OK $h; else echo FAIL $h; fi; done'
    $desktop = [string](Invoke-DockerOn $dockerHost @('info', '--format', '{{.OperatingSystem}}') 2>$null)
    $out = @(Invoke-DockerOn $dockerHost @('run', '--rm', $ProbeImage, 'sh', '-c', $probe) 2>$null)
    if ($LASTEXITCODE -ne 0 -or $out.Count -eq 0) {
        D-Bad "점검용 이미지($ProbeImage)를 실행하지 못했습니다 — 이 장비에서 Docker Hub 에 접속할 수 없는 것으로 보입니다."
        Write-Host "         직접 확인: docker run --rm $ProbeImage true      (프록시 환경이면 Docker 의 프록시 설정 필요)"
        return
    }
    D-Ok "Docker Hub 에서 이미지 받기/컨테이너 실행 가능 ($ProbeImage)"
    # altivector 서버는 AVX2, FMA 명령을 지원하는 CPU 에서만 시작한다.
    foreach ($line in $out) {
        if ([string]$line -match '^CPUFLAGS (\S+)') {
            if ($Matches[1] -eq 'ok') { D-Ok 'CPU 명령어: AVX2, FMA 지원' }
            else { D-Bad "CPU 가 지원하지 않는 명령어:$($Matches[1] -replace '\.', ' ') — altivector 서버는 AVX2 와 FMA 를 지원하는 x86_64 CPU 에서만 시작합니다." }
        }
    }
    $what = 'Docker 데이터 디스크 여유 공간'
    if ($desktop -like '*Docker Desktop*') { $what = 'Docker 데이터 디스크(Docker Desktop 가상 디스크) 여유 공간' }
    $kb = [int64]0
    foreach ($line in $out) { if ([string]$line -match '^DF (\d+)') { [void][int64]::TryParse($Matches[1], [ref]$kb) } }
    Show-Disk $what ([int][math]::Floor($kb / 1MB))
    # Docker Desktop 은 가상 디스크가 실제 드라이브보다 크게 보이므로 실제 드라이브도 확인한다.
    if ($dockerHost -eq '' -and $env:LOCALAPPDATA) {
        $drv = Get-PSDrive -Name ($env:LOCALAPPDATA.Substring(0, 1)) -ErrorAction SilentlyContinue
        if ($drv) { Show-Disk "Docker Desktop 데이터가 저장되는 Windows 드라이브($($drv.Name):) 여유 공간" ([int][math]::Floor($drv.Free / 1GB)) }
    }
    $purpose = @{ 'registry-1.docker.io' = 'Docker Hub: 서버 이미지'; 'ghcr.io' = 'GitHub 컨테이너 저장소: 빌드 도구(uv)';
                  'github.com' = 'GitHub: VectorDBBench, Python'; 'pypi.org' = 'PyPI: Python 패키지';
                  'files.pythonhosted.org' = 'PyPI: Python 패키지'; 'assets.zilliz.com' = '데이터셋' }
    foreach ($line in $out) {
        $t = ([string]$line).Trim()
        if ($t -match '^(OK|FAIL) (\S+)') {
            $h = $Matches[2]
            if ($Matches[1] -eq 'OK') { D-Ok "인터넷 접속: ${h}:443 ($($purpose[$h]))" }
            else { D-Bad "인터넷 접속 불가: ${h}:443 ($($purpose[$h])) — 방화벽/프록시/DNS 를 확인하세요." }
        }
    }
}

function Cmd-Doctor {
    Say '이 장비 (명령을 입력하는 곳)'
    $osName = [string](Get-CimInstance Win32_OperatingSystem -ErrorAction SilentlyContinue).Caption
    $osBuild = [Environment]::OSVersion.Version.Build
    if ($osBuild -ge 19045) { D-Ok "운영체제: $osName (빌드 $osBuild)" }
    else { D-Warn "운영체제: $osName (빌드 $osBuild) — Docker Desktop 은 Windows 10 22H2(빌드 19045) 이상을 요구합니다." }
    D-Ok "PowerShell $($PSVersionTable.PSVersion)"
    if (Get-Command git -ErrorAction SilentlyContinue) { D-Ok "git: $((& git --version) -replace '^git version ', '')" }
    else { D-Warn 'git 이 없습니다 (저장소를 새로 받거나 갱신할 때 필요).  설치: winget install -e --id Git.Git' }
    if (Get-Command wsl -ErrorAction SilentlyContinue) { D-Ok 'WSL 명령 있음 (Docker Desktop 의 WSL 2 방식에 필요)' }
    else { D-Warn 'wsl 명령이 없습니다. Docker Desktop(WSL 2 방식)에 필요합니다.  설치: wsl --install --no-distribution' }
    $v = [string](& docker version --format '{{.Client.Version}}' 2>$null)
    if ($v.Trim() -ne '') { D-Ok "docker 명령: $($v.Trim())" } else { D-Bad 'docker 명령이 동작하지 않습니다.' }
    $v = [string](& docker compose version --short 2>$null)
    if ($LASTEXITCODE -ne 0 -or $v.Trim() -eq '') { D-Bad "Docker Compose 플러그인이 없습니다 ('docker compose version' 실패). Docker Desktop 을 최신으로 설치하세요." }
    elseif (Test-VerGe $v $MinCompose) { D-Ok "Docker Compose $($v.Trim()) (필요: $MinCompose 이상)" }
    else { D-Bad "Docker Compose $($v.Trim()) — $MinCompose 이상이 필요합니다." }
    $bx = [string](& docker buildx version 2>$null)
    if ($LASTEXITCODE -eq 0 -and $bx.Trim() -ne '') { D-Ok "docker buildx: $(@($bx.Trim() -split '\s+')[1])" }
    else { D-Warn 'docker buildx 플러그인이 없습니다 (이미지 빌드에 필요할 수 있음).' }
    if (($Cfg['SERVER_DOCKER_HOST'] + $Cfg['CLIENT_DOCKER_HOST'] + $Cfg['STANDBY_DOCKER_HOST']) -like '*ssh://*') {
        if (Get-Command ssh -ErrorAction SilentlyContinue) { D-Ok 'ssh 클라이언트 있음 (원격 장비 조작용)' }
        else { D-Bad 'ssh 클라이언트가 없습니다.  설치: 설정 > 시스템 > 선택적 기능 > OpenSSH 클라이언트' }
    }
    if (Test-Path $Conf) { D-Ok "설정 파일: $Conf (역할 LOCAL_ROLE=$($Cfg['LOCAL_ROLE']), 네트워크 $($Cfg['NETWORK_MODE']))" }
    else { D-Warn "$Conf 파일이 아직 없습니다. 기본값으로 이 장비만 점검합니다:  Copy-Item config\test.env.example config\test.env" }

    if (Test-HasServer) { Test-Engine '서버 장비' $Cfg['SERVER_DOCKER_HOST'] }
    if ((Test-HasStandby) -and (Test-StandbyElsewhere)) { Test-Engine '대기 서버 장비' $Cfg['STANDBY_DOCKER_HOST'] }
    if ((Test-HasClient) -and ((-not (Test-SameHost)) -or (-not (Test-HasServer)))) { Test-Engine '클라이언트 장비' $Cfg['CLIENT_DOCKER_HOST'] }

    Write-Host ''
    if ($script:DocFail -gt 0) {
        Write-Host "점검 결과: 실패 $($script:DocFail) 건, 주의 $($script:DocWarn) 건 — [실패] 항목을 해결한 뒤 다시 실행하세요." -ForegroundColor Red
        Write-Host '  Docker Desktop 설치:  winget install -e --id Docker.DockerDesktop'
        Write-Host '  자세한 내용:          docs\TEST_GUIDE_DOCKER.md 2장'
        exit 1
    }
    Write-Host "점검 결과: 실패 없음 (주의 $($script:DocWarn) 건) — 테스트를 진행할 수 있습니다." -ForegroundColor Green
}

$cmd = if ($args.Count -gt 0) { $args[0] } else { 'help' }
$rest = @(); if ($args.Count -gt 1) { $rest = $args[1..($args.Count - 1)] }
$arg1 = if ($rest.Count -gt 0) { [string]$rest[0] } else { '' }

if ($cmd -in @('help', '-h', '--help')) { Show-Usage; exit 0 }
if (-not (Get-Command docker -ErrorAction SilentlyContinue)) {
    Die "docker 명령을 찾을 수 없습니다. Docker Desktop 을 먼저 설치하세요.`n      설치:  winget install -e --id Docker.DockerDesktop      (자세한 내용: docs\TEST_GUIDE_DOCKER.md 2장)"
}
if ($cmd -eq 'doctor') {
    if (Test-Path $Conf) { Read-Config }
    else { $Cfg['SERVER_DOCKER_HOST'] = ''; $Cfg['CLIENT_DOCKER_HOST'] = ''; $Cfg['STANDBY_DOCKER_HOST'] = ''; $Cfg['REPL_STANDBY_ADDR'] = ''; $Cfg['NETWORK_MODE'] = 'bridge'; $Cfg['LOCAL_ROLE'] = 'all' }
    Cmd-Doctor
    exit 0
}
& docker compose version *> $null
if ($LASTEXITCODE -ne 0) { Die "Docker Compose 플러그인이 없습니다 ('docker compose version' 실패).`n      준비 사항 점검:  .\avtest.cmd doctor" }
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
