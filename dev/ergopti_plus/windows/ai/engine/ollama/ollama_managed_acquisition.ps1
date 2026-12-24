# ai/engine/ollama/ollama_managed_acquisition.ps1
# Library-only finite archive acquisition over the canonical authenticated owner.
# Load verified managed-files, updater-download and network-route owners first.
Set-StrictMode -Version Latest

function New-OllamaOwnedCurlCapture($Wal, [string]$Stage, $Directories) {
	$relative = 'curl.' + [Guid]::NewGuid().ToString('N')
	Add-OllamaCreationRecord $Wal 'directory-intent' $relative ''
	$path = [IO.Path]::Combine($Stage, $relative)
	[Ergopti.Ollama.ManagedNative]::CreateProtectedDirectory($path, (New-OllamaPrivateSecurity).GetSecurityDescriptorBinaryForm())
	$handle = [Ergopti.Ollama.ManagedNative]::OpenDirectory($path, $false)
	$Directories.Add($relative, $handle)
	Add-OllamaCreationRecord $Wal 'directory-owned' $relative ([Ergopti.Ollama.ManagedNative]::Identity($handle))
	foreach ($name in @('artifact.bin', 'headers.bin')) {
		$owned = New-OllamaExtractedFile $Wal $Stage ($relative + '/' + $name)
		try { $owned.stream.Flush($true) } finally { $owned.stream.Dispose() }
	}
	return $path
}

# The native transfer writes the archive into its capture file and returns only
# once the body is complete, so the install window had a step text and no bar.
# A watcher runspace reads the capture's length meanwhile and prints one transfer
# line at each new whole percentage: at most 101 short lines, far below the task's
# output ceiling, and never the last line, which stays the receipt. The length
# only grows (a failover, a redirect or a new attempt restarts at zero bytes), and
# the printed percentage never goes back. $Transfer.held counts the bytes an
# interrupted transfer already kept.
function Start-OllamaArchiveProgress([string]$Path, [int64]$Total, [int]$IntervalMs, [IO.TextWriter]$Writer, [hashtable]$Transfer = @{ held = [int64]0 }) {
	if ($Path -cnotmatch '^[A-Za-z]:\\' -or $Total -le 0 -or $IntervalMs -le 0 -or $null -eq $Writer) {
		throw 'Archive progress requires its capture, pinned size and interval.'
	}
	$stop = [Threading.ManualResetEvent]::new($false)
	$shell = [PowerShell]::Create()
	try {
		$null = $shell.AddScript({
			param($Path, $Total, $IntervalMs, $Stop, $Writer, $Transfer)
			Set-StrictMode -Version Latest
			$ErrorActionPreference = 'Stop'
			$told = -1
			while ($true) {
				# A failed property reads as $null here: a missing capture would
				# print an empty size instead of stopping.
				$capture = [IO.FileInfo]::new($Path)
				if (-not $capture.Exists) { throw 'The archive capture is missing.' }
				$bytes = [int64]$capture.Length + [int64]$Transfer.held
				$percent = [int][Math]::Min(100, [Math]::Floor($bytes * 100 / $Total))
				if ($percent -gt $told) {
					$told = $percent
					$Writer.WriteLine('{"phase":"transfer","bytes":' + $bytes + ',"total":' + $Total + '}')
					$Writer.Flush()
				}
				if ($Stop.WaitOne($IntervalMs)) { return }
			}
		}).AddArgument($Path).AddArgument($Total).AddArgument($IntervalMs).AddArgument($stop).AddArgument($Writer).AddArgument($Transfer)
		return @{ shell = $shell; stop = $stop; handle = $shell.BeginInvoke() }
	} catch { $shell.Dispose(); $stop.Dispose(); throw }
}

# The bar is a display: a failed watcher is reported, never the download's failure.
function Stop-OllamaArchiveProgress($Watcher) {
	if ($null -eq $Watcher) { return }
	try {
		$null = $Watcher.stop.Set()
		$Watcher.shell.EndInvoke($Watcher.handle)
		if ($Watcher.shell.HadErrors) {
			[Console]::Error.WriteLine('Archive progress watcher stopped: ' + $Watcher.shell.Streams.Error[0].Exception.Message)
		}
	} catch { [Console]::Error.WriteLine('Archive progress watcher stopped: ' + $_.Exception.Message) }
	finally { $Watcher.shell.Dispose(); $Watcher.stop.Dispose() }
}

