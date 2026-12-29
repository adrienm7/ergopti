; tests/unit/settings/engine/migration/journal/test_transition_guarded_port_faults.ahk

; ==============================================================================
; MODULE: Guarded Transition Port Faults
; DESCRIPTION:
; What the guarded native port of config.toml refuses, and in which words, when
; one ownership or producer check fails, when the file holds other bytes, and
; what each of its calls spends of the registry comparison budget.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Harness =======
; ==========================
; ==========================

; Runs Body(Rig) over a config.toml, owned with its locator, and a planned image.
; Fresh plans the creation of a file that does not exist yet.
_TGP_Over(Body, Fresh := false) {
	Fixture := _ScopeOwnerFixture('[llm]`nmodel = "a"`n')
	Rig := { fixture: Fixture, dir: Fixture.directory, locator: Fixture.options["locator"],
		path: Fresh ? Fixture.directory . "\fresh\config.toml" : Fixture.path,
		old: Fresh ? "" : Fixture.source, planned: _CMJFixtureCurrentSource('[llm]`nmodel = "A"`n') }
	if Fresh
		DirCreate(Fixture.directory . "\fresh")
	Rig.bundle := _ConfigWriteTerminalTryAcquire([Rig.path, Rig.locator])
	try {
		AssertTrue(Rig.bundle is Object)
		Body(Rig)
	} finally {
		Refusals := _TOML_WriteRefusals(), Key := _TOML_WriteRefusalKey(Rig.path)
		if Refusals.Has(Key)
			Refusals.Delete(Key)
		_ConfigWriteTerminalRelease(Rig.bundle)
		_ScopeOwnerCleanup(Fixture)
	}
}

_TGP_Guard(Rig) {
	return _ConfigTransitionGuardedProductionPort(Rig.locator, Rig.bundle,
		[ConfigTransitionPresentTarget(Rig.path, Rig.planned)])
}

; Settings written by a later version than this one, which it must never publish.
_TGP_Newer() {
	return "_meta.schema_version = " . (ConfigMigrateCurrentVersion() + 1) . "`n"
}

; What Fn answers, or the message it throws.
_TGP_Told(Fn) {
	try return Fn()
	catch as Err
		return Err.Message
}

; The distinct answers of Fn when each question of a kind fails in turn, in the
; order they first appear, until Fn runs through with no question left.
_TGP_Sweep(Hurt, Fn) {
	static MOST := 80
	Seen := [], Last := ""
	loop MOST {
		Fault := _TRS_Fault(A_Index)
		Told := _TGP_Told(() => Hurt(Fault, Fn))
		if !Fault.struck
			return { refusals: Seen, answer: Told }
		if Told !== Last
			Seen.Push(Told), Last := Told
	}
	throw Error("more than " . MOST . " questions")
}

; FSConfigDeleteStrict is checked by the guarded port alone, never by the schema.
_TGP_Producer(Fault, Fn) {
	return _TRS_ProducerFault(FSConfigDeleteStrict, Fault, Fn)
}

_TGP_Owner(Path, Fault, Fn) {
	return _TRS_OwnerFault(Path, Fault, Fn)
}

_TGP_Same(Wanted, Told, Label) {
	AssertEqual(_TGP_Join(Wanted), _TGP_Join(Told), Label)
}

_TGP_Join(List) {
	Text := ""
	for Item in List
		Text .= Item . "`n"
	return Text
}

global _TGP_BEFORE := "The actual guarded native callback owner was withdrawn before dispatch"
global _TGP_DURING := "The actual guarded native callback owner was withdrawn during dispatch"





; ===============================
; ===============================
; ======= 2/ Construction =======
; ===============================
; ===============================

