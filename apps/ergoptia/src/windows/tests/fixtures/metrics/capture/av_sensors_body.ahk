; tests/fixtures/metrics/capture/av_sensors_body.ahk

; ==============================================================================
; MODULE: Sound, Capture and Load Child
; DESCRIPTION:
; What the metrics note of the volume, of a screen capture and of the computer's
; load. The system answers through recorded doubles that fill the same memory.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include capture_doubles.ahk
#Include ../../../../metrics/engine/capture/av_state.ahk
#Include ../../../../metrics/engine/capture/sensors.ahk

; The native doubles below also take the harness's own timer away
SetTimer(() => ExitApp(3), -EnvGet("ERGOPTI_TEST_SETTLE_MS"))

; Written down as "name type value …", an address as *.
DllCall(Name, Args*) {
	Text := Name
	for Value in Args
		Text .= " " . (Value is Buffer ? "Buffer" . Value.Size : Value is Integer && Value > 0xFFFF ? "*" : Value)
	Child.calls.Push(Text)
	Answer := Child.answers.Get(Name, 0)
	return HasMethod(Answer, "Call") ? Answer.Call(Args*) : Answer
}

Reset() {
	Collecting()
	KLAVState.last_volume := -1.0, KLAVState.last_muted := -1, KLAVState.capture_active := false, KLAVState.capture_exe := ""
	KLAVState.capture_snapshot_fn := 0
	KLSensors.prev_idle := -1, KLSensors.prev_kernel := -1, KLSensors.prev_user := -1
}





; =========================
; =========================
; ======= 1/ Volume =======
; =========================
; =========================

; The system's volume, left channel out of 65535.
Volume(Left) => (Kind, Device, Kind2, Address) => (NumPut("UShort", Left, "UShort", 7, Address), 0)

Case_Untouched() {
	Same("-1.0 -1 0  0, -1 -1 -1", Untouched)
}

Case_ReadVolume() {
	for Row in [[65535, "1"], [0, "0"], [32768, "0.500008"], [1, "1.5259e-05"]] {
		Child.answers["winmm\waveOutGetVolume"] := Volume(Row[1])
		Same(Row[2], Format("{:g}", KL_AV_GetMasterVolume()))
	}
	Same("winmm\waveOutGetVolume Ptr 0 Ptr *", StrSplit(Calls(), ",")[1])
	for Answer in [1, Refuse] {
		Child.answers["winmm\waveOutGetVolume"] := Answer
		Same("-1", Format("{:g}", KL_AV_GetMasterVolume()), "a computer without sound")
	}
	Same("1 1 0 0", KL_AV_GetMasterMuted(0) . " " . KL_AV_GetMasterMuted(-1) . " " . KL_AV_GetMasterMuted(0.01) . " " . KL_AV_GetMasterMuted(1))
}

Case_Volume() {
	Hear(Percent) {
		Child.answers["winmm\waveOutGetVolume"] := Volume(Round(Percent * 655.35))
		KL_AV_PollVolume()
		return SubStr(Calls(), 37)
	}
	Same("", Hear(50), "the first volume is a starting point")
	Same("0 50", KLAVState.last_muted . " " . Round(KLAVState.last_volume * 100))
	Same("", Hear(52))
	Same("row app=app.exe change=level muted=0 prev_volume_pct=52 type=volume_change volume_pct=55", Hear(55))
	Same("row app=app.exe change=level muted=0 prev_volume_pct=55 type=volume_change volume_pct=52", Hear(52))
	Same("row app=app.exe change=muted muted=1 type=volume_change volume_pct=0", Hear(0))
	Same("", Hear(0))
	Same("row app=app.exe change=unmuted muted=0 type=volume_change volume_pct=1", Hear(1))
	Same("", Hear(3))
	Child.answers["winmm\waveOutGetVolume"] := 1
	KL_AV_PollVolume()
	Same("3 winmm\waveOutGetVolume Ptr 0 Ptr *", Round(KLAVState.last_volume * 100) . " " . Calls(), "no answer changes nothing")
	Reset()
	Hear(0)
	Same("1 0", KLAVState.last_muted . " " . Round(KLAVState.last_volume * 100))
	KLAVState.last_muted := -1
	Same("row app=app.exe change=level muted=0 prev_volume_pct=0 type=volume_change volume_pct=40", Hear(40))
	KLAVState.last_muted := -1
	Same("row app=app.exe change=level muted=1 prev_volume_pct=40 type=volume_change volume_pct=0", Hear(0))
}

