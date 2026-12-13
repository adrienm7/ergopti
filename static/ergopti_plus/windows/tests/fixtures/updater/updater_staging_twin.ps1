# tests/fixtures/updater/updater_staging_twin.ps1
# The staging worker's AI-off twin step, extracted from the bundled worker and
# run over owned bytes: no transport. A twin failure must never fail staging,
# while retained native debt still must.
param([string]$WorkerSourcePath, [string]$Directory)
$ErrorActionPreference = 'Stop'
$Worker = [IO.File]::ReadAllText($WorkerSourcePath)
$From = $Worker.IndexOf('function Get-ErgoptiStagedTwin(', [StringComparison]::Ordinal)
$To = $Worker.IndexOf('function CleanWorker(', [StringComparison]::Ordinal)
if ($From -lt 0 -or $To -le $From) { throw 'The worker must define its twin step before CleanWorker.' }
. ([ScriptBlock]::Create($Worker.Substring($From, $To - $From)))
$NewTwin = Join-Path $Directory 'twin.exe'
$MinimumSize = 4
$Good = [Text.Encoding]::ASCII.GetBytes('NEWTWIN')
$Hasher = [Security.Cryptography.SHA256]::Create()
try { $GoodDigest = [BitConverter]::ToString($Hasher.ComputeHash($Good)).Replace('-', '').ToLowerInvariant() }
finally { $Hasher.Dispose() }
function Invoke-TwinCase([string]$Name, [scriptblock]$Download, [string]$Digest, [int64]$Size, [string]$Expected, [bool]$ExpectDebt) {
    if ([IO.File]::Exists($NewTwin)) { [IO.File]::Delete($NewTwin) }
    $script:TwinSha256 = $Digest
    $script:TwinSize = $Size
    $script:State = @{ Stage = 'proxy_resolve'; Reason = 'download'; Receipt = @{}; CleanupDebt = @() }
    $Result = Get-ErgoptiStagedTwin $Download
    if ($Result -cne $Expected) { throw ($Name + ': expected ' + $Expected + ', got ' + $Result) }
    $Debt = [bool]$script:State.NativeCleanupDebt -or $script:State.CleanupDebt.Count -ne 0
    if ($Debt -ne $ExpectDebt) { throw ($Name + ': the staging debt was not carried exactly') }
}
$WriteGood = { param($TwinState) [IO.File]::WriteAllBytes($NewTwin, $Good); return $Good.Length }
Invoke-TwinCase 'verified' $WriteGood $GoodDigest $Good.Length 'verified' $false
Invoke-TwinCase 'digest' $WriteGood ('0' * 64) $Good.Length 'skipped' $false
Invoke-TwinCase 'size' $WriteGood $GoodDigest ($Good.Length + 1) 'skipped' $false
Invoke-TwinCase 'malformed digest' $WriteGood 'BAD' $Good.Length 'skipped' $false
Invoke-TwinCase 'download' { param($TwinState) throw 'refused route' } $GoodDigest $Good.Length 'skipped' $false
Invoke-TwinCase 'native debt' { param($TwinState) $TwinState.NativeCleanupDebt = $true; throw 'unquiesced' } $GoodDigest $Good.Length 'skipped' $true
Invoke-TwinCase 'file debt' { param($TwinState) $TwinState.CleanupDebt += @{ resource = 'artifact_capture' }; throw 'retained' } $GoodDigest $Good.Length 'skipped' $true
[Console]::WriteLine('PASS: staging twin cases=7')
