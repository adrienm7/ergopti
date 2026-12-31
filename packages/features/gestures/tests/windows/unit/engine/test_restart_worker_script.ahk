; tests/unit/gestures/engine/test_restart_worker_script.ahk

; ==============================================================================
; MODULE: Touchpad Restart Worker, Run for Real
; DESCRIPTION:
; The script handed to the elevated PowerShell is produced from a real result
; path and run, with the PnP cmdlets replaced by a device tree: which devices
; are cycled, in which order, what a refusal publishes, the exit code and what
; the driver reads back. On Windows it runs in Windows PowerShell; under Wine,
; whose own powershell.exe does nothing, in the host's pwsh.
; ==============================================================================

#Requires AutoHotkey v2.0





; =====================================
; =====================================
; ======= 1/ Running the worker =======
; =====================================
; =====================================

; PowerShell functions shadow the PnP cmdlets and Start-Sleep. The tree holds
; two topmost touchpad devices, one child and one grandchild of the first, a
; device of another class, one of another name and one that is not present.
_GRS_Stubs() => "
(
$GrsDevices = @(
  [pscustomobject]@{ InstanceId = 'BUS'; FriendlyName = 'I2C HID Device'; Class = 'HIDClass'; Parent = 'ROOT' },
  [pscustomobject]@{ InstanceId = 'CHILD'; FriendlyName = 'Microsoft Input Configuration Device'; Class = 'HIDClass'; Parent = 'BUS' },
  [pscustomobject]@{ InstanceId = 'MIDDLE'; FriendlyName = 'Collection'; Class = 'HIDClass'; Parent = 'BUS' },
  [pscustomobject]@{ InstanceId = 'GRANDCHILD'; FriendlyName = 'Input Configuration'; Class = 'HIDClass'; Parent = 'MIDDLE' },
  [pscustomobject]@{ InstanceId = 'OTHER'; FriendlyName = 'Input Configuration'; Class = 'HIDClass'; Parent = 'ROOT' },
  [pscustomobject]@{ InstanceId = 'SYSTEM'; FriendlyName = 'I2C HID Device'; Class = 'System'; Parent = 'ROOT' },
  [pscustomobject]@{ InstanceId = 'KEYS'; FriendlyName = 'Keyboard'; Class = 'HIDClass'; Parent = 'ROOT' },
  [pscustomobject]@{ InstanceId = 'GONE'; FriendlyName = 'I2C HID Device'; Class = 'HIDClass'; Parent = 'ROOT'; Absent = $true })
$GrsOps = New-Object System.Collections.Generic.List[string]
$GrsLog = Join-Path (Split-Path -Parent $PSCommandPath) 'operations.txt'
function GrsNote($Text) { $GrsOps.Add($Text); [System.IO.File]::WriteAllText($GrsLog, ($GrsOps -join ',')) }
function Get-PnpDevice {
  param([switch]$PresentOnly)
  if ($GrsMode -eq 'soft') { Write-Error 'Devices unreadable.' }
  @($GrsDevices | Where-Object { -not ($PresentOnly -and $_.Absent) })
}
function Get-PnpDeviceProperty {
  [CmdletBinding()] param($InstanceId, $KeyName)
  if ($KeyName -ne 'DEVPKEY_Device_Parent') { throw ('unexpected key ' + $KeyName) }
  $d = @($GrsDevices | Where-Object { $_.InstanceId -eq $InstanceId })
  [pscustomobject]@{ Data = $(if ($d.Count) { $d[0].Parent } else { $null }) }
}
function Disable-PnpDevice {
  [CmdletBinding(SupportsShouldProcess)] param($InstanceId)
  if ($GrsMode -eq 'refuse' -and $InstanceId -eq 'OTHER') { throw 'Accès refusé.' }
  GrsNote ('disable ' + $InstanceId)
}
$GrsRefused = 0
function Enable-PnpDevice {
  [CmdletBinding(SupportsShouldProcess)] param($InstanceId)
  if ($InstanceId -eq 'OTHER' -and ($GrsMode -eq 'stuck' -or ($GrsMode -eq 'once' -and $script:GrsRefused++ -eq 0))) { throw 'Busy.' }
  GrsNote ('enable ' + $InstanceId)
}
function Start-Sleep { param($Milliseconds) GrsNote ('sleep ' + $Milliseconds) }
)"

_GRS_UnderWine() => DllCall("GetProcAddress", "Ptr", DllCall("GetModuleHandle", "Str", "ntdll", "Ptr"),
	"AStr", "wine_get_version", "Ptr") != 0