Case_VolumeTick() {
	KL_AV_FastTick()
	Same("winmm\waveOutGetVolume Ptr 0 Ptr *", Calls())
	Suspended(KL_AV_FastTick)
	Keystats.initialized := false
	KL_AV_FastTick()
	Same("", Calls())
}





; ==========================
; ==========================
; ======= 2/ Capture =======
; ==========================
; ==========================

; The running programs, one by one, then the end: 18 when the list is whole.
Programs(Names, Last := 18) {
	Next(*) {
		if !Names.Length {
			A_LastError := Last
			return 0
		}
		return 1
	}
	Fill(Kind, List, Kind2, Entry) {
		if !Next()
			return 0
		Child.answers["size"] := NumGet(Entry, 0, "UInt")
		StrPut(Names.RemoveAt(1), Entry.Ptr + 44, 260, "UTF-16")
		return 1
	}
	Child.answers["CreateToolhelp32Snapshot"] := 70
	Child.answers["Process32FirstW"] := Fill, Child.answers["Process32NextW"] := Fill
}

Found() {
	Sample := _KL_AV_FindCaptureExeSnapshot()
	return Sample["status"] . " " . Sample.Get("exe", "-")
}

Case_Find() {
	Programs(["system", "OBS64.exe", "zoom.exe"])
	Same("active obs64.exe", Found())
	Same("CreateToolhelp32Snapshot UInt 2 UInt 0 Ptr, Process32FirstW Ptr 70 Ptr Buffer568, Process32NextW Ptr 70 Ptr Buffer568, "
		. "CloseHandle Ptr 70", Calls())
	Same(568, Child.answers["size"])
	Programs(["system", "editor.exe"])
	Same("inactive -", Found())
	Same("CloseHandle Ptr 70", SubStr(Calls(), -18))
	for Name in ["obs32.exe", "obs.exe", "zoom.exe", "teams.exe", "teams2.exe", "webex.exe", "discord.exe", "screenrec.exe", "camtasia.exe",
		"loom.exe", "clipchamp.exe", "sharex.exe", "greenshot.exe", "win10screenshot.exe"] {
		Programs([Name])
		Same("active " . Name, Found())
	}
	Same("", Logs())
}

Case_FindRefused() {
	for Answer in [0, -1] {
		Calls()
		Child.answers["CreateToolhelp32Snapshot"] := Answer
		Same("unknown -", Found())
		Same("CreateToolhelp32Snapshot UInt 2 UInt 0 Ptr", Calls())
	}
	Programs([], 5)
	Same("unknown -", Found())
	Same("warn KL_AV Process32FirstW failed (A_LastError=5) — capture detection skipped.", Logs())
	Same("CloseHandle Ptr 70", SubStr(Calls(), -18))
	Programs(["system"], 5)
	Same("unknown -", Found())
	Same("warn KL_AV Process32NextW failed (A_LastError=5) — capture detection skipped.", Logs())
	Child.answers["Process32FirstW"] := Refuse
	Same("unknown -", Found())
	Same("warn KL_AV Capture process enumeration failed: it broke", Logs())
	Same("CloseHandle Ptr 70", SubStr(Calls(), -18))
}

; The change a sample makes: "accepted changed active program".
Case_Reduce() {
	Reduce(Active, Name, Sample) {
		R := KL_AV_ReduceCaptureSample(Active, Name, Sample)
		return R["accepted"] . " " . R["changed"] . " " . R["next_active"] . " " . R["next_exe"]
	}
	Same("1 1 1 a.exe", Reduce(false, "", Map("status", "active", "exe", "a.exe")))
	Same("1 0 1 b.exe", Reduce(true, "b.exe", Map("status", "active", "exe", "a.exe")))
	Same("1 1 0 ", Reduce(true, "b.exe", Map("status", "inactive")))
	Same("1 0 0 ", Reduce(false, "", Map("status", "inactive")))
	for Sample in [0, Map(), Map("status", "unknown", "exe", "a.exe"), Map("status", "other", "exe", "a.exe"), Map("status", "active"),
		Map("status", "active", "exe", 5)]
		Same("0 0 1 b.exe", Reduce(true, "b.exe", Sample), "sample " . A_Index)
}

