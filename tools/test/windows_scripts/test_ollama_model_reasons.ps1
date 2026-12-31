# tools/test/windows_scripts/test_ollama_model_reasons.ps1

# ==============================================================================
# MODULE: Why a Model Is Not Downloaded
# DESCRIPTION:
# ollama-model-pull.ps1 for the rule that refuses a download, which it prints as a
# type alone, and for each of its checks by itself: the code it trusts, the server
# it asks, and that all it opened is closed whatever happens.
# ==============================================================================

. (Join-Path $PSScriptRoot 'lib/world.ps1')
. (Join-Path $PSScriptRoot 'lib/held_readers.ps1')
. (Join-Path $PSScriptRoot 'lib/windows_disk.ps1')
. (Join-Path $PSScriptRoot 'lib/ollama_files.ps1')
. (Join-Path $PSScriptRoot 'lib/ollama_runtime.ps1')
. (Join-Path $PSScriptRoot 'lib/ollama_watch.ps1')
$Pull = Get-RepoPath 'ai.package' 'src', 'windows', 'engine', 'ollama', 'ollama-model-pull.ps1'
$Runtime = 'fedcba9876543210fedcba9876543210'
$SignedFile = "$ManagedFolder\.runtime-$Runtime.json"
$Native = 'Ergopti.Ollama.ManagedNative' -as [type]

<#
.SYNOPSIS
A published version whose server runs and signed for itself, less the fields a case leaves out.
#>
function New-Server([string[]]$Without = @(), [hashtable]$Change = @{}) {
	New-Scene
	$World.Receipt = New-Version
	$World.Helper = Copy-Script 'ollama_managed_files.ps1'; $World.Launch = Copy-Script 'ollama-runtime-launch.ps1'
	Write-WindowsFile 'C:\app\serve.json' '{"schema_version":1,"serve_environment":{"OLLAMA_NO_CLOUD":"1"}}'
	[void](New-Program 7); $World.Child = New-Program 9
	$World.Port = { & $Listen 7 }; $World.Start = $null; $World.Abandons = $false
	[Scene]::Starts = { param($Start) $World.Start = $Start; $World.Child }
	$Signed = [ordered]@{ runtime_ticket = $Runtime; ticket = $Ticket; root_identity = $World.Receipt.root_identity; version_identity = $World.Receipt.stage_identity; manifest_sha256 = $World.Receipt.manifest_sha256; origin = 'http://127.0.0.1:11434'
		child_pid = 7; child_created_filetime = 1007; proxy_tunnel = 'open'; proxy_relay = 'not_applicable' }
	foreach ($Key in $Change.Keys) { $Signed[$Key] = $Change[$Key] }
	foreach ($Key in $Without) { $Signed.Remove($Key) }
	Write-WindowsFile $SignedFile ($Signed | ConvertTo-Json)
	$Stream = $Native::OpenRegularFile($SignedFile, $false)
	$World.Identity = $Native::Identity($Stream.SafeFileHandle.DangerousGetHandle()); $Stream.Dispose()
	[Drive]::Calls.Clear()
}

<#
.SYNOPSIS
Runs the download; gives its status. What it opened must be closed, its digests and readers too.
#>
function Invoke-Pull([hashtable]$Change = @{}) {
	[Spoken]::Clear()
	$Given = @{ ManagedHelperPath = 'C:\app\ollama_managed_files.ps1'; ManagedHelperSha256 = $World.Helper; RuntimeLauncherPath = 'C:\app\ollama-runtime-launch.ps1'; RuntimeLauncherSha256 = $World.Launch; ServeEnvironmentPath = 'C:\app\serve.json'; ServeEnvironmentSha256 = Get-FileDigest 'C:\app\serve.json'
		ManagedRoot = $ManagedFolder; RootIdentity = $World.Receipt.root_identity; PublishedPath = $World.Published.version_path; StageIdentity = $World.Receipt.stage_identity; TicketId = $Ticket; ManifestSha256 = $World.Receipt.manifest_sha256; RuntimeTicket = $Runtime
		ReadyFileIdentity = $World.Identity; ReadyImageSha256 = Get-FileDigest $SignedFile; Port = 11434; Model = 'qwen2.5:3b' }
	foreach ($Key in $Change.Keys) { $Given[$Key] = $Change[$Key] }
	$ErrorActionPreference = 'Continue'; Set-StrictMode -Off
	$global:Error.Clear()
	$Printed = & $Pull @Given
	$Code = $LASTEXITCODE
	$World.Why = @($global:Error | ForEach-Object { "$($_.Exception.Message) $($_.ScriptStackTrace)" })[0]
	if ($World.Abandons) { [Drive]::Held.Clear() }
	Assert-Equal @($Printed, @([Drive]::Held), [Scene]::Open.Count) @($null, @(), 0) 'what it prints, and what stays open'
	Assert-Unheld
	return $Code
}

