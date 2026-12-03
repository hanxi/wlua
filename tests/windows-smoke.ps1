param([Parameter(Mandatory = $true)][string]$Package)

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
$packagePath = (Resolve-Path $Package).Path
$env:Path = "$packagePath\bin;$env:SystemRoot\System32;$env:SystemRoot"
$work = Join-Path $env:RUNNER_TEMP "wlua smoke $([guid]::NewGuid())"
$null = New-Item -ItemType Directory $work
$foreground = $null

function Invoke-Wlua {
    & wlua.cmd @args
    if ($LASTEXITCODE -ne 0) {
        throw "wlua $args exited with status $LASTEXITCODE"
    }
}

function Assert-Http([string]$Path, [string]$Expected) {
    $response = Invoke-WebRequest "http://127.0.0.1:18081$Path" -TimeoutSec 5
    if ($response.StatusCode -ne 200 -or $response.Content.Trim() -ne $Expected) {
        throw "Unexpected HTTP response for $Path"
    }
}

Push-Location $work
try {
    $version = & cmd.exe /d /c wlua version
    if ($LASTEXITCODE -ne 0 -or $version -notmatch '^\d+\.\d+\.\d+$') {
        throw 'wlua version failed from CMD'
    }
    Invoke-Wlua new 'test app'
    if (Get-ChildItem -Recurse -Force 'test app' | Where-Object { $_.Name -eq '.env' -or $_.Extension -eq '.sh' }) {
        throw 'The scaffold contains a shell entry point'
    }
    Set-Location 'test app'
    Add-Content conf/wlua.conf 'wlua_app_http_host = "127.0.0.1"'
    Add-Content conf/wlua.conf 'wlua_app_http_port = 18081'
    & wlua.cmd status
    if ($LASTEXITCODE -eq 0) { throw 'New app unexpectedly running' }
    Invoke-Wlua start
    Invoke-Wlua status
    & wlua.cmd start
    if ($LASTEXITCODE -eq 0) { throw 'Duplicate startup unexpectedly succeeded' }
    Assert-Http '/' 'Hello wlua!'
    Invoke-Wlua new '../occupied app'
    Copy-Item conf/wlua.conf '../occupied app/conf/wlua.conf'
    Push-Location '../occupied app'
    try {
        & wlua.cmd start
        if ($LASTEXITCODE -eq 0) { throw 'Startup on an occupied port unexpectedly succeeded' }
    } finally {
        & wlua.cmd stop
        Pop-Location
    }
    Assert-Http '/' 'Hello wlua!'

    @'
local app = require("wlua"):default()
app:get("/", function(c) c:send("Reloaded") end)
app:get("/json/:id", function(c) c:send_json({ ok = true }) end)
app:run()
'@ | Set-Content -Encoding ascii app/main.lua

    Invoke-Wlua reload
    Assert-Http '/' 'Reloaded'
    Assert-Http '/json/42' '{"ok":true}'
    Invoke-Wlua cutlog
    if (!(Get-ChildItem log/wlua.log.*)) { throw 'No archived log' }

    Set-Content app/main.lua 'this is invalid Lua'
    & wlua.cmd reload
    if ($LASTEXITCODE -eq 0) { throw 'Invalid code unexpectedly reloaded' }
    Assert-Http '/' 'Reloaded'
    Set-Content .env "legacy shell variables are ignored"
    Set-Content start.sh "exit 1"
    Invoke-Wlua kill
    & wlua.cmd status
    if ($LASTEXITCODE -eq 0) { throw 'Server still running after kill' }
    Set-Content -Encoding ascii app/main.lua 'local a = require("wlua"):default(); a:get("/", function(c) c:send("Foreground") end); a:run()'

    $lua = Join-Path $packagePath 'skynet\3rd\lua\lua.exe'
    $script = Join-Path $packagePath 'wlua_cli.lua'
    $arguments = @(('"' + $script + '"'), 'start', '--foreground')
    $foreground = Start-Process -FilePath $lua -ArgumentList $arguments -WorkingDirectory (Get-Location).Path -NoNewWindow -PassThru
    for ($attempt = 0; $attempt -lt 50; $attempt++) {
        if ($foreground.HasExited) { throw 'Foreground CLI exited during startup' }
        try {
            Assert-Http '/' 'Foreground'
            break
        } catch {
            if ($attempt -eq 49) { throw }
            Start-Sleep -Milliseconds 200
        }
    }
    Invoke-Wlua stop
    if (!$foreground.WaitForExit(10000) -or $foreground.ExitCode -ne 0) {
        throw 'Foreground CLI did not exit cleanly'
    }
    & wlua.cmd status
    if ($LASTEXITCODE -eq 0) { throw 'Server still running after stop' }
} finally {
    if (Test-Path conf/wlua.conf) {
        & wlua.cmd stop
    }
    if ($foreground -and !$foreground.HasExited) {
        Stop-Process -Id $foreground.Id
    }
    Pop-Location
    Remove-Item -LiteralPath $work -Recurse -Force
}