Case_Scan() {
	Programs(["zoom.exe"])
	KL_AV_SlowTick()
	Same("row app=app.exe exe=zoom.exe type=screen_recording_start", SubStr(Calls(), -56))
	Same("1 zoom.exe", KLAVState.capture_active . " " . KLAVState.capture_exe)
	KLAVState.capture_snapshot_fn := () => Map("status", "inactive")
	KL_AV_SlowTick()
	Same("row app=app.exe exe=zoom.exe type=screen_recording_end", Calls())
	Same("0 ", KLAVState.capture_active . " " . KLAVState.capture_exe)
	KLAVState.capture_snapshot_fn := () => 0
	KL_AV_SlowTick()
	KLAVState.capture_snapshot_fn := Refuse
	KL_AV_SlowTick()
	Same("warn KL_AV Capture-process state is unknown; preserving the last accepted state., "
		. "warn KL_AV Capture-process probe failed; preserving state: it broke", Logs())
	Suspended(KL_AV_SlowTick)
	Keystats.initialized := false
	KL_AV_SlowTick()
	Same("", Calls() . Logs())
}





; =======================
; =======================
; ======= 3/ Load =======
; =======================
; =======================

; The three counters of the processor since it started.
Times(Idle, Kernel, User) => (T1, A1, T2, A2, T3, A3, *) => (NumPut("Int64", Idle, A1), NumPut("Int64", Kernel, A2), NumPut("Int64", User, A3), 1)

Power(Line, Percent) => (Kind, Status, *) => (NumPut("UChar", Line, "UChar", 9, "UChar", Percent, "UChar", 9, Status), 1)

Memory(Percent, Total, Free) => (Kind, Status, *) => (Child.answers["size"] := NumGet(Status, 0, "UInt"),
	NumPut("UInt", Percent, "Int64", Total, "Int64", Free, Status, 4), 1)

; What one look at the computer writes, without its first word.
Look() {
	KL_Sensors_Tick()
	Text := Calls()
	return SubStr(Text, InStr(Text, "load") + 5)
}

KL_LogSystemEvent(Kind, Meta) {
	Text := ""
	for Name, Value in Meta
		Text .= (A_Index > 1 ? " " : "") . Name . "=" . Value
	return Called(Kind == "system_load" ? "load " . Text : Kind)
}

Case_Processor() {
	Child.answers["kernel32\GetSystemTimes"] := Times(1000, 3000, 500)
	KL_Sensors_Tick()
	Same("filter, kernel32\GetSystemTimes Ptr * Ptr * Ptr * Int, kernel32\GlobalMemoryStatusEx Ptr Buffer64 Int, "
		. "kernel32\GetSystemPowerStatus Ptr Buffer12 Int, load ", Calls(), "the first look has nothing to compare with")
	Same("1000 3000 500", KLSensors.prev_idle . " " . KLSensors.prev_kernel . " " . KLSensors.prev_user)
	for Row in [[100, 100, 0, "0 thermal_state=normal"], [61, 80, 20, "39 thermal_state=normal"], [60, 80, 20, "40 thermal_state=moderate"],
		[21, 80, 20, "79 thermal_state=moderate"], [20, 80, 20, "80 thermal_state=high"], [0, 80, 20, "100 thermal_state=high"],
		[150, 80, 20, "0 thermal_state=normal"], [-50, 80, 20, "100 thermal_state=high"]] {
		KLSensors.prev_idle := 1000, KLSensors.prev_kernel := 3000, KLSensors.prev_user := 500
		Child.answers["kernel32\GetSystemTimes"] := Times(1000 + Row[1], 3000 + Row[2], 500 + Row[3])
		Same("cpu_pct=" . Row[4], Look(), "look " . A_Index)
	}
	Same("", Look(), "two looks in one instant")
	Big := 5 * 0x100000000 + 7
	Child.answers["kernel32\GetSystemTimes"] := Times(Big, Big + 1, Big + 2)
	KLSensors.prev_idle := 0
	Look()
	Same(Big . " " . Big + 1 . " " . Big + 2, KLSensors.prev_idle . " " . KLSensors.prev_kernel . " " . KLSensors.prev_user)
	Child.answers["kernel32\GetSystemTimes"] := 0
	Same("", Look())
	KLSensors.prev_idle := 0, KLSensors.prev_kernel := 0, KLSensors.prev_user := 0
	Child.answers["kernel32\GetSystemTimes"] := Times(1, 2, 0)
	Same("cpu_pct=50 thermal_state=moderate", Look(), "a computer that has just started")
	Child.answers["kernel32\GetSystemTimes"] := Times(1, 3, 0)
	Same("cpu_pct=100 thermal_state=high", Look())
}

