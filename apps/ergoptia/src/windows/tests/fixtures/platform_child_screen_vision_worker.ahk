; tests/fixtures/platform_child_screen_vision_worker.ahk

; ==============================================================================
; MODULE: Screen Vision Stubbed Worker
; DESCRIPTION:
; The spawn that stands for the PowerShell worker, and the start and readiness
; both screen vision fixtures use.
; ==============================================================================

#Requires AutoHotkey v2.0

class _SVL_Worker {
	static spawned := []
	static terminated := 0
	static stopSeen := false
}

_SVL_Spawn(Executable, Args, OnDone) {
	_SVL_Worker.spawned.Push({ executable: Executable, args: Args, done: OnDone })
	return { start: (*) => true, requestTerminate: _SVL_Terminate }
}

_SVL_Terminate(*) {
	_SVL_Worker.terminated += 1
	_SVL_Worker.stopSeen := FileExist(ScreenVisionOwner.queue . "\stop") != ""
}

_SVL_Root() => EnvGet(AppDirsWindowsCacheBaseEnv()) . "\" . AppDirsWindowsCacheRelative() . "\vision\"

_SVL_Reset(Spawn := _SVL_Spawn) {
	ScreenVisionStop()
	_SVL_Worker.spawned := [], _SVL_Worker.terminated := 0, _SVL_Worker.stopSeen := false
	ScreenVisionOwner.spawn_fn := Spawn
}

_SVL_Finish() {
	ScreenVisionStop()
	ScreenVisionOwner.spawn_fn := 0
}

_SVL_Ready(Json) {
	FileAppend(Json, ScreenVisionOwner.queue . "\ready.json", "UTF-8-RAW")
	_ScreenVisionPoll()
}

; Runs a callback and answers the lines it logged.
_SVL_Logged(Fn) {
	global Logged
	Logged := ""
	Fn.Call()
	return Logged
}