_TGP_EveryConstructionCheckIsNamed() {
	_TGP_Over(Body)
	Body(Rig) {
		Build := () => HasMethod(_TGP_Guard(Rig).noop, "Call")
		Swept := _TGP_Sweep(_TGP_Producer, Build)
		_TGP_Same(["The original configuration native producer was modified",
			"The actual native transition port owner was withdrawn before source read", _TGP_BEFORE, _TGP_DURING,
			"The actual native transition port owner was withdrawn during source read", _TGP_BEFORE, _TGP_DURING],
			Swept.refusals, "producer checks")
		AssertEqual(1, Swept.answer)
		Swept := _TGP_Sweep(_TGP_Owner.Bind(Rig.locator), Build)
		_TGP_Same(["The actual transition lacks its native locator owner", _TGP_BEFORE, _TGP_DURING,
			_TGP_BEFORE, _TGP_DURING], Swept.refusals, "locator checks")
		AssertEqual(1, Swept.answer)
	}
}
Test("guarded port: each check of its construction has its own refusal (guarded-port-construction)",
	_TGP_EveryConstructionCheckIsNamed)

_TGP_ConstructionRefusalsAreWorded() {
	_TGP_Over(Body)
	Body(Rig) {
		Make(Specs, Recovery := false, Locator := "") {
			return _TGP_Told(() => _ConfigTransitionGuardedProductionPort(Locator || Rig.locator, Rig.bundle,
				Specs, Recovery))
		}
		AssertEqual("The actual native recovery WAL is unavailable", Make([], true))
		AssertEqual("The actual transition lacks its native locator owner", Make("no list"))
		AssertEqual("The actual transition lacks its native locator owner", Make([], , Rig.dir . "\other.toml"))
		AssertEqual("The complete configuration transition candidate was refused",
			Make([ConfigTransitionPresentTarget(Rig.path, _TGP_Newer())]))
	}
	_TGP_Over(Refused)
	Refused(Rig) {
		TOML_RefuseWrites(Rig.path, "guarded port fixture")
		Result := ConfigTransitionCommitOwned(Rig.locator, [ConfigTransitionPresentTarget(Rig.path, Rig.planned)],
			Rig.bundle)
		AssertEqual("retry/source_schema_admission_refused/"
			. "The genuine transition target source/schema could not be constructed", _TRC_Told(Result))
		AssertEqual("ok/absent", _TRC_Why(Result["rollback"]), "no journal was written")
		AssertFalse(Result.Has("barrier_retained"))
		AssertEqual(Rig.old, FSReadUtf8Exact(Rig.path))
	}
}
Test("guarded port: a refused construction says why and changes nothing (guarded-port-refusals)",
	_TGP_ConstructionRefusalsAreWorded)

_TGP_ANewSettingsFileIsGuardedToo() {
	_TGP_Over(Body, true)
	Body(Rig) {
		AssertFalse(ConfigMigrateBoot(Rig.path, "known"), "nobody has read this file yet")
		Result := ConfigTransitionCommitOwned(Rig.locator,
			[ConfigTransitionPresentTarget(Rig.path, _TGP_Newer())], Rig.bundle)
		AssertEqual("retry/source_schema_admission_refused/The complete configuration transition candidate was refused",
			_TRC_Told(Result))
		AssertFalse(FileExist(Rig.path), "a settings file this version cannot read is never created")
		Native := _TGP_Guard(Rig), Stage := Rig.dir . "\stage.tmp"
		AssertEqual(1, Native.noop.Call(Rig.path, "", 0), "the absent file is a planned image")
		AssertEqual(1, Native.port["delete"].Call(Rig.path), "deleting it again is harmless")
		AssertTrue(FSWriteDurable(Stage, Rig.planned))
		AssertEqual(1, Native.port["move_replace"].Call(Stage, Rig.path))
		AssertEqual(Rig.planned, FSReadUtf8Exact(Rig.path))
	}
}
Test("guarded port: a settings file being created is guarded like any other (guarded-port-fresh)",
	_TGP_ANewSettingsFileIsGuardedToo)





; ============================
; ============================
; ======= 3/ Its calls =======
; ============================
; ============================

