# tools/test/windows_scripts/test_ollama_model_download.ps1

# ==============================================================================
# MODULE: A Model Downloaded by Its Own Server
# DESCRIPTION:
# ollama-model-pull.ps1 run whole beside a running server: it asks that server
# alone, proves it before and after, names a proxy that would stop the download,
# and lets go of all it looked at.
# ==============================================================================

. (Join-Path $PSScriptRoot 'lib/world.ps1')
. (Join-Path $PSScriptRoot 'lib/windows_disk.ps1')
. (Join-Path $PSScriptRoot 'lib/ollama_files.ps1')
. (Join-Path $PSScriptRoot 'lib/ollama_runtime.ps1')

$World.Abandons = $false
$Pull = Get-RepoPath 'ai.package' 'src', 'windows', 'engine', 'ollama', 'ollama-model-pull.ps1'
$Runtime = 'fedcba9876543210fedcba9876543210'
$SignedFile = "$ManagedFolder\.runtime-$Runtime.json"

<#
.SYNOPSIS
Signs for a running server, with what a case changes of the receipt.
#>
function Set-Signed([hashtable]$Change = @{}) {
	$Signed = [ordered]@{ runtime_ticket = $Runtime; ticket = $Ticket; root_identity = $World.Receipt.root_identity; version_identity = $World.Receipt.stage_identity; manifest_sha256 = $World.Receipt.manifest_sha256; origin = 'http://127.0.0.1:11434'
		child_pid = 7; child_created_filetime = 1007; proxy_tunnel = 'open'; proxy_relay = 'not_applicable' }
	foreach ($Key in $Change.Keys) { $Signed[$Key] = $Change[$Key] }
	Write-WindowsFile $SignedFile ($Signed | ConvertTo-Json)
	$Native = 'Ergopti.Ollama.ManagedNative' -as [type]
	$Stream = $Native::OpenRegularFile($SignedFile, $false)
	$World.Identity = $Native::Identity($Stream.SafeFileHandle.DangerousGetHandle()); $Stream.Dispose()
}

<#
.SYNOPSIS
A published version whose server runs and answers on its port.
#>
function New-Server {
	New-Scene
	$World.Receipt = New-Version
	$World.Helper = Copy-Script 'ollama_managed_files.ps1'; $World.Launch = Copy-Script 'ollama-runtime-launch.ps1'
	Write-WindowsFile 'C:\app\serve.json' '{"schema_version":1,"serve_environment":{"OLLAMA_NO_CLOUD":"1"}}'
	[void](New-Program 7)
	$World.Child = New-Program 9; $World.Child.ExitCode = 4
	$World.Port = { & $Listen 7 }
	$World.Start = $null
	[Scene]::Starts = { param($Start) $World.Start = $Start; $World.Child }
	Set-Signed
}

<#
.SYNOPSIS
Runs the download; gives its status and its words.
#>
function Invoke-Pull([hashtable]$Change = @{}) {
	[Spoken]::Clear(); [Drive]::Calls.Clear()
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
	return @{ code = $Code; said = [Spoken]::Error().Trim() }
}
$Refused = 'Managed model pull refused: System.Management.Automation.RuntimeException'

Test-Case 'the model is asked of the running server, by the same version' {
	New-Server
	$Run = Invoke-Pull
	Assert-Equal @($Run.code, $Run.said) @(4, '') "the status is that of the download; $($World.Why)"
	$Start = $World.Start
	Assert-Equal @($Start.FileName, $Start.Arguments, $Start.EnvironmentVariables['OLLAMA_HOST'], $Start.EnvironmentVariables['OLLAMA_MODELS'], $Start.EnvironmentVariables['OLLAMA_NO_CLOUD']) @("$($World.Published.version_path)\ollama.exe", 'pull "qwen2.5:3b"', '127.0.0.1:11434', "$ManagedFolder\models", '1')
	Assert-Equal @([Scene]::Told) @('handle 7', 'handle 7', 'handle 7', "start $($Start.FileName) $($Start.Arguments)", 'handle 9', 'wait 9', 'handle 7', 'dispose 9', 'dispose 7') 'the server is proved before, and once more after'
	Assert-Equal @([Drive]::Calls | Where-Object { $_ -match '^(?:lease|erase|write|create)' }) @() 'it only looks: the server holds these files'
}

Test-Case 'a proxy that would stop the download is named instead of tried' {
	foreach ($Pair in @(@{ proxy_tunnel = 'windows_login' }, 3, 'Managed model pull refused: proxy_windows_login'), @(@{ proxy_tunnel = 'relay_refused'; proxy_relay = 'login_denied' }, 3, 'Managed model pull refused: proxy_relay login_denied'),
		@(@{ proxy_tunnel = 'relay_refused'; proxy_relay = 'Login denied' }, 1, $Refused), @(@{ proxy_tunnel = 'relay_refused'; proxy_relay = "a`n" }, 1, $Refused), @(@{ proxy_tunnel = 'relay_refused'; proxy_relay = '' }, 1, $Refused)) {
		New-Server
		Set-Signed $Pair[0]
		$Run = Invoke-Pull
		Assert-Equal @($Run.code, $Run.said, $World.Start) @($Pair[1], $Pair[2], $null) (Format-Value $Pair[0])
	}
	New-Server
	Set-Signed @{ proxy_tunnel = 'relay'; proxy_relay = 'required_ntlm' }
	Assert-Equal (Invoke-Pull).code 4 'a sign-in relay that works stops nothing'
}

