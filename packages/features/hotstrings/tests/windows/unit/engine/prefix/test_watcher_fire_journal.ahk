; tests/unit/hotstrings/engine/prefix/test_watcher_fire_journal.ahk

; ==============================================================================
; MODULE: Expansions Waiting for the Journal
; DESCRIPTION:
; An expansion is written in the journal a moment after its key. The rows wait
; through a pause, keep their order when a write is refused, and are all written
; before the driver stops.
; ==============================================================================

#Requires AutoHotkey v2.0

; What a waiting row holds, in the order of its fields.
_HFJ_Rows() {
	global _HSE_FireLogQueue
	Text := ""
	for Row in _HSE_FireLogQueue
		Text .= (A_Index > 1 ? " " : "") . _HUI_Join([Row.Trigger, Row.Replacement, Row.HType, Row.Category, Row.Section, Row.IsPrivate])
	return Text
}

_HFJ_Triggers() {
	global _HSE_FireLogQueue
	Text := ""
	for Row in _HSE_FireLogQueue
		Text .= Row.Trigger
	return Text
}

; Who owns the next write: armed or not, for which life, with which timer.
_HFJ_Lease() {
	global _HSE_FireLogScheduled, _HSE_FireLogScheduledGeneration, _HSE_FireLogTimer
	return _HSE_FireLogScheduled . "|" . _HSE_FireLogScheduledGeneration . "|" . _HSE_FireLogTimer
}

_HFJ_Queued() {
	Calls := []
	Body() {
		AssertExact(1, _HSE_QueueFireLog("ct", "c'est", "star", "rolls", "ct"))
		AssertExact(1, _HSE_QueueFireLog("dt", (*) => "today", "endchar", "dynamic", "date", "yes"))
		AssertExact("ct|c'est|star|rolls|ct|0 dt||endchar|dynamic|date|1", _HFJ_Rows(), "a computed text is never kept")
		AssertExact("arm: arm:", _HWX_Take(Calls))
		Suspend(true)
		AssertExact(0, _HSE_QueueFireLog("ab", "x", "star", "rolls", "ct"))
		AssertExact("ctdt", _HFJ_Triggers() . _HWX_Take(Calls), "nothing is added while paused")
	}
	_HWX_Scene([[_HSE_ArmFireLogDrain, _HUI_Note(Calls, "arm")]], Body)
}
Test("fire journal: an expansion waits with all it needs (watcher-fire-journal)", _HFJ_Queued)

_HFJ_Armed() {
	Calls := [], Later := [], Refuses := false
	After(Seconds, Task, Args*) {
		Later.Push(Task), Calls.Push("after:" . Round(Seconds * 1000, 3) . "|" . Args.Length)
		if Refuses
			throw Error("no timer")
		return "timer"
	}
	Body() {
		global _HSE_FireLogQueue, _HSE_FireLogScheduled, _HSE_FireLogScheduledGeneration, _HSE_FireLogTimer
		AssertExact("0 0|-1|0", _HSE_ArmFireLogDrain() . " " . _HFJ_Lease(), "nothing waits")
		_HSE_FireLogQueue := [1]
		Suspend(true)
		AssertExact("0 0|-1|0", _HSE_ArmFireLogDrain() . " " . _HFJ_Lease(), "the driver is paused")
		Suspend(false)
		AssertExact("1 1|6|timer after:90.000|0", _HSE_ArmFireLogDrain() . " " . _HFJ_Lease() . " " . _HWX_Take(Calls), "one write is armed")
		AssertExact("0", _HSE_ArmFireLogDrain() . _HWX_Take(Calls), "and only one")
		Later[1].Call()
		AssertExact("drain:6", _HWX_Take(Calls), "for this life of the watcher")
		_HSE_FireLogScheduled := false, Refuses := true
		AssertExact("0 0|-1|0", _HSE_ArmFireLogDrain() . " " . _HFJ_Lease(), "a refused timer leaves the next expansion free to try")
		_HWX_Take(Calls), _HSE_FireLogTimer := "old"
		AssertExact("1 1|6|0", _HSE_ArmFireLogDrain(false) . " " . _HFJ_Lease() . _HWX_Take(Calls), "owned without a timer")
	}
	_HWX_Scene([[TimerAfter, After], [_HSE_DrainFireLog, _HUI_Note(Calls, "drain")]], Body, Map("_PrefixDeferredGeneration", 6))
}
Test("fire journal: one write is armed for all that waits (watcher-fire-journal)", _HFJ_Armed)