Case_MemoryAndPower() {
	Child.answers["kernel32\GlobalMemoryStatusEx"] := Memory(42, 16 * 1073741824, 3 * 1048576 + 600000)
	Same("ram_free_mb=4 ram_total_mb=16384 ram_used_pct=42", Look())
	Same(64, Child.answers["size"])
	Child.answers["kernel32\GlobalMemoryStatusEx"] := Memory(7, 3000000 * 1048576, 2000000 * 1048576)
	Same("ram_free_mb=2000000 ram_total_mb=3000000 ram_used_pct=7", Look())
	Child.answers["kernel32\GlobalMemoryStatusEx"] := 0
	Name := "kernel32\GetSystemPowerStatus"
	for Row in [[0, 80, "battery_pct=80 on_ac=0"], [1, 100, "battery_pct=100 on_ac=1"], [255, 7, "battery_pct=7"], [2, 7, "battery_pct=7"], [1, 255, ""]] {
		Child.answers[Name] := Power(Row[1], Row[2])
		Same(Row[3], Look(), "power " . A_Index)
	}
	Child.answers[Name] := 0
	Calls()
	KL_Sensors_Tick((Status) => (NumPut("UChar", 0, "UChar", 9, "UChar", 5, Status), Status.Size == 12))
	Same("filter, kernel32\GetSystemTimes Ptr * Ptr * Ptr * Int, kernel32\GlobalMemoryStatusEx Ptr Buffer64 Int, load battery_pct=5 on_ac=0", Calls())
}

Case_LoadTick() {
	Child.answers["filter"] := true
	KL_Sensors_Tick()
	Same("filter", Calls())
	Child.answers["filter"] := Refuse
	KL_Sensors_Tick()
	Same("filter, kernel32", SubStr(Calls(), 1, 16))
	Child.answers["held"] := true
	KL_Sensors_Tick()
	Child.answers["held"] := false, Keystats.initialized := false
	KL_Sensors_Tick()
	Same("", Calls())
}





; ============================
; ============================
; ======= 4/ Lifecycle =======
; ============================
; ============================

Case_Life() {
	KL_AV_Start("own")
	Same("span KL.AVVolume, span KL.AVCapture, timers audio-video state warmup_fn:-3000 fast_fn:1000 slow_fn:30000 KLAVState own", Calls())
	Timer("warmup_fn").Call(), Timer("fast_fn").Call()
	Same("winmm\waveOutGetVolume Ptr 0 Ptr *, winmm\waveOutGetVolume Ptr 0 Ptr *", Calls())
	Timer("slow_fn").Call()
	Same("CreateToolhelp32Snapshot", SubStr(Calls(), 1, 24))
	Same(true, KL_AV_Stop("own") == 1)
	Same("stop audio-video state warmup_fn fast_fn slow_fn KLAVState own, "
		. "close KLAVState capture_active capture_exe screen_recording_end exe", Calls())
	KL_Sensors_Start("own")
	Same("span KL.Sensors, timers sensors warmup_fn:-2000 tick_fn:60000 KLSensors own", Calls())
	Timer("warmup_fn").Call(), Timer("tick_fn").Call()
	Same(2, StrSplit(Calls(), "filter").Length - 1)
	KLSensors.prev_idle := 1, KLSensors.prev_kernel := 2, KLSensors.prev_user := 3
	Child.answers["stop sensors warmup_fn tick_fn"] := "stopped"
	Same("stopped -1 -1 -1", KL_Sensors_Stop("own") . " " . KLSensors.prev_idle . " " . KLSensors.prev_kernel . " " . KLSensors.prev_user)
	Child.answers["stop audio-video state warmup_fn fast_fn slow_fn"] := 0
	Same(0, KL_AV_Stop())
	Child.answers["stop audio-video state warmup_fn fast_fn slow_fn"] := 1, Child.answers["close"] := 0
	Same(0, KL_AV_Stop())
}

global Untouched := KLAVState.last_volume . " " . KLAVState.last_muted . " " . KLAVState.capture_active . " "
	. KLAVState.capture_exe . " " . KLAVState.capture_snapshot_fn . ", " . KLSensors.prev_idle . " " . KLSensors.prev_kernel . " "
	. KLSensors.prev_user

Child_RunCases(Reset, Case_Untouched, Case_ReadVolume, Case_Volume, Case_VolumeTick, Case_Find, Case_FindRefused, Case_Reduce, Case_Scan,
	Case_Processor, Case_MemoryAndPower, Case_LoadTick, Case_Life)
