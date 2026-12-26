// tools/mutation/ahk-judge.cjs

/**
 * ==============================================================================
 * MODULE: Judging Script
 * DESCRIPTION:
 * The AutoHotkey code a trimmed runner gets to judge many woven mutants in one
 * process, or to tell which of their places one test evaluates.
 *
 * FEATURES & RATIONALE:
 * 1. Each test first runs without any mutant, when the first mutant asks for it.
 *    The slots it evaluates then are the only ones whose mutants it can kill, so a
 *    mutant never meets the others. A test an earlier process tried is given no try:
 *    if it then fails without the mutant too, it is suspected, and not the mutant.
 * 2. A test some child script of which loads the source counts as evaluating every
 *    slot: a child has a memory of its own.
 * 3. The tests of a mutant run by pace: the quick ones, then those of a few seconds,
 *    then the long ones, the cheapest first. All the quick ones cost less than one of
 *    the others, and a long test never runs early because it killed once.
 * 4. The time a mutant may take covers the tries it asks for: thousands of tests may
 *    enter a file, and the first mutant would otherwise pay for them all.
 * ==============================================================================
 */

'use strict';

const { TOLD } = require('./ahk-child.cjs');
const { SWITCH } = require('./ahk-weave.cjs');

const START = '\nRunTests()';
const QUOTED_FAULT = 300;

/**
 * The runner's own code. It reads « tries, pace, file, test » lines and « number, slot,
 * test ordinals » lines, and writes « number, state » lines.
 */