; A list another key changes while it is read: Looks holds what each one sees.
_HFJ_Shared(Looks) {
	Look(This) {
		global _HSE_FireLogScheduled
		Seen := Looks.RemoveAt(1)
		if (Seen == "taken")
			_HSE_FireLogScheduled := true
		return Seen == "taken" ? 1 : Seen
	}
	return {}.DefineProp("Length", { Get: Look })
}

_HFJ_TakenMeanwhile() {
	Calls := []
	Body() {
		global _HSE_FireLogQueue
		_HSE_FireLogQueue := _HFJ_Shared([0])
		AssertExact("0 0|-1|0", _HSE_ArmFireLogDrain() . " " . _HFJ_Lease() . _HWX_Take(Calls), "already written")
		_HSE_FireLogQueue := _HFJ_Shared(["taken"])
		AssertExact("0 1|-1|0", _HSE_ArmFireLogDrain() . " " . _HFJ_Lease() . _HWX_Take(Calls), "already armed")
	}
	_HWX_Scene([[TimerAfter, _HUI_Note(Calls, "after", "timer")]], Body)
}
Test("fire journal: a key that arms the write first keeps it (watcher-fire-journal)", _HFJ_TakenMeanwhile)

_HFJ_Lifecycle() {
	Calls := [], Drained := 1
	Drain(Args*) => (Calls.Push("drain:" . _HUI_Join(Args) . "|" . _HFJ_Lease()), Drained)
	Body() {
		global _HSE_FireLogQueue, _HSE_FireLogTimer, _HSE_FireLogScheduled, _HSE_FireLogScheduledGeneration
		HotstringPrefixWatcherOnSuspend()
		AssertExact("incomplete: void: clear:", _HWX_Take(Calls), "a pause retires the timers and the bubble")
		AssertExact("armed armed arm:1 arm:0", HotstringPrefixWatcherOnResume() . " " . HotstringPrefixWatcherOnResume(false) . " " . _HWX_Take(Calls))
		AssertExact("1", HotstringPrefixWatcherPrepareShutdown() . _HWX_Take(Calls), "nothing to write")
		AssertExact("1 void: clear:", HotstringPrefixWatcherOnShutdown() . " " . _HWX_Take(Calls))
		_HSE_FireLogQueue := [1], _HSE_FireLogTimer := "timer"
		AssertExact("1 cancel:timer drain:4|0|1|4|0", HotstringPrefixWatcherPrepareShutdown() . " " . _HWX_Take(Calls), "the rows are written before anything stops")
		_HSE_FireLogScheduled := false, _HSE_FireLogScheduledGeneration := -1
		AssertExact("1 void: clear: drain:4|0|1|4|0", HotstringPrefixWatcherOnShutdown() . " " . _HWX_Take(Calls))
		_HSE_FireLogScheduled := false, Drained := 0
		AssertExact("0 cancel:0 drain:4|0|1|4|0 arm:", HotstringPrefixWatcherPrepareShutdown() . " " . _HWX_Take(Calls), "a refusal is tried again if the driver stays")
		Suspend(true)
		AssertExact("0 cancel:0 drain:4|0|1|4|0", HotstringPrefixWatcherPrepareShutdown() . " " . _HWX_Take(Calls), "at the end of the pause otherwise")
	}
	_HWX_Scene([[_PrefixRevokeIncompleteFragments, _HUI_Note(Calls, "incomplete")], [_PrefixInvalidateDeferredEffects, _HUI_Note(Calls, "void")],
		[HotstringPrefixWatcherClearVisibleDecisions, _HUI_Note(Calls, "clear")], [_HSE_ArmFireLogDrain, _HUI_Note(Calls, "arm", "armed")],
		[TimerCancel, _HUI_Note(Calls, "cancel")], [_HSE_DrainFireLog, Drain]], Body, Map("_PrefixDeferredGeneration", 4))
}
Test("fire journal: it waits through a pause and is written before a stop (watcher-fire-journal)", _HFJ_Lifecycle)