_TGP_EveryReadCheckIsNamed() {
	_TGP_Over(Body)
	Body(Rig) {
		Port := _TGP_Guard(Rig).port
		Withdrawn := "The native transition source owner was withdrawn"
		Late := "The actual guarded native read owner was withdrawn before source admission"
		for Hurt in [_TGP_Producer, _TGP_Owner.Bind(Rig.locator)] {
			Swept := _TGP_Sweep(Hurt, () => Port["read"].Call(Rig.path))
			_TGP_Same([Withdrawn, _TGP_BEFORE, _TGP_DURING, Late], Swept.refusals, "read checks " . A_Index)
			AssertEqual(Rig.old, Swept.answer)
		}
		AssertTrue(FSWriteDurable(Rig.path, Rig.planned . "# foreign`n"))
		AssertEqual("The actual transition target source changed outside its admitted images",
			_TGP_Told(() => Port["read"].Call(Rig.path)))
	}
}
Test("guarded port: each check of a read has its own refusal (guarded-port-read)", _TGP_EveryReadCheckIsNamed)

; A refused effect answers exactly 0, or throws one of the two dispatch refusals.
_TGP_OnlyRefusals(Swept, Label) {
	AssertTrue(Swept.refusals.Length > 0, Label)
	AssertEqual(0, Swept.refusals[1], Label . ": the first check answers 0")
	for Told in Swept.refusals
		AssertTrue(Told == 0 || Told == _TGP_BEFORE || Told == _TGP_DURING, Label . " answered " . Told)
	AssertEqual(1, Swept.answer, Label . ": the call succeeds once every check holds")
}

_TGP_EveryEffectCheckStopsTheEffect() {
	_TGP_Over(Body)
	Body(Rig) {
		Native := _TGP_Guard(Rig), Port := Native.port
		Stage := Rig.dir . "\stage.tmp", Free := Rig.dir . "\free.txt"
		for Hurt in [_TGP_Producer, _TGP_Owner.Bind(Rig.locator), _TGP_Owner.Bind(Rig.path)] {
			Kind := " check kind " . A_Index
			AssertTrue(FSWriteDurable(Rig.path, Rig.old) && FSWriteDurable(Stage, Rig.planned))
			_TGP_OnlyRefusals(_TGP_Sweep(Hurt, () => Native.noop.Call(Rig.path, Rig.old, 1)), "keep" . Kind)
			_TGP_OnlyRefusals(_TGP_Sweep(Hurt, () => Port["move_replace"].Call(Stage, Rig.path)), "replace" . Kind)
			AssertEqual(Rig.planned, FSReadUtf8Exact(Rig.path))
			if A_Index == 3
				break
			AssertTrue(FSWriteDurable(Stage, "free"))
			_TGP_OnlyRefusals(_TGP_Sweep(Hurt, () => Port["move_create"].Call(Stage, Free)), "create" . Kind)
			AssertEqual("free", FSReadUtf8Exact(Free))
			_TGP_OnlyRefusals(_TGP_Sweep(Hurt, () => Port["delete"].Call(Free)), "delete" . Kind)
			AssertFalse(FileExist(Free))
		}
	}
}
Test("guarded port: any single failed check stops a durable effect (guarded-port-effects)",
	_TGP_EveryEffectCheckStopsTheEffect)

_TGP_OnlyTheExactImageIsKept() {
	_TGP_Over(Body)
	Body(Rig) {
		Native := _TGP_Guard(Rig), Free := Rig.dir . "\free.txt"
		AssertEqual(0, Native.noop.Call(Rig.path, Rig.planned, 1),
			"the planned image, one letter case away, is not there yet")
		AssertEqual(0, Native.noop.Call(Rig.path, "", 0), "the file exists")
		AssertEqual(1, Native.noop.Call(Rig.path, Rig.old, 1))
		AssertTrue(FSWriteDurable(Free, "free"))
		AssertEqual(1, Native.noop.Call(Free, "free", 1), "a file without settings only needs its bytes")
		AssertEqual(0, Native.noop.Call(Free, "FREE", 1))
	}
}
Test("guarded port: a file is kept only with its exact bytes (guarded-port-keep)", _TGP_OnlyTheExactImageIsKept)

