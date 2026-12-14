# vendor/ergopti_updater_staging.ps1

# ==============================================================================
# MODULE: Ergopti Updater Staging Worker
# DESCRIPTION:
# Downloads one release executable, checks its size and trusted SHA-256 digest,
# then publishes the bundled swap worker next to it, and last downloads the
# release's AI-off executable when the driver names one (NEW_TWIN). The driver
# starts this file with -File and passes only the name of its private inherited
# environment: release data (URL, digest, paths) stays data and never becomes
# PowerShell source. Environment values, unlike arguments, are not expanded by
# the cmd.exe wrapper that owns the process tree.
#
# The AI-off executable is optional: its failure leaves the full exe to run
# alone, so it never fails the staging; the swap worker checks its digest again.
# Success prints READY and exits 0. Failure prints one JSON receipt and exits 1;
# an input refused before the transaction starts throws and exits 1.
# ==============================================================================

param([string]$TransportPrefix, [scriptblock]$ReadConfig=$null, [scriptblock]$ReadEnvironment=$null)
$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"
if ($TransportPrefix -cnotmatch "\AERGOPTI_UPDATER_[0-9]+_[0-9]+_[0-9]+\z") { throw "Staging transport prefix was refused" }
function Read-ErgoptiStagingInput([string]$Name, [bool]$Required) {
	$Value = [Environment]::GetEnvironmentVariable($TransportPrefix + "_" + $Name)
	if ($Required -and [string]::IsNullOrEmpty($Value)) { throw ("Staging input " + $Name + " was refused") }
	if ($null -eq $Value) { return "" }
	return $Value
}
$Url = Read-ErgoptiStagingInput "URL" $true
$ExpectedSha256 = Read-ErgoptiStagingInput "DIGEST" $false
$NewExe = Read-ErgoptiStagingInput "NEW_EXE" $true
$SwapScriptPath = Read-ErgoptiStagingInput "SWAP_PATH" $true
$SwapSourcePath = Read-ErgoptiStagingInput "SWAP_SOURCE" $true
$CurrentExe = Read-ErgoptiStagingInput "CURRENT" $true
[int64]$MinimumSize = Read-ErgoptiStagingInput "MINIMUM" $true
[int]$TimeoutMs = Read-ErgoptiStagingInput "TIMEOUT" $true
$DownloadModulePath = Read-ErgoptiStagingInput "DOWNLOAD_MODULE" $true
[int]$DeadlineMs = Read-ErgoptiStagingInput "DEADLINE" $false
[int64]$StartedTick = Read-ErgoptiStagingInput "STARTED_TICK" $false
$ProxyPolicyPath = Read-ErgoptiStagingInput "PROXY_POLICY" $false
$UpdaterDefaultsPath = Read-ErgoptiStagingInput "UPDATER_DEFAULTS" $false
[int64]$AuthenticatedSize = Read-ErgoptiStagingInput "AUTHENTICATED_SIZE" $false
$OwnedCaptureDirectory = Read-ErgoptiStagingInput "CURL_CAPTURE" $false
$ParentDirectoryIdentity = Read-ErgoptiStagingInput "STAGING_DIRECTORY_ID" ($AuthenticatedSize -gt 0)
$ParentExecutableIdentity = Read-ErgoptiStagingInput "STAGED_EXECUTABLE_ID" ($AuthenticatedSize -gt 0)
$ParentSwapIdentity = Read-ErgoptiStagingInput "SWAP_WORKER_ID" ($AuthenticatedSize -gt 0)
$NewTwin = Read-ErgoptiStagingInput "NEW_TWIN" $false
$TwinUrl = Read-ErgoptiStagingInput "TWIN_URL" ($NewTwin -ne "")
$TwinSha256 = Read-ErgoptiStagingInput "TWIN_DIGEST" ($NewTwin -ne "")
[int64]$TwinSize = Read-ErgoptiStagingInput "TWIN_SIZE" ($NewTwin -ne "")
$ParentTwinIdentity = Read-ErgoptiStagingInput "STAGED_TWIN_ID" ($NewTwin -ne "")
if ($NewTwin -ne "" -and ($AuthenticatedSize -le 0 -or $TwinSize -le 0 -or
    [IO.Path]::GetDirectoryName($NewTwin) -cne [IO.Path]::GetDirectoryName($NewExe))) { throw "Staging input NEW_TWIN was refused" }