const JUDGE = `
MutationTell(Line) {
	FileAppend(Line . "\`n", EnvGet("ERGOPTI_MUTATION_STEPS"), "UTF-8-RAW")
}
MutationSet(Number, Log := "") {
	; What the child scripts of the next test read as they load (ahk-child.cjs).
	static Told := EnvGet("ERGOPTI_MUTATION_TOLD")
	Held := FileOpen(Told, "w", "UTF-8-RAW")
	Held.Write("class ${TOLD} {\`n\`tstatic Mutant := " . Number . ", Log := '" . Log . "'\`n}\`n")
	Held.Close()
	${SWITCH}.On := Number
}
; The verdict of one test, by the rules of RunTests; Why says what failed it, and By
; whether the test itself did or the runner, for what the test left behind.
MutationPasses(Entry, &Why := "", &By := "") {
	Why := "", By := "runner"
	AuxMark := _TestLlmAuxMark()
	if TEST_STATE_PUT_BACK
		TEST_STATE_PUT_BACK.Call()
	ResidueMark := _TestResidueHeld()
	Passed := true
	try {
		try Entry.callback.Call()
		finally {
			LeakedCritical := A_IsCritical != 0
			if LeakedCritical
				Critical("Off")
		}
		if LeakedCritical || _TestLlmAuxLeaked(AuxMark) != ""
			Passed := false, Why := "it left the script critical or an LLM worker in flight"
	} catch Any as Raised
		Passed := false, By := "test", Why := Raised is Error ? Raised.Message : "it threw " . Type(Raised)
	Left := _TestResidueLeft(ResidueMark, _TestResidueHeld())
	if Left != ""
		Passed := false, Why .= (Why == "" ? "" : "; ") . "it left " . Left
	return Passed
}
; Tries a test without any mutant. Why it cannot judge several mutants, or nothing: it
; has to pass each time. Reached gets the slots its first run evaluated, or 0 when a
; child script of its own loaded the source, since nobody counts those of a child.
MutationUnfit(Entry, Tries, &Reached) {
	static Children := EnvGet("ERGOPTI_MUTATION_STEPS") . ".children"
	Reached := 0
	if !IsObject(Entry)
		return "first\`tthe runner does not register it"
	loop Tries {
		${SWITCH}.Met.Clear(), MutationSet(0, Children)
		Passed := MutationPasses(Entry, &Why)
		if A_Index == 1 {
			Reached := FileExist(Children) ? 0 : ${SWITCH}.Met.Clone()
			try FileDelete(Children)
		}
		if !Passed
			return (A_Index == 1 ? "first" : "second") . "\`t" . RegExReplace(Why, "\\s+", " ")
	}
	return ""
}
; The slots a test evaluated, as « first-last » ranges, or « any » when nobody counted them.
MutationRanges(Reached) {
	if !IsObject(Reached)
		return "any"
	Text := "", First := 0, Last := 0
	; A Map enumerates its integer keys in ascending order.
	for Slot in Reached {
		if First && Slot == Last + 1 {
			Last := Slot
			continue
		}
		if First
			Text .= First . "-" . Last . ","
		First := Last := Slot
	}
	return First ? Text . First . "-" . Last : "none"
}
; The test each line of a file names, with the number of its tries: none when an earlier
; process tried it, and only the mutants of the slots it evaluates are given it.
MutationTests() {
	ByName := Map()
	ByName.CaseSense := "On"
	for Entry in TEST_REGISTRY
		ByName[_TestFileKey(Entry.file) . "\`t" . Entry.name] := Entry
	Tests := []
	for Line in StrSplit(FileRead(EnvGet("ERGOPTI_MUTATION_TESTS"), "UTF-8"), "\`n")
		if Line != ""
			Tests.Push({ tries: Integer(SubStr(Line, 1, 1)), pace: Integer(SubStr(Line, 3, 1)), entry: ByName.Get(SubStr(Line, 5), 0) })
	for Test in Tests
		if Test.tries == 0 && IsObject(Test.entry)
			Test.unfit := "", Test.reached := 0
	return Tests
}
; The tests of a mutant, pace by pace. Among those of one pace, the tests that killed
; another mutant lately come first, except the long ones: these keep the order of their cost.
MutationOrder(Tests, Ordinals, Killers) {
	Own := Map(), Order := []
	for Ordinal in Ordinals
		Own[Ordinal] := true
	loop 3 {
		Pace := A_Index
		for List in Pace == 3 ? [Ordinals] : [Killers, Ordinals]
			for Ordinal in List
				if Own.Has(Ordinal) && Tests[Integer(Ordinal)].pace == Pace
					Order.Push(Ordinal), Own.Delete(Ordinal)
	}
	return Order
}
; Whether a test can say something of a slot. It is first tried here.
MutationAsks(Tests, Ordinal, Slot) {
	Test := Tests[Ordinal]
	if !Test.HasOwnProp("unfit") {
		MutationTell("trying\`t" . Ordinal)
		Test.unfit := MutationUnfit(Test.entry, Test.tries, &Reached), Test.reached := Reached
		MutationSet(0)
		MutationTell(Test.unfit == "" ? "tried\`t" . Ordinal . "\`t" . MutationRanges(Reached) : "unusable\`t" . Ordinal . "\`t" . SubStr(Test.unfit, 1, ${QUOTED_FAULT}))
	}
	return Test.unfit == "" && (!IsObject(Test.reached) || Test.reached.Has(Slot))
}
; How many of the tests left of a mutant could still kill it, as far as is known.
MutationLeft(Tests, Order, From, Slot) {
	Left := 0
	for At, Ordinal in Order {
		Test := Tests[Integer(Ordinal)]
		if At >= From && !(Test.HasOwnProp("reached") && IsObject(Test.reached) && !Test.reached.Has(Slot))
			Left += 1
	}
	return Left
}
; Ends the process: a test stays red without its mutant. Either what a mutant left
; behind is the cause, or the test itself when this process never saw it pass.
MutationDamaged(Test, Ordinal, Number) {
	MutationTell(Test.tries == 0 ? "suspect\`t" . Ordinal : Number . "\`tdamaged")
	ExitApp(3)
}
MutationJudge() {
	global _TEST_RUN_STARTED
	static Budget := Integer(EnvGet("ERGOPTI_MUTATION_BUDGET"))
	; Only a child script of a test loads the mutated file: a child answers once for
	; the whole process, so it cannot judge several mutants.
	if !IsSet(${SWITCH}) {
		MutationTell("absent")
		ExitApp(0)
	}
	_TEST_RUN_STARTED := true
	Tests := MutationTests()
	Killers := []
	MutationTell("ready")
	for Line in StrSplit(FileRead(EnvGet("ERGOPTI_MUTATION_PLAN"), "UTF-8"), "\`n") {
		if Line == ""
			continue
		Fields := StrSplit(Line, "\`t"), Number := Integer(Fields[1]), Slot := Integer(Fields[2]), State := "survived"
		MutationTell(Number . "\`tstarted")
		Order := MutationOrder(Tests, StrSplit(Fields[3], ","), Killers), Spent := 0, Tried := 0
		for Place, Ordinal in Order {
			if Budget && Spent > Budget {
				State := "capped\`t" . MutationLeft(Tests, Order, Place, Slot) . "\`t" . Tried
				break
			}
			Began := A_TickCount, Asks := MutationAsks(Tests, Integer(Ordinal), Slot)
			Tried += A_TickCount - Began, Spent += A_TickCount - Began
			if !Asks
				continue
			Test := Tests[Integer(Ordinal)], Entry := Test.entry
			if Test.pace > 1
				MutationTell(Number . "\`trunning\`t" . Ordinal)
			MutationSet(Number), Began := A_TickCount
			Red := !MutationPasses(Entry)
			MutationSet(0), Spent += A_TickCount - Began
			if !Red
				continue
			if !MutationPasses(Entry)
				MutationDamaged(Test, Ordinal, Number)
			Test.tries := 1
			MutationSet(Number)
			Red := !MutationPasses(Entry, , &By)
			MutationSet(0)
			if !MutationPasses(Entry)
				MutationDamaged(Test, Ordinal, Number)
			if Red {
				State := "killed\`t" . Ordinal . "\`t" . By
				for At, Killer in Killers
					if Killer == Ordinal {
						Killers.RemoveAt(At)
						break
					}
				Killers.InsertAt(1, Ordinal)
				break
			}
		}
		MutationTell(Number . "\`t" . State)
	}
	MutationTell("done")
	ExitApp(0)
}
`;

/** The code of a runner that only tells which slots its one test evaluates, in a fresh process. */
const PROBE = `
MutationProbe() {
	global _TEST_RUN_STARTED := true
	Why := MutationUnfit(MutationTests()[1].entry, 1, &Reached), Slots := ""
	if Why == "" && IsObject(Reached)
		for Slot in Reached
			Slots .= "," . Slot
	MutationTell("slots\`t" . (Why == "" && IsObject(Reached) ? "0" . Slots : "unknown"))
	ExitApp(0)
}
`;

/** Turns a runner into one that judges a batch or, with « MutationProbe », that probes one test. */
function judging(runner, start = 'MutationJudge') {
	const parts = runner.split(START);
	if (parts.length !== 2) throw new Error('run_all.ahk no longer starts its tests with RunTests()');
	return `${parts[0]}\n${start}()${parts[1]}${JUDGE}${PROBE}`;
}

module.exports = { judging };