Test-Case 'only the server that was signed for is asked' {
	foreach ($Change in @{ runtime_ticket = 'x' }, @{ ticket = 'x' }, @{ root_identity = 'x' }, @{ version_identity = 'x' }, @{ manifest_sha256 = 'x' }, @{ origin = 'http://127.0.0.1:11435' }, @{ child_created_filetime = 1008 }, @{ child_created_filetime = 0 }, @{ child_created_filetime = '1007' }) {
		New-Server
		Set-Signed $Change
		$Run = Invoke-Pull
		Assert-Equal @($Run.code, $Run.said, $World.Start) @(1, $Refused, $null) (Format-Value $Change)
	}
	foreach ($Pair in @(0, 1), @(1, 2)) {
		New-Server
		Set-Signed @{ child_created_filetime = $Pair[0] }
		Assert-Equal @((Invoke-Pull).code, @([Scene]::Told | Where-Object { $_ -eq 'handle 7' }).Count) @(1, $Pair[1]) "Windows is asked for the start of a process only when $($Pair[0]) may be one"
	}
	New-Server
	Set-Signed @{ child_pid = 8 }
	Assert-Equal @((Invoke-Pull).code, $World.Start) @(1, $null) 'a server that is gone'
	New-Server
	$World.Port = { & $Listen 8 }
	Assert-Equal @((Invoke-Pull).code, $World.Start) @(1, $null) 'a port another program holds'
}

Test-Case 'a server that changed meanwhile fails the download' {
	foreach ($At in 2, 3) {
		New-Server
		$World.At = $At
		$World.Port = { & $Listen $(if ($World.Glances -ge $World.At) { 8 } else { 7 }) }
		$Run = Invoke-Pull
		Assert-Equal @($Run.code, $Run.said, ($null -eq $World.Start)) @(1, $Refused, ($At -eq 2)) "changed at look $At"
	}
	New-Server
	[Scene]::Members.Enqueue(1); [Scene]::Members.Enqueue(2); [Scene]::Members.Enqueue(1)
	Assert-Equal @((Invoke-Pull).code, $World.Slept) @(4, '50 ') 'what the download started is waited for'
}

Test-Case 'nothing is asked unless all is as it was admitted' {
	foreach ($Change in @{ ManagedHelperSha256 = '0' * 64 }, @{ ManagedHelperSha256 = 'x' }, @{ ManagedHelperPath = 'app\a.ps1' }, @{ RuntimeLauncherSha256 = '0' * 64 }, @{ ServeEnvironmentSha256 = '0' * 64 }, @{ RootIdentity = 'x' }, @{ StageIdentity = 'x' }, @{ ManifestSha256 = '0' * 64 }, @{ RuntimeTicket = 'x' }, @{ RuntimeTicket = "$Runtime`n" },
		@{ ReadyFileIdentity = 'x' }, @{ ReadyImageSha256 = '0' * 64 }, @{ Model = 'a b' }, @{ Model = '-a' }, @{ Model = 'a"' }, @{ Model = "a`n" }) {
		New-Server
		$Run = Invoke-Pull $Change
		Assert-Equal @($Run.code, $Run.said, $World.Start) @(1, $Refused, $null) (Format-Value $Change)
		if ($Change.Contains('Model')) { Assert-Equal @([Drive]::Calls) @() 'and nothing is even looked at' }
	}
	New-Server
	Assert-Equal (Invoke-Pull @{ ManagedHelperPath = 'C:\app\absent.ps1'; ManagedHelperSha256 = 'x' }).said $Refused 'what is no digest is refused before the file is looked for'
	New-Server
	[void](Invoke-Pull @{ ManagedRoot = "$ManagedFolder-gone" })
	Assert-Equal @($LASTEXITCODE, @([Drive]::Calls | Where-Object { $_ -match 'create' }), [System.IO.Directory]::Exists([Drive]::At("$ManagedFolder-gone"))) @(1, @(), $false) 'a folder that is gone is not made again'
	New-Server
	$Bytes = [System.Text.Encoding]::UTF8.GetBytes("# ?`n") + [System.IO.File]::ReadAllBytes([Drive]::At('C:\app\ollama_managed_files.ps1')); $Bytes[2] = 0xff
	[System.IO.File]::WriteAllBytes([Drive]::At('C:\app\ollama_managed_files.ps1'), $Bytes)
	Assert-Equal @((Invoke-Pull @{ ManagedHelperSha256 = Get-FileDigest 'C:\app\ollama_managed_files.ps1' }).code, ($World.Why -match 'Unable to translate bytes \[FF\]')) @(1, $true) 'a letter that is not UTF-8'
	New-Server
	[System.IO.File]::WriteAllBytes([Drive]::At('C:\app\ollama_managed_files.ps1'), [byte[]]@(0xef, 0xbb, 0xbf) + [System.IO.File]::ReadAllBytes([Drive]::At('C:\app\ollama_managed_files.ps1')))
	Assert-Equal @((Invoke-Pull @{ ManagedHelperSha256 = Get-FileDigest 'C:\app\ollama_managed_files.ps1' }).code, $World.Start) @(1, $null) 'nor a mark the build never writes'
	New-Server; Set-Signed
	$Signed = [System.IO.File]::ReadAllText([Drive]::At($SignedFile)) | ConvertFrom-Json; $Signed.PSObject.Properties.Remove('proxy_tunnel'); Write-WindowsFile $SignedFile ($Signed | ConvertTo-Json)
	Assert-Equal @((Invoke-Pull).code, $World.Start) @(1, $null) 'a receipt that misses a part'
	New-Server
	[Scene]::Members.Enqueue(2)
	Assert-Equal @((Invoke-Pull).code, $World.Start) @(1, $null) 'beside another program of the job'
	New-Server
	Write-WindowsFile 'C:\app\ollama-runtime-launch.ps1' "'no function'"
	Assert-Equal @((Invoke-Pull @{ RuntimeLauncherSha256 = Get-FileDigest 'C:\app\ollama-runtime-launch.ps1' }).code, ($World.Why -match 'exposes no native library functions')) @(1, $true)
	Write-WindowsFile 'C:\app\ollama-runtime-launch.ps1' 'if ('
	Assert-Equal @((Invoke-Pull @{ RuntimeLauncherSha256 = Get-FileDigest 'C:\app\ollama-runtime-launch.ps1' }).code, ($World.Why -match 'cannot be parsed')) @(1, $true)
}

