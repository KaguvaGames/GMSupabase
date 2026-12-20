# Builds the demo with Igor on Windows (a copy of the project) and runs the self-test or takes the demo's pictures.
#   powershell -ExecutionPolicy Bypass -File tools\windows\run_windows.ps1 -Work <folder> [-Shots] [-Project <folder of the .yyp>] [-NoBuild]
param([string]$Work = "$env:TEMP\gmsupabase", [string]$Project = '', [int]$Seconds = 300, [switch]$Shots, [switch]$NoBuild, [int]$Jobs = 4)
$ErrorActionPreference = 'Continue'
$repo = (Resolve-Path "$PSScriptRoot\..\..").Path
if (-not $Project) { $Project = "$repo\source\GMSupabase_gml" }
$out = "$Work\out"; $bin = "$Work\bin"
New-Item -ItemType Directory -Force $Work, $out | Out-Null
Get-ChildItem $out -File -ErrorAction SilentlyContinue | Remove-Item -Force
$rtRoot = 'C:\ProgramData\GameMakerStudio2\Cache\runtimes'
$rt = (Get-ChildItem $rtRoot -Directory -Filter 'runtime-*' | Sort-Object { [version]($_.Name -replace 'runtime-', '') } -Descending | Select-Object -First 1).FullName
$runner = Join-Path $rt 'windows\x64\Runner.exe'
if (-not $NoBuild) {
    $igor = Join-Path $rt 'bin\igor\windows\x64\Igor.exe'
    $uf = Get-ChildItem "$env:APPDATA\GameMakerStudio2" -Directory | Where-Object { Test-Path (Join-Path $_.FullName 'licence.plist') } | Select-Object -First 1
    "runtime: $(Split-Path $rt -Leaf)"
    $copy = "$Work\project"
    # a fresh cache every time: a cached build can run old code
    Remove-Item -Recurse -Force "$Work\cache", "$Work\temp", $bin, "$Work\game.zip", $copy -ErrorAction SilentlyContinue
    robocopy $Project $copy /MIR /NFL /NDL /NJH /NJS /NP | Out-Null

    # the local test project's key goes into the $copy only, never into the repo
    if ($env:GMSUPABASE_KEY) {
        New-Item -ItemType Directory -Force "$copy\datafiles" | Out-Null
        [IO.File]::WriteAllText("$copy\datafiles\gmsupabase_test_key.txt", $env:GMSUPABASE_KEY)
        $yypK = "$copy\GMSupabase.yyp"
        $incK = '{"$GMIncludedFile":"","%Name":"gmsupabase_test_key.txt","CopyToMask":-1,"filePath":"datafiles","name":"gmsupabase_test_key.txt","resourceType":"GMIncludedFile","resourceVersion":"2.0",},'
        [IO.File]::WriteAllText($yypK, [IO.File]::ReadAllText($yypK).Replace('"IncludedFiles":[', '"IncludedFiles":[' + "`n    " + $incK))
    }
    New-Item -ItemType Directory -Force $bin | Out-Null
    Push-Location $Work
    & $igor "-j=$Jobs" "--project=$copy\GMSupabase.yyp" "--rp=$rt" "--uf=$($uf.FullName)" "--cache=$Work\cache" "--temp=$Work\temp" "--of=$bin\game.win" "--tf=$Work\game.zip" -r=VM -- windows PackageZip *> "$out\igor.log"
    Pop-Location
    if (-not (Test-Path "$Work\game.zip")) { 'COMPILE FAILED'; Select-String -Path "$out\igor.log" -Pattern 'error' | Select-Object -First 30 | ForEach-Object { $_.Line }; Get-Content "$out\igor.log" -Tail 12; exit 1 }
    'build ok'
    Expand-Archive "$Work\game.zip" -DestinationPath $bin -Force
}
$save = Join-Path $env:LOCALAPPDATA 'GMSupabase'
Get-ChildItem $save -Filter 'gmsupabase_*' -ErrorAction SilentlyContinue | Remove-Item -Force -Recurse
$arg = if ($Shots) { '-shots' } else { '-autotest' }
$p = Start-Process -FilePath $runner -ArgumentList "-game `"$bin\data.win`" $arg" -WorkingDirectory $bin -PassThru -RedirectStandardOutput "$out\runner.log" -RedirectStandardError "$out\runner_err.log"
if (-not $p.WaitForExit($Seconds * 1000)) { $p.Kill(); 'TIMEOUT' }
"exit code: $($p.ExitCode)"
Get-ChildItem $save -Filter 'gmsupabase_*' -ErrorAction SilentlyContinue | Copy-Item -Destination $out -Recurse -Force
Select-String -Path "$out\runner.log" -Pattern 'ERROR|exception|unhandled|shots done' -Context 0, 8 | Select-Object -First 4 | ForEach-Object { $_.ToString() }
if (Test-Path "$out\gmsupabase_autotest_log.txt") { Get-Content "$out\gmsupabase_autotest_log.txt" } elseif (-not $Shots) { Get-Content "$out\runner.log" -Tail 30 }