<#
.SYNOPSIS
Requires a download to be refused for this reason before anything was started.
#>
function Assert-NotPulled([string]$Reason, [hashtable]$Change = @{}) {
	Assert-Equal @((Invoke-Pull $Change), $World.Start) @(1, $null) "$Reason $($World.Why)"
	Assert-Reason $Reason (Format-Value $Change)
}

Test-Case 'the download is refused by the rule it breaks' {
	$Words = 'Model admission requires a literal model and runtime ticket.'
	foreach ($Pair in @(@{ Model = 'a b' }, $Words), @(@{ RuntimeTicket = 'x' }, $Words), @(@{ ManagedHelperPath = 'app\a.ps1' }, 'Model source identity is invalid.'), @(@{ ManagedHelperSha256 = '0' * 64 }, 'The admitted model source changed.'), @(@{ RuntimeLauncherSha256 = '0' * 64 }, 'The admitted model source changed.'),
		@(@{ RootIdentity = 'x' }, 'The originating model root changed.'), @(@{ StageIdentity = 'x' }, 'The exact prepared directory was replaced.'), @(@{ ReadyFileIdentity = 'x' }, 'The exact runtime readiness image changed.'), @(@{ ReadyImageSha256 = '0' * 64 }, 'The exact runtime readiness image changed.')) {
		New-Server
		Assert-NotPulled $Pair[1] $Pair[0]
	}
	New-Server; [Scene]::Members.Enqueue(2)
	Assert-NotPulled 'The model worker requires its sole canonical job.'
	New-Server @() @{ ticket = 'x' }
	Assert-NotPulled 'Model admission refuses a foreign runtime receipt.'
	New-Server @() @{ proxy_tunnel = 'relay_refused'; proxy_relay = 'Login denied' }
	Assert-NotPulled 'The receipt names no closed relay refusal.'
	New-Server 'proxy_tunnel'
	Assert-NotPulled "The property 'proxy_tunnel' cannot be found on this object. Verify that the property exists."
	New-Server
	Assert-Equal @((Invoke-Pull @{ ManagedRoot = "$Local\$AppName\other" }), [Drive]::Exists([Drive]::At("$Local\$AppName\other"))) @(1, $false) 'a folder that is gone is not made again'
}

Test-Case 'an error that Windows only writes stops the download too' {
	New-Server
	$World.Port = { Write-Error 'The table of the ports is not whole.'; & $Listen 7 }
	Assert-NotPulled 'The table of the ports is not whole.'
}

Test-Case 'the parts of the launcher are read from its own folder, and only looked at' {
	New-Server
	[System.IO.File]::AppendAllText([Drive]::At('C:\app\ollama-runtime-launch.ps1'), "`nfunction Initialize-OllamaRuntimeObservation([string]`$Directory) { `$World.Directory = `$Directory }`n")
	Assert-Equal @((Invoke-Pull @{ RuntimeLauncherSha256 = Get-FileDigest 'C:\app\ollama-runtime-launch.ps1' }), $World.Directory) @(0, 'C:\app') $World.Why
	New-Server; $World.Read = @()
	$World.Helper = Add-Hooks; $World.BeforeRead = { param($Path) $World.Read += $Path }
	Assert-Equal @((Invoke-Pull), ($World.Read -ccontains $SignedFile)) @(0, $true) 'the helper it was given is the one it uses'
	Assert-Equal @([Drive]::Calls | Where-Object { $_ -cmatch '^(?:lease|observe) folder .*\\1\.2\.3[^\\]*$' }) @("observe folder $($World.Published.version_path)") 'the server keeps the version it runs from'
}

Test-Case 'a version that Windows does not let go is told' {
	New-Server; $World.Abandons = $true
	[Drive]::Refuse('close', $World.Published.version_path, 1, 5)
	Assert-Equal (Invoke-Pull) 1
	Assert-Reason 'The model image retains its exact lease.'
}