Test-Case 'a model name is one word of a command, for a port that exists' {
	$Mandatory = @{}
	foreach ($Name in 'ManagedHelperPath', 'ManagedHelperSha256', 'RuntimeLauncherPath', 'RuntimeLauncherSha256', 'ServeEnvironmentPath', 'ServeEnvironmentSha256', 'ManagedRoot', 'RootIdentity', 'PublishedPath', 'StageIdentity', 'TicketId', 'ManifestSha256', 'RuntimeTicket', 'ReadyFileIdentity', 'ReadyImageSha256', 'Model') { $Mandatory[$Name] = 'x' }
	[Spoken]::Clear(); $global:LASTEXITCODE = 0
	. $Pull @Mandatory -Port 1
	Assert-Equal @([Spoken]::Error(), $LASTEXITCODE) @('', 0) 'read for its rules, it does nothing'
	function New-OllamaRuntimeStart { return [pscustomobject]@{ Arguments = '' } }
	foreach ($Port in 1, 65535) { Assert-Equal (New-OllamaModelStart 'x' 'm' $Port 'a/b_c.d-e:f' @{}).Arguments 'pull "a/b_c.d-e:f"' }
	foreach ($Wrong in @(0, 'a'), @(65536, 'a'), @(1, ''), @(1, 'a b'), @(1, "a`n"), @(1, '/a')) { Assert-Refused { New-OllamaModelStart 'x' 'm' $Wrong[0] $Wrong[1] @{} } 'The model child requires a canonical literal request.' }
}

Test-Case 'a version Windows does not let go is no good end' {
	New-Server
	[Drive]::Refuse('close', $World.Published.version_path, -1, 6)
	$World.Abandons = $true
	try { $Run = Invoke-Pull } finally { $World.Abandons = $false }
	Assert-Equal @($Run.code, $Run.said) @(1, $Refused)
}

Test-Case 'the download brings the rules it was given, and nothing else' {
	New-Server
	Write-WindowsFile 'C:\app\ollama-runtime-launch.ps1' ([System.IO.File]::ReadAllText([Drive]::At('C:\app\ollama-runtime-launch.ps1')) + "`nfunction Initialize-OllamaRuntimeObservation(`$Folder) { `$World.Native = `$Folder }`n")
	$World.Native = $null
	Assert-Equal @((Invoke-Pull @{ RuntimeLauncherSha256 = Get-FileDigest 'C:\app\ollama-runtime-launch.ps1' }).code, $World.Native) @(4, 'C:\app') 'the native half beside the launcher is asked for'
	New-Server
	foreach ($Name in 'Open-OllamaManagedRoot', 'Open-OllamaPreparedStage', 'Read-OllamaJsonStream') { Remove-Item "Function:$Name" }
	Assert-Equal (Invoke-Pull).code 4 $World.Why
}

Complete-Test