$StagingDirectoryLease = $null
$State=@{Stage="proxy_resolve";Reason="download";Receipt=@{};CleanupDebt=@()};if ($OwnedCaptureDirectory -ne "") {$State.OwnedCaptureDirectory=$OwnedCaptureDirectory}
function Get-ErgoptiStagedTwin([scriptblock]$Download) {
  $TwinState=@{Stage="proxy_resolve";Reason="download";Receipt=@{};CleanupDebt=@()}
  try {
    $null=& $Download $TwinState
    $Length=[IO.FileInfo]::new($NewTwin).Length
    if ($Length -ne $TwinSize -or $Length -lt $MinimumSize) {throw "AI-off executable size mismatch"}
    if ($TwinSha256 -cnotmatch "^[0-9a-f]{64}$") {throw "Missing or invalid AI-off executable digest"}
    $HashStream=$null;$Hasher=[Security.Cryptography.SHA256]::Create()
    try {$HashStream=[IO.File]::Open($NewTwin,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read);$TwinDigest=[BitConverter]::ToString($Hasher.ComputeHash($HashStream)).Replace("-","").ToLowerInvariant()}
    finally {try {if ($null -ne $HashStream) {$HashStream.Dispose()}} finally {$Hasher.Dispose()}}
    if ($TwinDigest -cne $TwinSha256) {throw "AI-off executable digest mismatch"}
    return "verified"
  }
  catch {
    # Retained native or file debt still refuses the whole staging below.
    if ($TwinState.NativeCleanupDebt) {$State.NativeCleanupDebt=$true}
    $State.CleanupDebt+=$TwinState.CleanupDebt
    return "skipped"
  }
}
function CleanWorker($Path,$Name){try{[IO.File]::Delete($Path)}catch{if(Get-Command Add-ErgoptiUpdaterCleanupDebt -ErrorAction SilentlyContinue){Add-ErgoptiUpdaterCleanupDebt $State $Name "file_remove" $_.Exception}else{$State.CleanupDebt+=@{resource=$Name;receipt=@{backend="dotnet";stage="file_remove";failure_provenance="unknown"}}}}}
try {
  . $DownloadModulePath
  . (Join-Path (Split-Path -Parent $DownloadModulePath) "ergopti_network_routes.ps1")
  if ($AuthenticatedSize -gt 0) {
    $State.Stage="file_create"
    $ParentDirectory = [IO.Path]::GetDirectoryName($NewExe)
    if ($ParentDirectoryIdentity -cnotmatch '^[0-9a-f]{8}:[0-9a-f]{16}\z' -or
        $ParentDirectory -cne [IO.Path]::GetDirectoryName($SwapScriptPath)) {throw "Parent staging directory was refused"}
    $StagingDirectoryLease = [ErgoptiUpdaterMonotonicClock]::OpenStagingDirectory($ParentDirectory)
    if ([ErgoptiUpdaterMonotonicClock]::StagingIdentity($StagingDirectoryLease, $true) -cne $ParentDirectoryIdentity) {throw "Parent staging directory identity changed"}
    # The dynamic closure retains values, but cannot resolve script-local helpers.
    $OpenParentOutput = ${function:Open-ErgoptiParentStagedOutput}
    $OpenParentDestination = {param($Path,$Size) & $OpenParentOutput $Path $ParentExecutableIdentity}.GetNewClosure()
  }
  $Resolver={param($Destination,$Budget) Resolve-ErgoptiNativeNetworkRoutes $Destination $Budget $ReadConfig $ReadEnvironment $ProxyPolicyPath $UpdaterDefaultsPath}
  $Request=[System.Net.HttpWebRequest]::Create($Url)
  $Request.ReadWriteTimeout = $TimeoutMs
  if ($AuthenticatedSize -gt 0) {$ExpectedSize=Invoke-ErgoptiUpdaterArtifactDownload ([Uri]$Url) $NewExe $TimeoutMs $State $Resolver $DeadlineMs $StartedTick $AuthenticatedSize $ProxyPolicyPath $UpdaterDefaultsPath $ReadEnvironment $OpenParentDestination} else {$ExpectedSize=Invoke-ErgoptiUpdaterDownload $Request $NewExe $TimeoutMs $State $Resolver $DeadlineMs $StartedTick}
  $State.Stage="file_read"
  $ActualSize=(Get-Item -LiteralPath $NewExe).Length
  if ($ExpectedSize -gt 0 -and $ActualSize -ne $ExpectedSize) { throw "Content-Length mismatch" }
  if ($ActualSize -lt $MinimumSize) { $State.Reason="verify";throw "Downloaded file is too small" }
  if ($ExpectedSha256 -cnotmatch "^[0-9a-f]{64}$") { $State.Reason="verify";throw "Missing or invalid trusted SHA-256 digest" }
  $ActualDigest=& { $HashStream=$null; $Hasher=[Security.Cryptography.SHA256]::Create(); try { $HashStream=[IO.File]::Open($NewExe,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read); [BitConverter]::ToString($Hasher.ComputeHash($HashStream)).Replace("-","").ToLowerInvariant() } finally { try { if ($null -ne $HashStream) { $HashStream.Dispose() } } finally { $Hasher.Dispose() } } }
  $null=Get-ErgoptiUpdaterRemainingMilliseconds $StartedTick $DeadlineMs $State
  if ($ActualDigest -cne $ExpectedSha256) { $State.Reason="verify";throw "SHA-256 digest mismatch" }
  $SwapSource=[IO.File]::ReadAllText($SwapSourcePath,[Text.UTF8Encoding]::new($false))
  if ($AuthenticatedSize -le 0) {$State.Stage="file_remove";[IO.File]::Delete($SwapScriptPath)}
  $State.Stage="file_write"
  $null=Get-ErgoptiUpdaterRemainingMilliseconds $StartedTick $DeadlineMs $State
  if ($AuthenticatedSize -le 0) {[IO.File]::WriteAllText($SwapScriptPath,$SwapSource,[Text.UTF8Encoding]::new($false))} else {$SwapOutput=$null;try{$State.Stage="file_create";$SwapOwner=Open-ErgoptiParentStagedOutput $SwapScriptPath $ParentSwapIdentity;$SwapOutput=$SwapOwner.stream;Assert-ErgoptiOwnedArtifactOutputCurrent $SwapOwner;$State.Stage="file_write";$SwapBytes=[Text.Encoding]::UTF8.GetBytes($SwapSource);$SwapOutput.Write($SwapBytes,0,$SwapBytes.Length);$SwapOutput.Flush($true);Assert-ErgoptiOwnedArtifactOutputCurrent $SwapOwner}finally{Close-ErgoptiUpdaterResource $SwapOutput "swap_worker" "file_write" $State}}
  $null=Get-ErgoptiUpdaterRemainingMilliseconds $StartedTick $DeadlineMs $State
  if ($NewTwin -ne "") {
    $OpenParentTwin = {param($Path,$Size) & $OpenParentOutput $Path $ParentTwinIdentity}.GetNewClosure()
    $null=Get-ErgoptiStagedTwin {param($TwinState) Invoke-ErgoptiUpdaterArtifactDownload ([Uri]$TwinUrl) $NewTwin $TimeoutMs $TwinState $Resolver $DeadlineMs $StartedTick $TwinSize $ProxyPolicyPath $UpdaterDefaultsPath $ReadEnvironment $OpenParentTwin}
  }
  if ($State.NativeCleanupDebt -or $State.CleanupDebt.Count -ne 0) {throw "Staging resources have unacknowledged retirement"}
  if ($null -ne $StagingDirectoryLease) {$StagingDirectoryLease.Dispose();$StagingDirectoryLease=$null}
  Write-Output "READY"
  exit 0
} catch {
  if ($null -ne $StagingDirectoryLease) {Close-ErgoptiUpdaterResource $StagingDirectoryLease "staging_directory" "file_create" $State}
  $Receipt=@{}
  if (Get-Command Get-ErgoptiUpdaterFailureReceipt -ErrorAction SilentlyContinue) { $Receipt=Get-ErgoptiUpdaterFailureReceipt $_.Exception $State }
  if ($AuthenticatedSize -le 0) {CleanWorker $NewExe "staged_executable"}
  if ($AuthenticatedSize -le 0) {CleanWorker $SwapScriptPath "swap_worker"}
  @{schema_version=1;state="failed";operation="download";reason=$State.Reason;receipt=$Receipt;cleanup_debt=$State.CleanupDebt;native_cleanup_debt=[bool]$State.NativeCleanupDebt}|ConvertTo-Json -Depth 4 -Compress
  exit 1
}