function Invoke-OllamaManagedArchiveDownload {
	param($Root, $Source, [string]$Ticket, [int]$ConnectTimeoutMs,
		[int]$DeadlineMs, [int64]$StartedTick, [string]$PolicyPath,
		[string]$DefaultsPath, [int]$ProgressIntervalMs, [scriptblock]$ReadConfig = $null,
		[scriptblock]$ReadEnvironment = $null)
	if ($Ticket -cnotmatch '^[0-9a-f]{32}\z' -or $Source.stream -isnot [IO.Stream] -or
		-not $Source.stream.CanRead -or $ConnectTimeoutMs -le 0 -or
		$DeadlineMs -le 0 -or $StartedTick -le 0 -or $ProgressIntervalMs -le 0) { throw 'Managed archive acquisition requires its original source and clock.' }
	$state = @{ Stage = 'file_create'; Reason = 'download'; Receipt = @{};
		CleanupDebt = @(); NativeCleanupDebt = $false; PacFallbackStage = '';
		Transfer = [hashtable]::Synchronized(@{ held = [int64]0 }) }
	$null = Get-ErgoptiUpdaterRemainingMilliseconds $StartedTick $DeadlineMs $state
	$stagePath = [IO.Path]::Combine($Root.path, '.stage-' + $Ticket)
	$drive = [IO.DriveInfo]::new([IO.Path]::GetPathRoot($stagePath))
	# 0x80070070 is ERROR_DISK_FULL: the evidence names a full disk (OLL-04).
	if ($drive.AvailableFreeSpace -lt $Source.pin.bytes) {
		$full = [IO.IOException]::new('The pinned archive does not fit its private target volume.', -2147024784)
		$full.Data['ollama_failure_stage'] = $state.Stage
		$full.Data['ollama_failure_reason'] = $state.Reason
		throw $full
	}
	$wal = Begin-OllamaCreationWal $Root $Source $Ticket
	$stageHandle = [IntPtr]::Zero
	$directories = [ordered]@{}
	$capture = @{ output_owner = $null }
	$primaryFailure = $null
	try {
		$construction = Get-OllamaCreationReceipt $wal
		$construction.phase = 'creation-owned'
		# The invoking physical CLI owns the UTF-8 stream and its initial BOM.
		[Console]::Out.WriteLine(($construction | ConvertTo-Json -Compress))
		Add-OllamaCreationRecord $wal 'stage-intent' '' ''
		[Ergopti.Ollama.ManagedNative]::CreateProtectedDirectory($stagePath, (New-OllamaPrivateSecurity).GetSecurityDescriptorBinaryForm())
		$stageHandle = [Ergopti.Ollama.ManagedNative]::OpenDirectory($stagePath, $true)
		$stageIdentity = [Ergopti.Ollama.ManagedNative]::Identity($stageHandle)
		Add-OllamaCreationRecord $wal 'stage-owned' '' $stageIdentity
		$state.OwnedCaptureDirectory = New-OllamaOwnedCurlCapture $wal $stagePath $directories
		$destination = [IO.Path]::Combine($stagePath, $Source.pin.filename)
		$factory = {
			param($Path, $Size)
			if ($Path -cne $destination -or $Size -ne $Source.pin.bytes) { throw 'The captured archive output request changed.' }
			$null = Get-ErgoptiUpdaterRemainingMilliseconds $StartedTick $DeadlineMs $state
			$capture.output_owner = New-OllamaExtractedFile $wal $stagePath $Source.pin.filename
			$capture.output_owner.is_current = {
				param($Owner)
				return $Source.stream.CanRead -and
					[Ergopti.Ollama.ManagedNative]::Identity($stageHandle) -ceq $stageIdentity -and
					[Ergopti.Ollama.ManagedNative]::Identity($Owner.stream.SafeFileHandle.DangerousGetHandle()) -ceq $Owner.identity
			}
			return $capture.output_owner
		}
		$resolver = {
			param($DestinationUrl, $RemainingMs)
			return Resolve-ErgoptiNativeNetworkRoutes $DestinationUrl $RemainingMs $ReadConfig $ReadEnvironment $PolicyPath $DefaultsPath
		}
		$progress = Start-OllamaArchiveProgress ([IO.Path]::Combine($state.OwnedCaptureDirectory, 'artifact.bin')) $Source.pin.bytes $ProgressIntervalMs ([Console]::Out) $state.Transfer
		try {
			$bytes = Invoke-ErgoptiUpdaterArtifactDownload ([Uri]$Source.url) $destination $ConnectTimeoutMs $state $resolver $DeadlineMs $StartedTick $Source.pin.bytes $PolicyPath $DefaultsPath $ReadEnvironment $factory
		} finally { Stop-OllamaArchiveProgress $progress }
		# The native copy owner has closed its output. Reacquire the exact file,
		# reject a replaced object, and consume all bytes under the read lease.
		$read = Open-OllamaReadFile $destination
		try {
			if ($null -eq $capture.output_owner -or $bytes -ne $Source.pin.bytes -or
				[Ergopti.Ollama.ManagedNative]::Identity($read.SafeFileHandle.DangerousGetHandle()) -cne $capture.output_owner.identity -or
				$read.Length -ne $Source.pin.bytes -or (Get-OllamaStreamHash $read) -cne $Source.pin.sha256) {
				$state.Reason = 'verify'
				throw 'The complete acquired archive differs from its original identity or pin.'
			}
		} finally { $read.Dispose() }
		$null = Get-ErgoptiUpdaterRemainingMilliseconds $StartedTick $DeadlineMs $state
		$receipt = Get-OllamaCreationReceipt $wal
		return [ordered]@{ ok = $true; phase = 'downloaded'; ticket = $Ticket;
			root_identity = $Root.identity; stage_identity = $stageIdentity;
			archive_identity = $capture.output_owner.identity; archive = $destination;
			bytes = $bytes; sha256 = $Source.pin.sha256; pac_fallback_stage = $state.PacFallbackStage;
			creation_wal_identity = $receipt.creation_wal_identity;
			creation_wal_sha256 = $receipt.creation_wal_sha256 }
	} catch {
		$failure = $_
		$primaryFailure = $failure
		# Where the transfer stopped, for the entry's evidence line (OLL-05).
		$failure.Exception.Data['ollama_failure_stage'] = $state.Stage
		$failure.Exception.Data['ollama_failure_reason'] = $state.Reason
		# The transfer's own typed receipt (WinHTTP or .NET fields of
		# managed_network.json), which the driver classifies with the
		# managed-network contract: a missing network is no fault.
		if ($state.Receipt -is [hashtable] -and $state.Receipt.Count -ne 0) {
			$failure.Exception.Data['ollama_network_receipt'] = $state.Receipt
		}
		try { $failure.Exception.Data['ollama_creation_receipt'] = Get-OllamaCreationReceipt $wal }
		catch { [Console]::Error.WriteLine('Archive refusal cannot prove its final creation journal image.') }
		throw $failure.Exception
	} finally {
		# Capture files are WAL-owned; the curl owner never recursively removes them.
		# Only later exact cleanup_partial may retire these retained file debts.
		$closeFailure = $null
		$finalReceipt = $null
		try { $finalReceipt = Get-OllamaCreationReceipt $wal }
		catch { $closeFailure = $_ }
		foreach ($key in @($directories.Keys)) {
			try {
				if (-not [Ergopti.Ollama.ManagedNative]::CloseHandle($directories[$key])) { throw 'Archive capture retains exact directory close debt.' }
				$directories.Remove($key)
			} catch { if ($null -eq $closeFailure) { $closeFailure = $_ } }
		}
		try { $wal.stream.Dispose() } catch { if ($null -eq $closeFailure) { $closeFailure = $_ } }
		try {
			if ($stageHandle -ne [IntPtr]::Zero -and -not [Ergopti.Ollama.ManagedNative]::CloseHandle($stageHandle)) { throw 'Archive acquisition retains exact stage close debt.' }
		} catch { if ($null -eq $closeFailure) { $closeFailure = $_ } }
		# Expiry rejects forward success after hashing and physical closure. It never
		# prevents exact cleanup, nor hides an earlier native/file refusal.
		if ($null -eq $primaryFailure -and $null -eq $closeFailure) {
			try { $null = Get-ErgoptiUpdaterRemainingMilliseconds $StartedTick $DeadlineMs $state }
			catch { $closeFailure = $_ }
		}
		if ($null -ne $closeFailure) {
			if ($null -ne $finalReceipt) { $closeFailure.Exception.Data['ollama_creation_receipt'] = $finalReceipt }
			if ($null -eq $primaryFailure) { throw $closeFailure.Exception }
			$primaryFailure.Exception.Data['ollama_cleanup_pending'] = $true
			[Console]::Error.WriteLine('Archive cleanup retains exact physical debt.')
		}
	}
}
