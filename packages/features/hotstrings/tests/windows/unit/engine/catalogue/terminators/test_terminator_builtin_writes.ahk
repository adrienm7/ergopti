; tests/unit/hotstrings/engine/catalogue/terminators/test_terminator_builtin_writes.ahk

; ==============================================================================
; MODULE: Writes of the Shipped Delimiters
; DESCRIPTION:
; What switching a shipped delimiter stores (only what differs from the
; catalogue), what the engine reads after it, and what a refused write, a
; missing owner or an unreadable old configuration leave alone.
; ==============================================================================

#Requires AutoHotkey v2.0

global _HTBW_WORD := " `t`r`n★,;.!?:"

; The updates of one write as text: section.key=value, "-" for a deleted leaf.
_HTBW_Written(Updates) {
	Text := ""
	for Update in Updates
		Text .= (A_Index > 1 ? " " : "") . SubStr(Update.Section, StrLen("hotstrings.") + 1) . "." . Update.Key . "="
			. (Update.HasOwnProp("Delete") ? "-" : Update.Value.Value)
	return Text
}

; Commits Changes on a configuration that holds Extra and returns what was written.
_HTBW_Commit(Extra, Changes) {
	global _HSDT_WrittenUpdates
	Written := ""
	Body() {
		AssertTrue(HotstringsTerminatorBuiltinCommit(Changes, _HSDT_AcceptWriter) == 1)
		Written := _HSDT_WrittenUpdates.Length ? _HTBW_Written(_HSDT_WrittenUpdates[1]) : "nothing"
	}
	; A configuration is prepared once per path, so each has its own.
	static Writes := 0
	Writes += 1
	_HTBS_Run("write-" . Writes, Extra, Body)
	return Written
}





; =======================================
; =======================================
; ======= 1/ What a switch stores =======
; =======================================
; =======================================

_HTBW_OnlyDifferences() {
	States := "[hotstrings.terminator_states]`n", Consume := "[hotstrings.terminator_consume]`n"
	for Row in [["", Map("comma", Map("enabled", 0)), "terminator_states.comma=0"],
			["", Map("comma", Map("enabled", 1)), "nothing"], ["", Map("slash", Map("enabled", 1)), "terminator_states.slash=1"],
			["", Map("slash", Map("enabled", 0)), "nothing"], ["", Map("comma", Map("consume", 1)), "terminator_consume.comma=1"],
			["", Map("star", Map("consume", 0)), "terminator_consume.star=0"], ["", Map("star", Map("consume", 1)), "nothing"],
			["", Map("comma", Map()), "nothing"], ["", Map(), "nothing"],
			[States . "comma = false`n", Map("comma", Map("enabled", 1)), "terminator_states.comma=-"],
			[States . "comma = false`n", Map("comma", Map("enabled", 0)), "nothing"],
			[States . "comma = true`n", Map("comma", Map("enabled", 0)), "terminator_states.comma=0"],
			[States . "comma = true`n", Map("comma", Map("enabled", 1)), "terminator_states.comma=-"],
			[Consume . "star = false`n", Map("star", Map("consume", 1)), "terminator_consume.star=-"],
			["", Map("comma", Map("enabled", 0, "consume", 1)), "terminator_consume.comma=1 terminator_states.comma=0"]]
		AssertEqual(Row[3], _HTBW_Commit(Row[1], Row[2]), "on a configuration with: " . Row[1])
}
Test("delimiter writes: only what differs from the catalogue is stored (terminator-builtin-writes)", _HTBW_OnlyDifferences)