; Runs ScriptName in Folder and returns its exit code. A Linux process started
; from Wine is not awaited, so its shell writes the code to a file.
; PowerShell is searched: each Linux machine installs it in its own folder.
_GRS_Execute(Folder, ScriptName) {
	if !_GRS_UnderWine()
		return RunWait('"' . A_WinDir . '\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile '
			. '-NonInteractive -ExecutionPolicy Bypass -File "' . Folder . "\" . ScriptName . '"', Folder, "Hide")
	Unix := StrReplace(SubStr(Folder, 3), "\", "/")
	Run('"Z:\bin\sh" -c "cd ' . Unix . ' && PATH=/usr/local/bin:/usr/bin:/snap/bin pwsh -NoProfile -NonInteractive -File ' . ScriptName
		. ' > output.txt 2>&1; echo $? > code.tmp; mv code.tmp code.txt"', , "Hide")
	Deadline := A_TickCount + TEST_NATIVE_SETTLE_TIMEOUT_MS
	while !FileExist(Folder . "\code.txt") {
		if (A_TickCount > Deadline)
			throw Error("The worker did not end in pwsh.")
		Sleep(25) ; host-bound: the exit code is a file a Linux process writes, unseen by Wine
	}
	return Integer(Trim(TestReadPublished(Folder . "\code.txt", "UTF-8-RAW"), " `r`n"))
}

; Produces the worker for a result path holding an apostrophe, runs it over the
; device tree in Mode and returns what it left.
; @param Mode {String} "", "none", "soft", "refuse", "once" or "stuck".
; @param Occupied {Boolean} True when a result file is already there.
_GRS_Run(Mode := "", Occupied := false) {
	Name := "ergopti_grs_" . A_TickCount . "_" . Random(1000, 999999)
	Folder := (_GRS_UnderWine() ? "Z:\tmp\" : A_Temp . "\") . Name
	DirCreate(Folder)
	try {
		ResultPath := Folder . "\l'essai.result"
		Handed := _GRS_UnderWine() ? "/tmp/" . Name . "/l'essai.result" : ResultPath
		Setup := "$GrsMode = '" . Mode . "'`r`n" . _GRS_Stubs() . "`r`n"
		if (Mode == "none")
			Setup .= "$GrsDevices = @()`r`n"
		FileAppend(Setup . _GestureRestartBuildPsScript(Handed), Folder . "\worker.ps1", "UTF-8")
		if Occupied
			FileAppend("earlier", ResultPath, "UTF-8-RAW")
		Code := _GRS_Execute(Folder, "worker.ps1")
		Read(File) => FileExist(Folder . "\" . File) ? FileRead(Folder . "\" . File, "UTF-8-RAW") : "<absent>"
		Outcome := { Code: Code, Result: Read("l'essai.result"), Stage: Read("l'essai.result.stage"),
			Operations: Read("operations.txt"), Ok: false }
		Outcome.Log := UpdaterLog_Of(() => Outcome.Ok := _GestureRestartReadResult(ResultPath))
		return Outcome
	} finally DirDelete(Folder, true)
}





; ==================================
; ==================================
; ======= 2/ Worker outcomes =======
; ==================================
; ==================================

_GRS_Check(Outcome, Code, Result, Operations) {
	AssertEqual(Result, Outcome.Result, "the published result, byte for byte")
	AssertEqual(Code, Outcome.Code, "the exit code")
	AssertEqual(Operations, Outcome.Operations, "what was done to the devices, in order")
	AssertEqual("<absent>", Outcome.Stage, "no staged result is left behind")
}

_GRS_Success() {
	Outcome := _GRS_Run()
	_GRS_Check(Outcome, 0, "0",
		"disable BUS,disable OTHER,sleep 500,enable BUS,enable OTHER")
	AssertTrue(Outcome.Ok, "the driver reads the success")
}
Test("gestures: the worker cycles each topmost present touchpad once (gesture-restart-worker)", _GRS_Success)

_GRS_NoDevice() {
	Outcome := _GRS_Run("none")
	_GRS_Check(Outcome, 1, "1`nNo Precision Touchpad HID device found.", "<absent>")
	AssertFalse(Outcome.Ok)
	AssertContains(Outcome.Log, "No Precision Touchpad HID device found.")
}
Test("gestures: a computer without a precision touchpad is told so (gesture-restart-worker)", _GRS_NoDevice)

; A cmdlet that only reports an error must stop the worker all the same.
_GRS_SoftError() {
	_GRS_Check(_GRS_Run("soft"), 1, "1`nDevices unreadable.", "<absent>")
}
Test("gestures: an error a cmdlet only reports still fails the restart (gesture-restart-worker)", _GRS_SoftError)

_GRS_Refused() {
	Outcome := _GRS_Run("refuse")
	_GRS_Check(Outcome, 1, "1`nAccès refusé.", "disable BUS,enable BUS")
	AssertContains(Outcome.Log, "Accès refusé", "the reason reaches the log in UTF-8")
}
Test("gestures: a refused disable gives back the devices already disabled (gesture-restart-worker)", _GRS_Refused)

_GRS_BusyOnce() {
	_GRS_Check(_GRS_Run("once"), 1, "1`nBusy.",
		"disable BUS,disable OTHER,sleep 500,enable BUS,enable BUS,enable OTHER")
}
Test("gestures: a device that would not come back is enabled again (gesture-restart-worker)", _GRS_BusyOnce)

_GRS_Stuck() {
	Outcome := _GRS_Run("stuck")
	_GRS_Check(Outcome, 1, "1`nBusy. Re-enabling OTHER failed: Busy.",
		"disable BUS,disable OTHER,sleep 500,enable BUS,enable BUS")
	AssertContains(Outcome.Log, "Re-enabling OTHER failed")
}
Test("gestures: a device that stays disabled is named in the result (gesture-restart-worker)", _GRS_Stuck)

; The result is published by a move, which never replaces a file.
_GRS_Occupied() {
	Outcome := _GRS_Run("", true)
	_GRS_Check(Outcome, 1, "earlier",
		"disable BUS,disable OTHER,sleep 500,enable BUS,enable OTHER")
}
Test("gestures: a result that cannot be published fails without leftovers (gesture-restart-worker)", _GRS_Occupied)





; ==============================================
; ==============================================
; ======= 3/ Exactly what is handed over =======
; ==============================================
; ==============================================

; The reviewed text of the one script that runs elevated, for a user folder
; holding an apostrophe. A run cannot see every line of it (an initial value the
; code always overwrites), so any change to it is read here by a person.
_GRS_Reviewed() => "
(
$ErrorActionPreference = 'Stop'
$ResultPath = 'C:\Users\O''Brien\Temp\restart.result'
$ResultStage = $ResultPath + '.stage'
$ErgoptiExitCode = 1
$ErgoptiFailure = ''
$disabled = @()
try {
  $found = @(Get-PnpDevice -PresentOnly | Where-Object { $_.Class -eq 'HIDClass' -and $_.FriendlyName -match 'Input Configuration|I2C HID' })
  $ids = @($found | ForEach-Object { $_.InstanceId })
  $devs = @($found | Where-Object {
    $nested = $false
    $p = (Get-PnpDeviceProperty -InstanceId $_.InstanceId -KeyName DEVPKEY_Device_Parent -ErrorAction Stop).Data
    while ($p) {
      if ($ids -contains $p) { $nested = $true; break }
      $p = (Get-PnpDeviceProperty -InstanceId $p -KeyName DEVPKEY_Device_Parent -ErrorAction Stop).Data
    }
    -not $nested })
  if ($devs.Count -eq 0) { throw 'No Precision Touchpad HID device found.' }
  foreach ($d in $devs) { Disable-PnpDevice -InstanceId $d.InstanceId -Confirm:$false -ErrorAction Stop; $disabled += $d }
  Start-Sleep -Milliseconds 500
  foreach ($d in $devs) { Enable-PnpDevice -InstanceId $d.InstanceId -Confirm:$false -ErrorAction Stop }
  $disabled = @()
  $ErgoptiExitCode = 0
} catch { $ErgoptiFailure = $_.Exception.Message } finally {
  foreach ($d in $disabled) {
    try { Enable-PnpDevice -InstanceId $d.InstanceId -Confirm:$false -ErrorAction Stop }
    catch { $ErgoptiExitCode = 1; $ErgoptiFailure += ' Re-enabling ' + $d.InstanceId + ' failed: ' + $_.Exception.Message }
  }
}
$ErgoptiPayload = [string]$ErgoptiExitCode
if ($ErgoptiExitCode -ne 0) { $ErgoptiPayload += [char]10 + $ErgoptiFailure }
try {
  [System.IO.File]::WriteAllText($ResultStage, $ErgoptiPayload, (New-Object System.Text.UTF8Encoding $false))
  [System.IO.File]::Move($ResultStage, $ResultPath)
} catch { Remove-Item -LiteralPath $ResultStage -Force -ErrorAction SilentlyContinue; exit 1 }
exit $ErgoptiExitCode
)"

_GRS_Text() {
	Expected := StrReplace(_GRS_Reviewed(), "`n", "`r`n") . "`r`n"
	AssertEqual(Expected, _GestureRestartBuildPsScript("C:\Users\O'Brien\Temp\restart.result"))
}
Test("gestures: the elevated script is exactly the reviewed one (gesture-restart-worker)", _GRS_Text)

_GRS_CommandLine() {
	Commands := []
	Note(Function, Target, WorkingDir := "", Options := "", &Pid := 0) {
		Commands.Push([Target, WorkingDir, Options])
		Pid := 77
	}
	Launched := 0
	Run.DefineProp("Call", { Call: Note })
	try GestureRestartRunElevated("C:\Temp dir\worker.ps1", &Launched)
	finally Run.DeleteProp("Call")
	AssertEqual('*RunAs "' . A_WinDir . '\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile '
		. '-ExecutionPolicy RemoteSigned -File "C:\Temp dir\worker.ps1"', Commands[1][1])
	AssertEqual("", Commands[1][2])
	AssertEqual("Hide", Commands[1][3])
	AssertEqual(77, Launched)
}
Test("gestures: the elevated process receives exactly these arguments (gesture-restart-worker)", _GRS_CommandLine)