_HFJ_Voided() {
	Calls := []
	Body() {
		global _PrefixRenderTimer, _PrefixRenderScheduledGeneration
		AssertExact(5, _PrefixInvalidateDeferredEffects(), "a new life")
		AssertExact("cancel:log cancel:render 0|-1|0 0|-1", _HWX_Take(Calls) . " " . _HFJ_Lease() . " " . _PrefixRenderTimer . "|" . _PrefixRenderScheduledGeneration)
	}
	_HWX_Scene([[TimerCancel, _HUI_Note(Calls, "cancel")]], Body, Map("_PrefixDeferredGeneration", 4, "_HSE_FireLogScheduled", true,
		"_HSE_FireLogScheduledGeneration", 4, "_HSE_FireLogTimer", "log", "_PrefixRenderTimer", "render", "_PrefixRenderScheduledGeneration", 4))
	Answers := []
	Asked() {
		for Args in [[4], [3], [5], [4, true], [4, false], [3, false]]
			Answers.Push(_PrefixDeferredCanPublish(Args*))
		Suspend(true)
		Answers.Push(_PrefixDeferredCanPublish(4), _PrefixDeferredCanPublish(4, false))
	}
	_HWX_Scene([], Asked, Map("_PrefixDeferredGeneration", 4))
	AssertExact("1|0|0|0|1|0|0|1", _HUI_Join(Answers), "only this life, and not while paused")
}
Test("fire journal: what an earlier life of the watcher left can write nothing (watcher-fire-journal)", _HFJ_Voided)

_HFJ_PutBack() {
	Answers := []
	Body() {
		global _HSE_FireLogQueue
		for Start in [1, 2, 3] {
			_HSE_FireLogQueue := [8, 9]
			_HSE_RestoreFireLogSuffix([1, 2, 3], Start)
			Answers.Push(_HUI_Join(_HSE_FireLogQueue, ""))
		}
	}
	_HWX_Scene([], Body)
	AssertExact("12389|2389|389", _HUI_Join(Answers), "ahead of what came since")
}
Test("fire journal: unwritten rows go back in front, in order (watcher-fire-journal)", _HFJ_PutBack)

/**
 * Writes what waits, « a » then « b », and says what came of it.
 * @param {Map} State Global name to its value.
 * @param {Array} Args Arguments of the write.
 * @param {Func} Journal Its answer to each row, by trigger.
 * @returns {String} answer, calls, lease, what still waits.
 */