_HTBW_WrongChanges() {
	_HTBS_Run("wrong", "", Body)
	Body() {
		global _HSDT_WriteCalls
		for Row in [["TypeError", "require a Map", "comma"], ["ValueError", "'5' is not", Map(5, Map("enabled", 1))],
				["ValueError", "'mine' is not", Map("mine", Map("enabled", 1))], ["TypeError", "requires a Map", Map("comma", 1)],
				["TypeError", "A delimiter enabled state is a strict Boolean.", Map("comma", Map("enabled", "1"))], ["TypeError", "enabled state", Map("comma", Map("enabled", 2))],
				["TypeError", "consume state", Map("comma", Map("consume", -1))]]
			_HTRR_Refuses(Row[1], Row[2], HotstringsTerminatorBuiltinCommit.Bind(Row[3], _HSDT_AcceptWriter), Row[2])
		AssertEqual(0, _HSDT_WriteCalls, "a wrong request writes nothing")
	}
}
Test("delimiter writes: a wrong change says what is wrong (terminator-builtin-writes)", _HTBW_WrongChanges)

_HTBW_EngineFollows() {
	_HTBS_Run("follows", "", Body)
	Body() {
		global _HTBW_WORD, HSE_WORD_TERMINATORS, HSE_CONSUMED_DELIMITERS, _HotstringsTerminatorRecords, ConfigurationFile
		AssertTrue(HotstringsTerminatorBuiltinCommit(Map("comma", Map("enabled", 0), "period", Map("consume", 1))) == 1)
		AssertTrue(HSE_WORD_TERMINATORS == StrReplace(_HTBW_WORD, ","), "the comma ends no word any more")
		AssertTrue(HSE_CONSUMED_DELIMITERS == "★.", "the period is taken away with the word")
		AssertTrue(_HotstringsTerminatorRecords.Source == FSReadUtf8Exact(ConfigurationFile), "the owner follows the file")
		AssertTrue(HotstringsTerminatorToggle("comma") == 1)
		AssertTrue(HSE_WORD_TERMINATORS == _HTBW_WORD, "switched back")
		AssertTrue(HotstringsTerminatorToggle("comma") == 1)
		AssertFalse(InStr(HSE_WORD_TERMINATORS, ","), "and off again")
		AssertTrue(HotstringsTerminatorToggle("mine") == 0, "an unknown delimiter is not switched")
		AssertTrue(HotstringsTerminatorRestoreBuiltin() == 1)
		AssertTrue(HSE_WORD_TERMINATORS == _HTBW_WORD && HSE_CONSUMED_DELIMITERS == "★", "the catalogue again")
		Hotstrings := TOML_ParseDocument(FSReadUtf8Exact(ConfigurationFile)).Get("hotstrings", Map())
		for Leaf in ["terminator_states", "terminator_consume"]
			AssertEqual(0, Hotstrings.Get(Leaf, Map()).Count, "and nothing of it left in the file")
	}
}
Test("delimiter writes: the engine follows each saved switch (terminator-builtin-writes)", _HTBW_EngineFollows)

_HTBW_AllAtOnce() {
	Extra := '[[hotstrings.terminators]]`nkey = "mine"`nchar = "¤"`nlabel = "Mine"`nconsume = false`n'
	_HTBS_Run("all", Extra, Body)
	Body() {
		global HSE_WORD_TERMINATORS, HSE_CONSUMED_DELIMITERS, _HotstringsTerminatorRecords
		AssertTrue(HotstringsTerminatorSetAll(false) == 1)
		AssertTrue(HSE_WORD_TERMINATORS == "¤", "only the user's own is left")
		AssertTrue(HSE_CONSUMED_DELIMITERS == "")
		AssertTrue(HotstringsTerminatorSetAll(true) == 1)
		for Key, State in _HotstringsTerminatorRecords.Builtin
			AssertTrue(State.Enabled, Key . " is on")
		AssertTrue(InStr(HSE_WORD_TERMINATORS, "/") && InStr(HSE_WORD_TERMINATORS, "¤"))
	}
}
Test("delimiter writes: all are switched at once, the user's own left alone (terminator-builtin-writes)", _HTBW_AllAtOnce)





; =======================================
; =======================================
; ======= 2/ What changes nothing =======
; =======================================
; =======================================