; A file changed since the port was built is read again before each effect.
_TGP_BytesWrittenSinceAreKept() {
	Foreign := "written by someone else"
	Keep(Rig, Stage, Methods) {
		for Method in Methods {
			Port := _TGP_Guard(Rig).port
			AssertTrue(FSWriteDurable(Rig.path, Foreign) && FSWriteDurable(Stage, Rig.planned))
			AssertEqual(0, Method == "delete" ? Port["delete"].Call(Rig.path) : Port[Method].Call(Stage, Rig.path),
				Method . " over foreign bytes")
			AssertEqual(Foreign, FSReadUtf8Exact(Rig.path), Method . " keeps them")
			AssertEqual(1, FSDeleteStrict(Rig.path))
			if Rig.old != ""
				AssertTrue(FSWriteDurable(Rig.path, Rig.old))
		}
	}
	_TGP_Over(Changed)
	Changed(Rig) => Keep(Rig, Rig.dir . "\stage.tmp", ["move_replace"])
	_TGP_Over(Born, true)
	Born(Rig) {
		Keep(Rig, Rig.dir . "\stage.tmp", ["move_replace", "delete"])
		Port := _TGP_Guard(Rig).port
		AssertTrue(FSWriteDurable(Rig.path, Rig.planned))
		AssertEqual(1, Port["delete"].Call(Rig.path), "the planned file is taken back")
		AssertFalse(FileExist(Rig.path))
	}
}
Test("guarded port: bytes written since the port was built are kept (guarded-port-foreign)",
	_TGP_BytesWrittenSinceAreKept)

_TGP_OnlyEffectsSpendTheBudget() {
	_TGP_Over(Body)
	Body(Rig) {
		global ConfigTransitionGuardCompareBudget, ConfigMigrateRegistryDeepCompares
		Native := _TGP_Guard(Rig), Port := Native.port
		Stage := Rig.dir . "\stage.tmp", Free := Rig.dir . "\free.txt"
		Spent(Name, Want, Fn) {
			Before := ConfigTransitionGuardCompareBudget["capture_transition"]
			Compared := ConfigMigrateRegistryDeepCompares
			Fn()
			AssertEqual(Want, ConfigTransitionGuardCompareBudget["capture_transition"] - Before, Name . " budget")
			AssertTrue(ConfigMigrateRegistryDeepCompares - Compared <= Want, Name . " compares within its budget")
		}
		Port["read"].Call(Rig.path)
		Spent("exists", 0, () => Port["exists"].Call(Rig.path))
		Spent("read", 0, () => Port["read"].Call(Rig.path))
		Spent("bounded read", 0, () => Port["read_bounded"].Call(Rig.path, 65536))
		Spent("hash", 0, () => Port["hash"].Call("text"))
		Spent("write", 2, () => AssertEqual(1, Port["write_create_durable"].Call(Stage, "free")))
		Spent("create", 2, () => AssertEqual(1, Port["move_create"].Call(Stage, Free)))
		Spent("delete", 2, () => AssertEqual(1, Port["delete"].Call(Free)))
		Spent("keep", 2, () => AssertEqual(1, Native.noop.Call(Rig.path, Rig.old, 1)))
		AssertTrue(FSWriteDurable(Stage, Rig.planned))
		Spent("replace", 2, () => AssertEqual(1, Port["move_replace"].Call(Stage, Rig.path)))
		for Request, Total in ConfigTransitionGuardCompareBudget
			AssertEqual(0, Mod(Total, 2), Request . ": every guard is compared in pairs, from zero")
		AssertEqual(2, ConfigTransitionGuardCompareBudget.Count)
	}
}
Test("guarded port: only durable effects spend the comparison budget (guarded-port-budget)",
	_TGP_OnlyEffectsSpendTheBudget)