_HFJ_Drain(State, Args, Journal, More*) {
	global _HSE_FireLogQueue
	Calls := []
	Write(Trigger, Values*) {
		Guard := Values.Pop()
		Calls.Push(Trigger . ":" . _HUI_Join(Values) . "|" . Guard.Call())
		return Journal.Call(Trigger)
	}
	Body() {
		Answer := _HSE_DrainFireLog(Args*)
		return Answer . " " . _HWX_Take(Calls) . " " . _HFJ_Lease() . " " . _HFJ_Triggers()
	}
	Rows := []
	for Trigger in ["a", "b"]
		Rows.Push({ Trigger: Trigger, Replacement: StrUpper(Trigger), HType: "star", Category: "rolls", Section: "ct", IsPrivate: Trigger == "b" })
	Defaults := Map("_PrefixDeferredGeneration", 6, "_HSE_FireLogScheduled", true, "_HSE_FireLogScheduledGeneration", 6, "_HSE_FireLogTimer", "timer", "_HSE_FireLogQueue", Rows)
	for Name, Value in State
		Defaults[Name] := Value
	return _HWX_Scene([[KL_LogHotstring, Write], [TimerCancel, _HUI_Note(Calls, "cancel")], [_HSE_ArmFireLogDrain, _HUI_Note(Calls, "arm")],
		[PersonalInfoRedactForLog, (Text) => "hidden"], [LoggerError, _HWX_Log(Calls, "error")], More*], Body, Defaults)
}

_HFJ_Written() {
	Both := "a:A|star||rolls|ct|0|1 b:B|star||rolls|ct|1|1"
	for Args in [[], [6], [6, false]]
		AssertExact("1 cancel:timer " . Both . " arm: 0|-1|0 ", _HFJ_Drain(Map(), Args, (*) => ""), "every row, then what came meanwhile")
	AssertExact("1 cancel:timer " . Both . " arm: 0|-1|0 ", _HFJ_Drain(Map(), [], (*) => 1), "a journal that answers yes")
	AssertExact("0  1|6|timer ab", _HFJ_Drain(Map(), [5], (*) => ""), "an earlier life touches nothing")
	AssertExact("0 cancel:timer 0|-1|0 ab", _HFJ_Drain(Map(), [6, true], (*) => ""), "a pause gives the timer back and keeps the rows")
	AssertExact("0 cancel:timer 0|-1|0 ab", _HFJ_Drain(Map("_HSE_FireLogScheduled", false), [6], (*) => ""), "nothing was armed")
	AssertExact("0 cancel:timer 0|-1|0 ab", _HFJ_Drain(Map("_PrefixDeferredGeneration", 7), [6], (*) => ""), "a write armed before the last pause")
	Answers := [true, false]
	AssertExact("0  1|6|timer ab", _HFJ_Drain(Map(), [6], (*) => "", [_PrefixDeferredCanPublish, (*) => Answers.RemoveAt(1)]), "paused at the last moment")
}
Test("fire journal: every waiting row is written once, by its owner (watcher-fire-journal)", _HFJ_Written)

_HFJ_Interrupted() {
	NewLife(Trigger) {
		global _PrefixDeferredGeneration
		_PrefixDeferredGeneration += 1
		return ""
	}
	First := "0 cancel:timer a:A|star||rolls|ct|0|1", Both := First . " b:B|star||rolls|ct|1|1"
	AssertExact(First . " 0|-1|0 b", _HFJ_Drain(Map(), [6], NewLife), "a pause in the middle keeps the rest")
	AssertExact(First . " arm: 0|-1|0 ab", _HFJ_Drain(Map(), [6], (*) => 0), "a refused row is tried again")
	AssertExact(First . " 0|-1|0 ab", _HFJ_Drain(Map(), [6, false], (*) => 0), "but not while the driver stops")
	AssertExact(Both . " arm: 0|-1|0 b", _HFJ_Drain(Map(), [6], (Trigger) => Trigger == "a"), "nothing is written twice")
	Broken(Name) {
		Journal(Trigger) {
			if (Trigger == Name)
				throw Error("disk full")
			return ""
		}
		return Journal
	}
	AssertExact(First . " error:PrefixWatcher|a|disk full arm: 0|-1|0 ab", _HFJ_Drain(Map(), [6], Broken("a")), "a failure names its row")
	AssertExact(Both . " error:PrefixWatcher|hidden|disk full 0|-1|0 b", _HFJ_Drain(Map(), [6, false], Broken("b")), "but never a private one")
}
Test("fire journal: a row that cannot be written waits, with those after it (watcher-fire-journal)", _HFJ_Interrupted)