_HTBW_Refused() {
	_HTBS_Run("write-refused", "", Body)
	Body() {
		global HSE_WORD_TERMINATORS, _HotstringsTerminatorRecords, _HTBW_WORD, _HSDT_WriteCalls, _HSDT_NotifyCalls
		for Act in [HotstringsTerminatorToggle.Bind("comma"), HotstringsTerminatorSetAll.Bind(false),
				HotstringsTerminatorMigrateStrings.Bind("x", "x")] {
			_HSDT_ResetFakes()
			AssertTrue(Act.Call(_HSDT_FalseWriter, _HSDT_Notify) == 0)
			AssertEqual(1, _HSDT_WriteCalls)
			AssertEqual(1, _HSDT_NotifyCalls, "the user is told")
			AssertTrue(HSE_WORD_TERMINATORS == _HTBW_WORD, "the engine keeps what is stored")
			AssertTrue(_HotstringsTerminatorRecords.Builtin["comma"].Enabled)
		}
		Owner := _HotstringsTerminatorRecords
		_HotstringsTerminatorRecords := 0
		_HSDT_ResetFakes()
		try {
			for Act in [HotstringsTerminatorToggle.Bind("comma"), HotstringsTerminatorSetAll.Bind(false), HotstringsTerminatorRestoreBuiltin,
					HotstringsTerminatorBuiltinCommit.Bind(Map("comma", Map("enabled", 0))), HotstringsTerminatorMigrateStrings.Bind("x", "x")]
				AssertTrue(Act.Call(_HSDT_AcceptWriter, _HSDT_Notify) == 0, "before the delimiters are read")
		} finally _HotstringsTerminatorRecords := Owner
		AssertEqual(0, _HSDT_WriteCalls)
	}
}
Test("delimiter writes: a refused write leaves the engine as it was (terminator-builtin-writes)", _HTBW_Refused)

; What the engine, the menu and the file hold of the shipped delimiters.
_HTBW_Held() {
	global HSE_WORD_TERMINATORS, HSE_CONSUMED_DELIMITERS, _HotstringsTerminatorRecords, ConfigurationFile
	Text := HSE_WORD_TERMINATORS . "|" . HSE_CONSUMED_DELIMITERS . "|" . FSReadUtf8Exact(ConfigurationFile)
	for Key, State in _HotstringsTerminatorRecords.Builtin
		Text .= "|" . Key . State.Enabled . State.Consume
	for Leaf in ["enabled", "consume"]
		for Key, Value in _HotstringsTerminatorRecords.Stored[Leaf]
			Text .= "|" . Leaf . Key . Value
	return Text
}

; Each command of the menu over choices of the user's own, with a save that is
; refused, by its answer or by an error.
_HTBW_MenuRefused() {
	Extra := "[hotstrings.terminator_states]`ncomma = false`n[hotstrings.terminator_consume]`nstar = false`n"
	_HTBS_Run("menu-refused", Extra, Body)
	Body() {
		global _HSDT_NotifyCalls
		Acts := Map("a switch", _HS_DelimToggleEntry.Bind("comma"), "a consumption", _HS_DelimToggleConsume.Bind("star", "Star"),
			"all on", _HS_DelimSetAll.Bind(true), "the reset", _HS_DelimReset)
		Before := _HTBW_Held()
		for Name, Act in Acts
			for Writer in [_HSDT_FalseWriter, (*) => _HOR_Throw()] {
				_HSDT_ResetFakes()
				AssertFalse(Act.Call(Writer, _HSDT_Notify), Name)
				AssertExact(Before, _HTBW_Held(), Name . ": the engine, the menu and the file agree")
				AssertEqual(0, _HSDT_NotifyCalls, Name . ": nothing says it was saved")
			}
		for Name, Act in Acts {
			AssertTrue(Act.Call(0, _HSDT_Notify), Name . " once the file can be written")
			AssertFalse(_HTBW_Held() == Before, Name), Before := _HTBW_Held()
		}
	}
}
Test("delimiter writes: a menu command that cannot be saved changes nothing (terminator-builtin-writes)", _HTBW_MenuRefused)

