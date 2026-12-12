; tests/fixtures/keystats_live_restart_body.ahk
; Real keystats initializer, capture modules and drain, twice in one process.
#Requires AutoHotkey v2.0

global _MAD := {AssetHashes: Map()}
OnError(_MAD_InitializationError)
_KLLR_Require(Condition, Message) {
	if !Condition
		throw Error(Message)
}
_KLLR_Main() {
	global _MAD_Root
	_KLLR_Require(A_Args.Length == 1 && _MAD_Root == _MAD_ExpectedRoot, "The private store must be exact.")
	_KLLR_Require(!FSStrictExists(_MAD_Root), "Never adopt an existing store.")
	_KLLR_Require(FSCreateDirectoryExclusiveStrict(_MAD_Root) == 1, "Acquire the subject store exclusively.")
	_MAD_CopyShared()
	TimingsLoadShared()
	KeystatsWalkerLoadTimings()
	; The shared copy seeds an empty device folder; the initializer mints its own.
	DirDelete(_MAD_Root . "\by_device\owned")
	_KLLR_Require(FSCreateDirectoryExclusiveStrict(_MAD_Root . "\private-temp") == 1, "Own temporary initializer output.")
	EnvSet("TMP", _MAD_Root . "\private-temp")
	EnvSet("TEMP", _MAD_Root . "\private-temp")
	Loop 2 {
		_KLLR_Require(KL_Init(_MAD_Root), "Keystats must open generation " . A_Index . ".")
		_KLLR_Require(!Keystats._shutting_down, "A new generation is not shutting down.")
		Refused := KL_CaptureStart()
		Labels := ""
		for Label in Refused
			Labels .= Label . "; "
		_KLLR_Require(Refused.Length == 0, "Every capture module must start in generation " . A_Index . ": " . Labels)
		_KLLR_Require(KL_LiveStop(), "Keystats must drain generation " . A_Index . ".")
		_KLLR_Require(!Keystats.initialized, "A drained generation is closed.")
		_KLLR_Require(!Keystats._shutting_down, "The drain releases the shutdown lease.")
		_KLLR_Require(!KLHook.registered, "The drained keyboard capture is unsubscribed.")
	}
	FileAppend("PASS keystats-live-restart`n", "*", "UTF-8-RAW")
}
try {
	_KLLR_Main()
	ExitApp(0)
} catch as KLLREntryFailure {
	FileAppend("FAIL keystats-live-restart " . KLLREntryFailure.Message . " line=" . KLLREntryFailure.Line
		. "`n" . KLLREntryFailure.Stack . "`n", "**", "UTF-8-RAW")
	ExitApp(1)
}