$Mandatory = @{}
foreach ($Name in 'ManagedHelperPath', 'ManagedHelperSha256', 'RuntimeLauncherPath', 'RuntimeLauncherSha256', 'ServeEnvironmentPath', 'ServeEnvironmentSha256', 'ManagedRoot', 'RootIdentity', 'PublishedPath', 'StageIdentity', 'TicketId', 'ManifestSha256', 'RuntimeTicket', 'ReadyFileIdentity', 'ReadyImageSha256', 'Model') { $Mandatory[$Name] = 'x' }
[Spoken]::Clear(); Set-StrictMode -Off
. $Pull @Mandatory -Port 1
$World.Loaded = [Spoken]::Error()

<#
.SYNOPSIS
Writes these bytes as a script and opens it as code the driver captured.
#>
function Open-Bytes([byte[]]$Bytes) {
	Write-WindowsFile 'C:\app\a.ps1' ''
	[System.IO.File]::WriteAllBytes([Drive]::At('C:\app\a.ps1'), $Bytes)
	return Open-OllamaModelSource 'C:\app\a.ps1' (Get-FileDigest 'C:\app\a.ps1')
}
$Utf8 = [System.Text.UTF8Encoding]::new($false)

Test-Case 'code is trusted when each of its bytes is the captured one' {
	New-Scene
	$Read = Open-Bytes $Utf8.GetBytes("'$([char]0xe9)'")
	Assert-Equal @((& $Read.block), $Read.block.File, $Read.stream.Position, $Read.stream.CanRead) @([string][char]0xe9, 'C:\app\a.ps1', 0, $true) 'it stays held, at its start'
	$Read.stream.Dispose(); Assert-Unheld
	foreach ($Wrong in @('app\a.ps1', ('a' * 64)), @('/app/a.ps1', ('a' * 64)), @('C:\app\a.ps1', 'x'), @('C:\app\a.ps1', ('A' * 64)), @('C:\app\a.ps1', ('a' * 64 + "`n"))) { Assert-Closed { Open-OllamaModelSource $Wrong[0] $Wrong[1] } 'Model source identity is invalid.' }
	Assert-Closed { Open-OllamaModelSource 'C:\app\a.ps1' ('a' * 64) } 'The admitted model source changed.'
	Assert-Closed { Open-Bytes $Utf8.GetBytes('if (') } 'The admitted model source cannot be parsed.'
	Assert-Unheld
	$Said = $null
	try { [void](Open-Bytes ([byte[]](0x27, 0xe9, 0x27))) } catch { $Said = $_.Exception.GetType().Name }
	Assert-Equal @(($null -ne $Said), @([Drive]::Held)) @($true, @()) 'bytes that are no text'
	$Read = Open-Bytes ([byte[]](0xef, 0xbb, 0xbf) + $Utf8.GetBytes("'ran'"))
	Assert-Equal ([int]$Read.block.ToString()[0]) 0xfeff 'a mark is a part of the captured code'
	$Read.stream.Dispose()
}

Test-Case 'the server is the program that was started, not one that took its number' {
	New-Scene
	$Server = New-Program 7
	$World.Asked = [Collections.Generic.List[string]]::new()
	function Assert-OllamaOwnedListener($Process, [int]$Port) { $World.Asked.Add("$($Process.Id) on $Port") }
	foreach ($Created in 1007, [long]1007) { Assert-OllamaModelProcess $Server $Created 11434 }
	foreach ($Created in '1007', $null, 1007.0, 0, -1, [long]0) { Assert-Refused { Assert-OllamaModelProcess $Server $Created 11434 } 'The originating server requires its typed native creation identity.' }
	foreach ($Created in 1, 1008) { Assert-Refused { Assert-OllamaModelProcess $Server $Created 11434 } 'The originating server PID was replaced by another process object.' }
	Assert-Equal @($World.Asked) @('7 on 11434', '7 on 11434') 'its port is looked at last'
}

Test-Case 'a script that borrows its checks starts no download, and gets them strict' {
	Assert-Equal $World.Loaded ''
	Assert-Refused { Assert-OllamaModelProcess ([pscustomobject]@{}) 1007 11434 } "The property 'Handle' cannot be found on this object. Verify that the property exists."
}

Complete-Test
