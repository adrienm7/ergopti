; tests/meta/hotstrings/engine/catalogue/test_ready_contract.ahk
#Requires AutoHotkey v2.0

Test_HotstringsReadyMeansCompleteRegistryAndPreview() {
	SplitPath(A_ScriptDir, , &WindowsDir)
	Main := FileRead(WindowsDir . "\ErgoptiPlus.ahk")
	RegisterAt := InStr(Main, "RegisterAllHotstrings(true, true)")
	ReceiptAt := InStr(Main, '_BootHotstringsReceipt := RegisterAllHotstrings(true, true)')
	GuardAt := InStr(Main, 'if !(_BootHotstringsReceipt is Map) || !_BootHotstringsReceipt.Get("committed", false)', false, ReceiptAt)
	CompleteAt := InStr(Main, 'if _BootHotstringsReceipt["complete"]', false, GuardAt)
	PartialAt := InStr(Main, 'BootProfile_Mark("Hotstrings registered (common autocorrection unavailable)")', false, CompleteAt)
	Assert(ReceiptAt > 0 && GuardAt > ReceiptAt && CompleteAt > GuardAt && PartialAt > CompleteAt,
		"the sole cold call consumes a committed receipt and classifies partial startup before ready")
	Assert(InStr(Main, 'LoggerWarn("Hotstrings", "Common autocorrection is unavailable', false, CompleteAt) > CompleteAt,
		"optional common refusal remains visible without aborting unrelated app startup")
	Assert(RegExMatch(Main, 'if _BootHotstringsReceipt\["complete"\]\s+BootProfile_Mark\("Hotstrings registered \(HSE complete\)"\)'),
		"only a complete cold receipt may announce the complete HSE registry")
	ReadyAt := InStr(Main, 'LoggerSuccess("ErgoptiPlus", "Driver fully initialised — ready.")')
	Assert(RegisterAt > 0 and RegisterAt < ReadyAt,
		"every hotstring registers, and the emoji/symbol rank is reserved, before ready")
	; The trigger index feeds near-miss analytics, never expansion or the preview
	; row: it is built once ready (maintainer decision, 4 December 2026).
	Assert(!InStr(Main, "HotstringPrefixWatcherRebuildIndex()"),
		"the boot must not build the prefix trigger index synchronously")
	IndexAt := InStr(Main, "TimerArmOneShotMs(HotstringPrefixWatcherRebuildIndex, 1)")
	Assert(IndexAt > ReadyAt,
		"the prefix trigger index is built by a one-shot timer armed after ready")
	SlicesAt := InStr(Main, "HSE_DeferredRegistrationStart()")
	Assert(SlicesAt > ReadyAt,
		"the emoji/symbol rows register in slices that start after ready")
	Assert(!InStr(Main, "SetTimer(RegisterEmojisSymbolsDeferred"),
		"boot must not register the emoji/symbol sections as one post-ready block")
	; The rank: the deferral reserves the block between the text expansion and the
	; dynamic hotstrings, where the sections register inline.
	Expansion := _DriverFuncBody("_HS_RegisterTextExpansionAndDynamic")
	DeferAt := InStr(Expansion, "RegisterEmojisSymbolsDeferred()")
	Assert(DeferAt > InStr(Expansion, "_RegisterTextExpansionSections()")
		and DeferAt < InStr(Expansion, "_DynHS_RegisterAll()"),
		"the emoji/symbol rank is reserved after the text expansion and before the dynamic hotstrings and repeat key")
	Assert(InStr(_DriverFuncBody("RegisterEmojisSymbolsDeferred"), "HSE_DeferRegistration("),
		"the boot pass queues the rows behind a reserved sequence block")
	; The autocorrection too (maintainer decision of 12 December 2026): the boot
	; pass hands DeferHeavy to its registrar, which queues it at its own rank.
	Assert(InStr(_DriverFuncBody("RegisterAllHotstrings"), "_HS_RegisterAutocorrection(DeferHeavy)"),
		"the boot pass defers the autocorrection, a live rebuild registers it inline")
	Assert(InStr(_DriverFuncBody("_HS_RegisterAutocorrection"), "_HS_DeferAutocorrection()")
		and InStr(_DriverFuncBody("_HS_DeferAutocorrection"), "HSE_DeferRegistration("),
		"the autocorrection rows queue behind a sequence block reserved at their boot position")
}

Test("hotstrings: ready publishes the registry, the trigger index follows it, emoji/symbol rows at their reserved rank",Test_HotstringsReadyMeansCompleteRegistryAndPreview)
