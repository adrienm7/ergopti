# apps/ergoptia/src/windows/vendor/ergopti_uninstall.ps1
#
# Removes only the confirmed portable executable, after terminal authorization
# and the exact inherited parent handle have both completed. Personal data and
# the shared runtime cache are retained, unless the user chose to erase
# everything (-EraseData): then, once the executable is gone, each named data
# folder that is a real directory named after the application is deleted, and
# every folder refused or left behind is reported.

param(
	[switch]$LibraryOnly,
	[Int64]$ParentHandle,
	[string]$ReadyName,
	[string]$CommitName,
	[string]$Executable,
	[string]$ExpectedHash,
	[string]$FailureTitle,
	[string]$FailureText,
	[switch]$EraseData,
	[string]$DataFolders,
	[string]$AppFolderNames,
	[string]$EraseIncompleteText
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
# Framework assemblies are loaded by strong name: loading them through the
# type compiler cmdlet counts toward the antivirus surface of the exe
# (tools/ci/security/windows-exe-av-surface.json) although nothing is compiled.
$FormsAssembly = 'System.Windows.Forms, Version=4.0.0.0, Culture=neutral, PublicKeyToken=b77a5c561934e089'
$VisualBasicAssembly = 'Microsoft.VisualBasic, Version=10.0.0.0, Culture=neutral, PublicKeyToken=b03f5f7f11d50a3a'

function Get-ErgoptiExecutableHash {
	param([string]$Path)
	$stream = [IO.File]::OpenRead($Path)
	$algorithm = [Security.Cryptography.SHA256]::Create()
	try { return [BitConverter]::ToString($algorithm.ComputeHash($stream)).Replace('-', '').ToLowerInvariant() }
	finally { $algorithm.Dispose(); $stream.Dispose() }
}

function Assert-ErgoptiRemovalTarget {
	param([string]$Path, [string]$Hash)
	if (-not [IO.Path]::IsPathRooted($Path) -or [IO.Path]::GetExtension($Path) -ne '.exe' -or $Hash -notmatch '^[0-9a-fA-F]{64}$') {
		throw 'Invalid executable removal identity.'
	}
	$item = Get-Item -LiteralPath $Path -Force
	if ($item -is [IO.DirectoryInfo]) { throw 'The removal target is not a file.' }
	$cursor = $item
	while ($null -ne $cursor) {
		if (($cursor.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) {
			throw 'The executable path crosses a reparse point.'
		}
		if (($cursor -is [IO.DirectoryInfo]) -and (Test-Path -LiteralPath (Join-Path $cursor.FullName '.git'))) {
			throw 'Refusing an executable inside a source checkout.'
		}
		if ($cursor -is [IO.DirectoryInfo]) { $cursor = $cursor.Parent } else { $cursor = $cursor.Directory }
	}
	if ((Get-ErgoptiExecutableHash $Path) -ne $Hash) {
		throw 'The executable changed after confirmation.'
	}
}

function Get-ErgoptiFileIdentity {
	param([IO.FileStream]$Stream)
	# The volume serial and file index of the open object, which no rename or
	# replacement of a name can fake. The stock Windows 5.1 shell has no public
	# reader; its own hard-link code calls GetFileInformationByHandle, and the
	# bundled scripts may not declare P/Invoke (tools/ci/security/windows-exe-av-surface.json).
	$owner = [Management.Automation.PSObject].Assembly.GetType(
		'Microsoft.PowerShell.Commands.InternalSymbolicLinkLinkCodeMethods', $true)
	$reader = $owner.GetMethod('GetFileInformationByHandle', [Reflection.BindingFlags]'Static,Public,NonPublic')
	if ($null -eq $reader) { throw 'The file identity reader is unavailable.' }
	$arguments = @($Stream.SafeFileHandle.DangerousGetHandle(),
		[Activator]::CreateInstance($reader.GetParameters()[1].ParameterType.GetElementType()))
	if (-not $reader.Invoke($null, $arguments)) { throw 'The file identity could not be read.' }
	$information = $arguments[1]
	return '{0:x8}:{1:x8}{2:x8}' -f $information.VolumeSerialNumber, $information.FileIndexHigh, $information.FileIndexLow
}

function Open-ErgoptiFileAnchor {
	param([string]$Path)
	# Attribute access only: Windows applies no sharing check to such a handle,
	# so it blocks no reader, writer, rename or recycle, and it keeps the object
	# (so its file index) alive while it is open.
	return New-Object IO.FileStream($Path, [IO.FileMode]::Open,
		[Security.AccessControl.FileSystemRights]'ReadAttributes, Synchronize', [IO.FileShare]'ReadWrite, Delete',
		4096, [IO.FileOptions]::None)
}

function Get-ErgoptiRecycleBinFolder {
	param([string]$Path)
	$user = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
	return Join-Path ([IO.Path]::GetPathRoot([IO.Path]::GetFullPath($Path))) ('$Recycle.Bin\' + $user)
}

# The recycled entry ($R...) whose identity is Identity, or $null.
function Find-ErgoptiRecycledIdentity {
	param([string]$Bin, [string]$Identity)
	if (-not (Test-Path -LiteralPath $Bin -PathType Container)) { return $null }
	# The shell names a recycled file $R<id><extension>, beside its $I record.
	foreach ($entry in Get-ChildItem -LiteralPath $Bin -Force -File -Filter '$R*') {
		try { $candidate = Open-ErgoptiFileAnchor $entry.FullName }
		catch [UnauthorizedAccessException], [IO.IOException] {
			Write-Warning "Recycle Bin entry $($entry.Name) could not be compared: $($_.Exception.Message)"
			continue
		}
		try { if ((Get-ErgoptiFileIdentity $candidate) -eq $Identity) { return $entry.FullName } }
		finally { $candidate.Dispose() }
	}
	return $null
}

# A refused recycle removed nothing, and the user is told so: the application must
# still be there under its own name. Only that very file is renamed back, and never
# over another one that took the name meanwhile.
function Restore-ErgoptiQuarantinedName {
	param([string]$Quarantine, [string]$Path, [string]$Identity)
	if (-not (Test-Path -LiteralPath $Quarantine) -or (Test-Path -LiteralPath $Path)) { return }
	try {
		$held = Open-ErgoptiFileAnchor $Quarantine
		try { $ours = (Get-ErgoptiFileIdentity $held) -eq $Identity } finally { $held.Dispose() }
		if ($ours) { [IO.File]::Move($Quarantine, $Path) }
	} catch { [Console]::Error.WriteLine("The application stays at ${Quarantine}: $($_.Exception.Message)") }
}

function Invoke-ErgoptiRemoval {
	param([string]$Path, [string]$Hash, [scriptblock]$Authorize, [scriptblock]$WaitOwner, [scriptblock]$Recycle,
		[scriptblock]$Unregister = {}, [scriptblock]$Locate = { param($Item, $Identity)
			Find-ErgoptiRecycledIdentity (Get-ErgoptiRecycleBinFolder $Item) $Identity }, [scriptblock]$Released = {})
	Assert-ErgoptiRemovalTarget $Path $Hash
	if (-not (& $Authorize)) { return $false }
	if (-not (& $WaitOwner)) { throw 'The application did not finish shutting down.' }
	# The last check and the unregistration run under a handle that denies write,
	# rename and delete: a pathname hash alone left the shortcut work, which takes
	# COM calls, free to swap the image that the recycle then selected. Windows
	# cannot recycle a pinned file, so the pin must end before the recycle; the
	# identity read under it (volume serial and file index) then follows the
	# exact object through its quarantine name into the Recycle Bin.
	$anchor = $null
	try {
		$pin = [IO.File]::Open($Path, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::Read)
		try {
			Assert-ErgoptiRemovalTarget $Path $Hash
			$identity = Get-ErgoptiFileIdentity $pin
			& $Unregister $Path
			# Opened under the pin, so it is the pinned object: it keeps that file
			# index from being reused by another file until the end.
			$anchor = Open-ErgoptiFileAnchor $Path
			if ((Get-ErgoptiFileIdentity $anchor) -ne $identity) { throw 'The executable changed under its pin.' }
		} finally { $pin.Dispose() }
		& $Released $Path
		# A fresh unguessable name in the same directory: the recycle selects this
		# name, never the published one another program may recreate.
		$quarantine = Join-Path ([IO.Path]::GetDirectoryName($Path)) (
			'.ergopti-uninstall-' + [guid]::NewGuid().ToString('N') + '.exe')
		[IO.File]::Move($Path, $quarantine)
		$check = Open-ErgoptiFileAnchor $quarantine
		try { $quarantined = (Get-ErgoptiFileIdentity $check) -eq $identity } finally { $check.Dispose() }
		if (-not $quarantined) {
			# The name was replaced between the pin and the rename: hand the foreign
			# file its name back and recycle nothing.
			[IO.File]::Move($quarantine, $Path)
			throw 'The executable was replaced before its quarantine; nothing was recycled.'
		}
		try {
			& $Recycle $quarantine
			if (Test-Path -LiteralPath $quarantine) { throw 'The quarantined executable was not recycled.' }
		} catch {
			$refusal = $_
			Restore-ErgoptiQuarantinedName $quarantine $Path $identity
			throw $refusal
		}
		if ($null -eq (& $Locate $quarantine $identity)) {
			throw 'The recycled file is not the confirmed executable; check the Recycle Bin.'
		}
	} finally { if ($null -ne $anchor) { $anchor.Dispose() } }
	return $true
}

function Remove-ErgoptiStartupShortcut {
	param([string]$ExecutablePath, [string]$ShortcutPath)
	if (-not (Test-Path -LiteralPath $ShortcutPath)) { return }
	$entry = Get-Item -LiteralPath $ShortcutPath -Force
	if ($entry.Attributes -band [IO.FileAttributes]::ReparsePoint) {
		Write-Warning 'Linked startup entry retained.'
		return
	}
	$shell = New-Object -ComObject WScript.Shell
	$link = $null
	try {
		$link = $shell.CreateShortcut($ShortcutPath)
		$actualTarget = $link.TargetPath
		# Normalize both paths through the Shell, including 8.3 directory names.
		# The Shell setter keeps "." and ".." segments verbatim, so the path is
		# made canonical first. This object is never saved: the on-disk shortcut
		# remains untouched.
		$link.TargetPath = [IO.Path]::GetFullPath($ExecutablePath)
		if ($actualTarget -ne $link.TargetPath -or $link.Arguments -ne '') {
			Write-Warning 'Foreign startup entry retained.'
			return
		}
	} finally {
		if ($null -ne $link) { [void][Runtime.InteropServices.Marshal]::ReleaseComObject($link) }
		[void][Runtime.InteropServices.Marshal]::ReleaseComObject($shell)
	}
	Remove-Item -LiteralPath $ShortcutPath
}

# The login owner accepts exact manual shortcut names as well as the canonical
# filename. Removal must inspect the complete folder before retiring the image.
function Remove-ErgoptiStartupShortcuts {
	param([string]$ExecutablePath, [string]$StartupFolder)
	if ([string]::IsNullOrEmpty($StartupFolder)) { return }
	try { $folder = Get-Item -LiteralPath $StartupFolder -Force -ErrorAction Stop }
	catch [System.Management.Automation.ItemNotFoundException] { return }
	if (-not $folder.PSIsContainer) { throw 'The Startup path is not a directory.' }
	foreach ($entry in Get-ChildItem -LiteralPath $StartupFolder -Force) {
		if ($entry.PSIsContainer -or $entry.Extension -ne '.lnk') { continue }
		Remove-ErgoptiStartupShortcut $ExecutablePath $entry.FullName
	}
}

# Deletes a real directory tree without following any link inside it. The
# recursive [IO.Directory]::Delete of the .NET Framework this worker runs on
# calls DeleteVolumeMountPoint on every junction it meets; a plain junction
# refuses it with "The parameter is incorrect", and the delete unlinks the
# junction yet throws before removing the folder, which then survives the
# erasure. Each link is removed here as a link: a non-recursive delete removes
# the reparse point itself, never the folder it targets.
function Remove-ErgoptiTreeWithoutLinks {
	param([string]$Folder)
	foreach ($entry in [IO.Directory]::GetFileSystemEntries($Folder)) {
		$attributes = [IO.File]::GetAttributes($entry)
		$isDirectory = ($attributes -band [IO.FileAttributes]::Directory) -ne 0
		if (($attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) {
			if ($isDirectory) { [IO.Directory]::Delete($entry, $false) } else { [IO.File]::Delete($entry) }
		} elseif ($isDirectory) {
			Remove-ErgoptiTreeWithoutLinks $entry
		} else {
			[IO.File]::Delete($entry)
		}
	}
	[IO.Directory]::Delete($Folder, $false)
}

# Deletes the data folders of the erase-everything choice. A folder is deleted
# only when it is an absolute, normalized path below a parent, named after the
# application (current or former name), and a real directory, never a link: a
# configuration folder the user moved to a folder of another name is reported,
# not emptied. A link met inside is removed as a link, never followed
# (Remove-ErgoptiTreeWithoutLinks). Returns every folder that is still there.
function Remove-ErgoptiDataFolders {
	param([string[]]$Folders, [string[]]$Names)
	$remaining = New-Object Collections.Generic.List[string]
	foreach ($folder in $Folders) {
		if ([string]::IsNullOrEmpty($folder)) { continue }
		try {
			$admitted = [IO.Path]::IsPathRooted($folder) -and
				([IO.Path]::GetFullPath($folder).TrimEnd('\') -eq $folder) -and
				($null -ne [IO.Path]::GetDirectoryName($folder)) -and
				(@($Names | Where-Object { $_ -and ($_ -ieq [IO.Path]::GetFileName($folder)) }).Count -gt 0)
		} catch { $admitted = $false }
		if (-not $admitted) { $remaining.Add($folder); continue }
		if (-not [IO.Directory]::Exists($folder)) {
			if ([IO.File]::Exists($folder)) { $remaining.Add($folder) }
			continue
		}
		try {
			$item = Get-Item -LiteralPath $folder -Force
			if (($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { $remaining.Add($folder); continue }
			Remove-ErgoptiTreeWithoutLinks $folder
		} catch {
			[Console]::Error.WriteLine("Data folder not erased: $($_.Exception.Message)")
		}
		if ([IO.Directory]::Exists($folder)) { $remaining.Add($folder) }
	}
	return ,$remaining.ToArray()
}

if ($LibraryOnly) { return }

$ready = $null
$commit = $null
$parent = $null
try {
	if ($ParentHandle -le 0) { throw 'An exact parent process handle is required.' }
	$ready = [Threading.EventWaitHandle]::OpenExisting($ReadyName)
	$commit = [Threading.EventWaitHandle]::OpenExisting($CommitName)
	$parent = [Threading.EventWaitHandle]::new($false, [Threading.EventResetMode]::ManualReset)
	$oldHandle = $parent.SafeWaitHandle
	$parent.SafeWaitHandle = [Microsoft.Win32.SafeHandles.SafeWaitHandle]::new([IntPtr]$ParentHandle, $true)
	$oldHandle.Dispose()
	[void][Reflection.Assembly]::Load($VisualBasicAssembly)
	$authorize = {
		[void]$ready.Set()
		# Parent exit, timeout or a crash without COMMIT never authorizes removal.
		return [Threading.WaitHandle]::WaitAny([Threading.WaitHandle[]]@($commit, $parent), 60000) -eq 0
	}
	$waitOwner = { return $parent.WaitOne(60000) }
	$recycle = {
		param($Path)
		[Microsoft.VisualBasic.FileIO.FileSystem]::DeleteFile($Path,
			[Microsoft.VisualBasic.FileIO.UIOption]::OnlyErrorDialogs,
			[Microsoft.VisualBasic.FileIO.RecycleOption]::SendToRecycleBin,
			[Microsoft.VisualBasic.FileIO.UICancelOption]::ThrowException)
	}
	$unregister = {
		param($Path)
		Remove-ErgoptiStartupShortcuts $Path ([Environment]::GetFolderPath('Startup'))
	}
	$removed = Invoke-ErgoptiRemoval $Executable $ExpectedHash $authorize $waitOwner $recycle $unregister
	if ($removed -and $EraseData) {
		# Out of every folder about to go, so the working directory never holds one open.
		Set-Location -LiteralPath ([IO.Path]::GetTempPath())
		[Environment]::CurrentDirectory = [IO.Path]::GetTempPath()
		$remaining = Remove-ErgoptiDataFolders ($DataFolders -split '\|') ($AppFolderNames -split '\|')
		if ($remaining.Count -gt 0) {
			# The executable is gone: name what is left so it can be removed by hand.
			[void][Reflection.Assembly]::Load($FormsAssembly)
			[void][Windows.Forms.MessageBox]::Show($EraseIncompleteText.Replace('{1}', ($remaining -join "`n")), $FailureTitle)
			exit 1
		}
	}
} catch {
	[Console]::Error.WriteLine($_.Exception.Message)
	[void][Reflection.Assembly]::Load($FormsAssembly)
	[void][Windows.Forms.MessageBox]::Show($FailureText, $FailureTitle)
	exit 1
} finally {
	foreach ($handle in @($parent, $commit, $ready)) { if ($null -ne $handle) { $handle.Dispose() } }
	# This worker is a unique temporary copy, never its packaged source.
	if ($PSCommandPath -and ([IO.Path]::GetFileName($PSCommandPath) -match '^ergopti-uninstall-[0-9a-f]+\.ps1$')) {
		Remove-Item -LiteralPath $PSCommandPath -Force
	}
}