_HTBW_UnreadableLists() {
	for Extra in ["hotstrings = 5`n", "[hotstrings]`nterminators = 5`n", "[hotstrings]`nterminator_states = 5`n"]
		_HTR_WithRuntime(Body.Bind(Extra))
	Body(Source) {
		global _HSDT_WriteCalls
		_HSDT_ResetFakes()
		HotstringsTerminatorRecordsInit(Source)
		Told := []
		_HUI_With([[LoggerError, _HUI_Note(Told, "error")]], () => AssertTrue(HotstringsTerminatorMigrateStrings(".¤", "¤", _HSDT_AcceptWriter) == 0, Source))
		AssertExact("error:HotstringsConfig|Delimiter migration refused: the record/state namespace is not addressable.", _HUI_Join(Told, ";"))
		AssertEqual(0, _HSDT_WriteCalls, "a configuration that cannot be read is not written: " . Source)
	}
}
Test("delimiter writes: the old strings wait while the list is unreadable (terminator-builtin-writes)", _HTBW_UnreadableLists)

_HTBW_OldStrings() {
	_HTBS_Run("old", "", Body)
	Body() {
		global _HTBW_WORD, _HSDT_WrittenUpdates, _HSDT_WriteCalls
		AssertTrue(HotstringsTerminatorMigrateStrings("", "", _HSDT_AcceptWriter) == 1)
		AssertEqual(0, _HSDT_WriteCalls, "without old strings nothing is written")
		Broken := Chr(0xD800), Told := []
		Move(Word, Consumed) => _HUI_With([[LoggerWarn, _HUI_Note(Told, "warning")], [LoggerInfo, _HUI_Note(Told, "info")]],
			() => AssertTrue(HotstringsTerminatorMigrateStrings(Word, Consumed, _HSDT_AcceptWriter) == 1))
		Move(_HTBW_WORD . Broken, "")
		AssertEqual(0, _HSDT_WriteCalls, "half a character is dropped")
		AssertExact("warning:HotstringsConfig|A delimiter of the old word_delimiters string is not a single character and is dropped.", _HUI_Join(Told, ";"), "and the log says so")
		Told.Length := 0
		Move(_HTBW_WORD . "¤€¤", "★€")
		AssertExact("info:HotstringsConfig|Delimiter strings of the override file migrated to config.toml leaves.", _HUI_Join(Told, ";"))
		Records := _HSDT_WrittenUpdates[1]
		AssertEqual(1, Records.Length, "one list, no leaf")
		AssertTrue(Records[1].Section == "hotstrings" && Records[1].Key == "terminators")
		Rows := Records[1].Value
		AssertEqual(2, Rows.Length, "a character twice in the string is one delimiter")
		AssertTrue(Rows[1]["key"] == "custom_A4" && Rows[1]["char"] == "¤" && Rows[1]["label"] == "¤")
		AssertTrue(Rows[1]["consume"].Value == 0 && Rows[2]["consume"].Value == 1)
		AssertTrue(Rows[2]["key"] == "custom_20AC")
	}
}
Test("delimiter writes: the old strings become a list of the user's own (terminator-builtin-writes)", _HTBW_OldStrings)

; Before the owner exists there is nothing to restore: no write and no error.
_HTBW_RestoreWithoutOwner() {
	_HTR_WithRuntime(Body)
	Body() {
		Errors := []
		Restored := _HUI_With([[LoggerError, (Args*) => Errors.Push(_HUI_Join(Args))]], () => HotstringsTerminatorRestoreBuiltin())
		AssertExact(0, Restored, "nothing is restored")
		AssertExact("", _HUI_Join(Errors), "and no write was attempted")
	}
}
Test("delimiter writes: no owner, nothing to restore (terminator-builtin-writes)", _HTBW_RestoreWithoutOwner)