; =======================================
; =======================================
; ======= 2/ The list of triggers =======
; =======================================
; =======================================

_HFJ_Indexed() {
	Calls := []
	Register(Kind) {
		Add(Category, IndexTarget, SetTarget, More*) {
			Calls.Push(Kind . ":" . _HUI_Join([Category, More*]))
			IndexTarget[Category] := 1, SetTarget[Category] := 2
		}
		return Add
	}
	Body() {
		global _PrefixInputHook, _PrefixIndex, _TriggerSet, _HS_CACHE_ROWS
		OldIndex := _PrefixIndex
		HotstringPrefixWatcherRebuildIndex()
		AssertTrue(_PrefixIndex == OldIndex && _HWX_Take(Calls) == "", "nothing without the watcher")
		_PrefixInputHook := {}
		HotstringPrefixWatcherRebuildIndex()
		AssertExact("cache: toml:distancesreduction toml:sfbsreduction memory:rolls toml:rolls|bound.toml|ct toml:rolls|bound.toml|sx toml:autocorrection "
			. "memory:magickey toml:personal toml:fr/words toml:fr/names personal: plan:gate Hotstrings pack:ext.toml|ext:a:b|near pack:ext.toml|ext:a:b|far ends:"
			. " info:PrefixWatcher|11|3|3|3|2|8|3|" . _HS_CACHE_ROWS.Count . " hide:LiveToggleRebuild|1", _HWX_Take(Calls))
		AssertExact("11|11", _PrefixIndex.Count . "|" . _TriggerSet.Count, "both lists are replaced")
		AssertExact("1|2", _PrefixIndex["rolls"] . "|" . _TriggerSet["rolls"])
	}
	Pack(Path, Label, IndexTarget, SetTarget, Section) {
		Calls.Push("pack:" . _HUI_Join([Path, Label, Section]))
		IndexTarget[Section] := 1, SetTarget[Section] := 2
	}
	Personal(IndexTarget, SetTarget) {
		Calls.Push("personal:")
		IndexTarget["mine"] := 1, SetTarget["mine"] := 2
	}
	Ensure() {
		Calls.Push("cache:")
		throw Error("no cache")
	}
	Inventory := PersonalFileControls.inventory
	PersonalFileControls.inventory := [1]
	try _HWX_Scene([[HotstringsCacheEnsure, Ensure], [HotstringsLanguagePacks, () => [Map("id", "fr", "categories", ["words", "names"])]],
		[HotstringsLanguageGroupId, (Id, Stem) => Id . "/" . Stem], [_PrefixWatcherCategoryIsCached, (Category) => Category == "rolls" || Category == "magickey"],
		[_RegisterCategoryTriggersFromCache, Register("memory")], [_RegisterCategoryTriggers, Register("toml")], [PersonalFileControls, "BuildPreview", Personal],
		[HotstringsBoundSections, (Category) => Category == "rolls" ? Map("ct", "bound.toml", "sx", "bound.toml") : Map()], [_RegisterExtPackTriggers, Pack],
		[IsCategoryGated, (Category) => "gate " . Category], [TickElapsed, (Since) => 3], [_NearMissEnds, (Set) => Calls.Push("ends:")],
		[HotstringExtensions_RegistrationPlan, (Features, Packs, Gate) => (Calls.Push("plan:" . Gate),
			[{ path: "ext.toml", category: "ext:a:b", section: "near" }, { path: "ext.toml", category: "ext:a:b", section: "far" }])],
		[LoggerInfo, _HWX_Log(Calls, "info")], [TooltipHide, _HUI_Note(Calls, "hide")]], Body)
	finally PersonalFileControls.inventory := Inventory
}
Test("fire journal: the triggers of every source are listed again, then the bubble goes (watcher-trigger-list)", _HFJ_Indexed)
