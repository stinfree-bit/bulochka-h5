param([ValidateSet('gnu', 'msvc')] [string] $Toolchain)

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
$env:CARGO_TERM_COLOR = 'never'
$Target = "x86_64-pc-windows-$Toolchain"
$Logs = New-Item -ItemType Directory -Force probe-logs
Start-Transcript -Path (Join-Path $Logs.FullName 'commands.txt')

function Invoke-Logged([string] $Log, [string] $Program, [string[]] $Arguments, [switch] $AllowFailure) {
    Write-Host "+ $Program $($Arguments -join ' ')"
    & $Program @Arguments 2>&1 | Tee-Object -FilePath (Join-Path $Logs.FullName "$Log.txt") | Out-Host
    $code = $LASTEXITCODE
    Write-Host "exit=$code"
    if ($code -ne 0 -and !$AllowFailure) { throw "$Program exited with $code ($Log)" }
    return $code
}

try {
    git rev-parse HEAD
    Write-Host "runner=$env:ImageOS image=$env:ImageVersion"
    rustc -Vv
    cargo -V
    if ($Toolchain -eq 'gnu') {
        (Get-Command gcc).Source
        gcc --version
        gcc -dumpmachine
        windres --version
    } else {
        (Get-Command cl).Source
        Write-Host "VCToolsVersion=$env:VCToolsVersion WindowsSDKVersion=$env:WindowsSDKVersion"
        $source = 'crates/pd-equity/csrc/equity_c11.c'
        $object = Join-Path $env:RUNNER_TEMP 'equity-probe.obj'
        $cArgs = @('/nologo', '/Bv', '/std:c11', '/O2', '/DPOKER_C11_STATIC', '/c', $source, "/Fo$object")
        $null = Invoke-Logged c11-original cl $cArgs -AllowFailure
        $null = Invoke-Logged c11-atomics cl ($cArgs + '/experimental:c11atomics') -AllowFailure
    }

    $env:CC_ENABLE_DEBUG_OUTPUT = '1'
    $build = @('build', '--locked', '--target', $Target, '-j', '4', '-vv',
        '-p', 'pd-model', '-p', 'pd-equity', '-p', 'pd-stats', '-p', 'pd-storage', '-p', 'pd-parsers')
    $original = Invoke-Logged cargo-original cargo $build -AllowFailure
    if ($original -ne 0) {
        if ($Toolchain -ne 'msvc') { throw 'Original MinGW build failed' }
        $env:CFLAGS_x86_64_pc_windows_msvc = '/experimental:c11atomics'
        Write-Host "CFLAGS_x86_64_pc_windows_msvc=$env:CFLAGS_x86_64_pc_windows_msvc"
        $null = Invoke-Logged cargo-with-atomics cargo $build
    }
    Remove-Item Env:CC_ENABLE_DEBUG_OUTPUT

    $core = 'experiments/point-compat/core/Cargo.toml'
    $env:CARGO_TARGET_DIR = Join-Path $PWD 'target'
    $null = Invoke-Logged core-build cargo @('build', '--locked', '--manifest-path', $core, '--target', $Target, '-j', '4')
    $native = Join-Path $env:CARGO_TARGET_DIR "$Target/debug/point-core-probe.exe"
    $request = '{"hero":["Ah","As"],"villain":["Kh","Kd"]}'
    Write-Host "+ '$request' | $native"
    $equity = $request | & $native
    if ($LASTEXITCODE -ne 0) { throw 'Equity subprocess failed' }
    $equity | Tee-Object -FilePath (Join-Path $Logs.FullName 'equity.json') | Out-Host
    $result = $equity | ConvertFrom-Json
    $percent = (100 * $result.equity).ToString('F4', [Globalization.CultureInfo]::InvariantCulture)
    Write-Host "preflop equity = $percent%"
    if ($result.n -ne 1712304 -or $percent -ne '81.9461') { throw 'Unexpected equity' }

    $null = Invoke-Logged stats $native @('--stats')
    $vpip = Get-Content -Raw (Join-Path $Logs.FullName 'stats.txt') | ConvertFrom-Json
    if ($vpip.actions -ne 0 -or $vpip.opportunities -ne 1 -or $vpip.value -ne 0) {
        throw 'Unexpected synthetic VPIP'
    }
    $null = Invoke-Logged existing-equity-check cargo @('test', '--locked', '--target', $Target,
        '-j', '4', '-p', 'pd-equity', 'ffi_equity_exact_and_mc_deterministic', '--', '--nocapture')

    if ($Toolchain -eq 'msvc') {
        Push-Location experiments/point-compat/tauri
        try {
            node --version
            npm --version
            $null = Invoke-Logged npm-ci npm.cmd @('ci', '--no-audit', '--no-fund')
            $null = Invoke-Logged frontend npm.cmd @('run', 'build')
            $null = Invoke-Logged tauri-build cargo @('build', '--locked', '--release', '--manifest-path',
                'src-tauri/Cargo.toml', '--target', $Target, '--features', 'tauri/custom-protocol', '-j', '4')
        } finally {
            Pop-Location
        }

        $env:POINT_PROBE_RECEIPT = Join-Path $Logs.FullName 'webview.json'
        $app = Join-Path $env:CARGO_TARGET_DIR "$Target/release/point-tauri-probe.exe"
        Write-Host "+ $app"
        $process = Start-Process -FilePath $app -PassThru -RedirectStandardError (Join-Path $Logs.FullName 'tauri-stderr.txt')
        try {
            $deadline = (Get-Date).AddSeconds(60)
            while (!(Test-Path $env:POINT_PROBE_RECEIPT) -and !$process.HasExited -and (Get-Date) -lt $deadline) {
                Start-Sleep -Milliseconds 300
            }
            if (!(Test-Path $env:POINT_PROBE_RECEIPT)) {
                if ($process.HasExited) { Write-Host "Tauri exit=$($process.ExitCode)" }
                throw 'No React invoke receipt from the Windows WebView'
            }
            $receipt = Get-Content -Raw $env:POINT_PROBE_RECEIPT
            Write-Host $receipt
            if (!($receipt | ConvertFrom-Json).ok) { throw 'React invoke failed' }
        } finally {
            if (!$process.HasExited) { Stop-Process -Id $process.Id }
        }
    }
} finally {
    Stop-Transcript
}
