; tests/unit/ai/ui_mutation/test_transactions_retained.ahk

; ==============================================================================
; MODULE: Menu Transactions Mutation Tests: retained private source
; DESCRIPTION:
; A commit that starts from a private source receipt revalidates it around each
; step, publishes through the owner's own claim and otherwise restores both old
; images or keeps the barrier. Private error text never reaches a report.
; ==============================================================================

#Requires AutoHotkey v2.0





; ========================================
; ========================================
; ======= 1/ Admission of a Source =======
; ========================================
; ========================================

_TXM_RetainedAdmission() {
	_TXM_WithSeams(_TXM_RetainedAdmissionBody)
}
_TXM_RetainedAdmissionBody(Seams, Lines) {
	Receipt := { kind: "receipt" }
	Check(Current, Admission, Expected, Calls, Name) {
		Rows := []
		Owner := _TXM_SourceOwner(Rows, Map("owner.current", Current))
		AssertEqual(Expected, _LLM_Menu_ApiRetainedSourceAdmitted(Receipt, Owner, _TXM_Spy(Rows, "admission", Admission)), Name)
		AssertEqual(Calls, _TXM_Names(Rows), Name)
		AssertTrue(Rows[1].args[1] == Receipt, Name)
	}
	Check(1, 1, 1, _TXM_ADMITTED, "a current source")
	Check(0, 1, 0, "owner.current", "a stale source is not submitted")
	Check(_TXM_Sequence(1, 0), 1, 0, _TXM_ADMITTED, "a source that changed during admission")
	for Value in [0, 2, "1", 1.0]
		Check(1, Value, 0, "owner.current admission", "admission reply " . A_Index)
	AssertEqual("", _TXM_Warnings(Lines))
	Check(1, _TXM_Thrower("secret token"), 0, "owner.current admission", "a raising admission")
	AssertEqual("LLM|Retained private API admission was refused.", _TXM_Warnings(Lines),
		"the private error text must not be logged")
	Rows := []
	AssertEqual(0, _LLM_Menu_ApiRetainedSourceAdmitted(Receipt, Map(), _TXM_Spy(Rows, "admission")))
	AssertEqual(0, _LLM_Menu_ApiRetainedSourceAdmitted(Receipt, _TXM_SourceOwner(Rows, Map()), 0))
	AssertEqual(0, Rows.Length, "a malformed owner or admission is refused unread")
	AssertEqual("the retained private operation raised", _LLM_Menu_ApiTransactionError(Error("secret"), true))
	AssertEqual("plain", _LLM_Menu_ApiTransactionError(Error("plain"), false))
}
Test("transactions retained: a source is admitted only while it stays current", _TXM_RetainedAdmission)

; The calls of a retained run, each step followed by its revalidation.
_TXM_RetainedCalls(Steps) {
	Points := ["", "port acquire owner.bind", "mutate", "collect", "build", "serialize",
		"expected-old snapshot owner.expected"]
	Text := ""
	loop Steps
		Text .= (Text == "" ? "" : " ") . (Points[A_Index] == "" ? "" : Points[A_Index] . " ") . _TXM_ADMITTED
	return Text
}

_TXM_RetainedSucceeds() {
	Images := _TXM_ApiImages()
	Run := _TXM_Api(Map("retained", true, "owner.expected", Images))
	AssertFalse(Run.raised)
	AssertEqual(1, Run.result)
	AssertEqual(_TXM_RetainedCalls(7) . " commit owner.capture owner.candidate retire owner.publish apply recover"
		. " owner.unbind release", _TXM_Names(Run.rows))
	Bind := _TXM_Calls(Run.rows, "owner.bind")[1].args
	AssertTrue(Bind[1] == Run.receipt)
	AssertTrue(Bind[2] == Run.bundle)
	AssertTrue(_TXM_Calls(Run.rows, "owner.expected")[1].args[1] == Run.receipt)
	Targets := _TXM_AssertTargets(Run)
	AssertTrue(Targets[1]["expected_old"] == Images["config"], "the commit must expect the receipt's own images")
	AssertTrue(Targets[2]["expected_old"] == Images["api"])
	Capture := _TXM_Calls(Run.rows, "owner.capture")[1].args
	AssertTrue(Capture[1] == Run.receipt)
	AssertTrue(Capture[2] == Run.bundle)
	AssertEqual("new-config", Capture[3])
	AssertEqual("new-api", Capture[4])
	Publish := _TXM_Calls(Run.rows, "owner.publish")[1].args
	Candidate := _TXM_Calls(Run.rows, "mutate")[1].args[1]
	AssertTrue(Publish[1] == _TXM_Calls(Run.rows, "collect")[1].args[1])
	AssertTrue(Publish[2] == Candidate)
	Admitted := _TXM_Calls(Run.rows, "owner.candidate")[1].args
	AssertTrue(Admitted[1] is LLM_Menu_ApiPrivateCandidateReceipt)
	AssertTrue(Publish[3] == Admitted[1], "publication must use the admitted capability")
	AssertTrue(HasMethod(Admitted[2], "Call"))
	AssertTrue(Publish[4] == Admitted[2])
	AssertTrue(_TXM_Calls(Run.rows, "apply")[1].args[1] == Candidate)
	Recover := _TXM_Calls(Run.rows, "recover")[1].args
	AssertEqual(Run.paths, Recover[1])
	AssertTrue(Recover[2] == Run.bundle)
	AssertTrue(Recover[3] == Run.port)
	AssertTrue(_TXM_Calls(Run.rows, "owner.unbind")[1].args[1] == Run.bundle)
	AssertEqual("", _TXM_Errors(Run.lines))
}
Test("transactions retained: a success revalidates around each step and publishes by claim", _TXM_RetainedSucceeds)

_TXM_RetainedRevalidation() {
	Causes := ["the originating private API source or model view is no longer current",
		"the originating private source changed during terminal admission",
		"the originating private source changed during candidate construction",
		"the originating private source changed during configuration collection",
		"the originating private source changed during configuration rendering",
		"the originating private source changed during API serialization",
		"the final private file images differ from the retained source"]
	for Cause in Causes {
		Answers := []
		loop A_Index - 1
			Answers.Push(1)
		Answers.Push(0)
		Run := _TXM_Api(Map("retained", true, "admission", _TXM_Sequence(Answers*)))
		; The refused revalidation stops at the admission, without a second look.
		Calls := RegExReplace(_TXM_RetainedCalls(A_Index), " owner\.current$")
		_TXM_AssertApiRefused(Run, Calls . " notify" . (A_Index == 1 ? "" : " owner.unbind release"),
			Cause, "revalidation " . A_Index)
		AssertTrue(Run.live_menu == Run.menu)
	}
}
Test("transactions retained: a source that changes at any step stops there", _TXM_RetainedRevalidation)

_TXM_RetainedEntryRefusals() {
	Cause := "the originating private API source or model view is no longer current"
	for Case_ in [["arg.owner", 0], ["arg.owner", Map()], ["arg.admission", 0]] {
		Run := _TXM_Api(Map("retained", true, Case_[1], Case_[2]))
		_TXM_AssertApiRefused(Run, "notify", Cause, Case_[1] . " " . A_Index)
	}
	; AutoHotkey raises when it is asked whether a native object is callable: a
	; request without an owner is reported before that question.
	Run := _TXM_Api(Map("retained", true, "arg.owner", 0,
		"arg.admission", ComObject("Scripting.FileSystemObject")))
	AssertFalse(Run.raised, "a request without an owner never raises")
	_TXM_AssertApiRefused(Run, "notify", Cause, "no owner, a native object as admission")
	for Receipt in ["0", 5, ""] {
		Run := _TXM_Api(Map("arg.receipt", Receipt))
		_TXM_AssertApiRefused(Run, "notify", Cause, "a receipt that is not the integer 0 needs its owner")
	}
	Run := _TXM_Api(Map("retained", true, "owner.bind", 0))
	_TXM_AssertApiRefused(Run, _TXM_ADMITTED . " port acquire owner.bind notify owner.unbind release",
		"the originating private source changed during terminal admission", "refused binding")
}
Test("transactions retained: a receipt needs its own owner, admission and binding", _TXM_RetainedEntryRefusals)

_TXM_RetainedImageMismatch() {
	Cause := "the final private file images differ from the retained source"
	Steps := StrReplace(_TXM_RetainedCalls(7) . "|", " " . _TXM_ADMITTED . "|") . " notify owner.unbind release"
	Broken := [0]
	for File in ["config", "api"] {
		for Field, Value in Map("present", 0, "hash", "other") {
			Images := _TXM_ApiImages()
			Images[File][Field] := Value
			Broken.Push(Images)
		}
	}
	AssertEqual(5, Broken.Length)
	for Images in Broken {
		Run := _TXM_Api(Map("retained", true, "owner.expected", Images))
		_TXM_AssertApiRefused(Run, Steps, Cause, "image " . A_Index)
	}
}
Test("transactions retained: each old image must match the receipt", _TXM_RetainedImageMismatch)

_TXM_RetainedPrivateErrors() {
	Causes := Map("port", "the transition filesystem port", "acquire", "terminal transition admission",
		"mutate", "candidate construction", "collect", "candidate serialization",
		"build", "config.toml rendering", "serialize", "api_entries.json serialization")
	for Step, Cause in Causes {
		Run := _TXM_Api(Map("retained", true, Step, _TXM_Thrower("secret token")))
		AssertEqual(0, Run.result, Step)
		AssertEqual("Config|Could not persist the TXM entry: " . Cause . " raised: the retained private operation raised.",
			_TXM_Errors(Run.lines), Step)
	}
}
Test("transactions retained: a private error text never reaches a report", _TXM_RetainedPrivateErrors)





; ===========================================
; ===========================================
; ======= 2/ Final Claim and Rollback =======
; ===========================================
; ===========================================

global _TXM_RESTORED := "the final private source or model view was refused; both original images were restored"

_TXM_RetainedFinalClaim() {
	Head := _TXM_RetainedCalls(7) . " commit owner.capture"
	Tail := " rollback notify owner.unbind release"
	Admission := "LLM|Private API durable candidate admission was refused."
	Publication := "LLM|Private API candidate publication was refused."
	Cases := [
		["owner.capture", _TXM_Thrower("secret"), "", Admission],
		["owner.capture", 0, "", ""],
		["owner.capture", Map(), "", ""],
		["owner.candidate", 0, " owner.candidate", ""],
		["owner.candidate", _TXM_Thrower("secret"), " owner.candidate", Admission],
		["owner.publish", _TXM_Thrower("secret"), " owner.candidate retire owner.publish", Publication],
		["owner.publish", 0, " owner.candidate retire owner.publish", ""],
		["owner.publish", 2, " owner.candidate retire owner.publish", ""],
		["owner.publish", "1", " owner.candidate retire owner.publish", ""]]
	for Case_ in Cases {
		Run := _TXM_Api(Map("retained", true, Case_[1], Case_[2]))
		_TXM_AssertApiRefused(Run, Head . Case_[3] . Tail, _TXM_RESTORED, "claim " . A_Index)
		AssertEqual(Case_[4], _TXM_Warnings(Run.lines), "claim " . A_Index)
		AssertTrue(Run.live_menu == Run.menu, "a refused claim publishes nothing")
		Rollback := _TXM_Calls(Run.rows, "rollback")[1].args
		AssertEqual(Run.paths, Rollback[1])
		AssertTrue(Rollback[2] == Run.bundle)
		AssertTrue(Rollback[3] == Run.port)
	}
}
Test("transactions retained: a refused final claim restores both old images", _TXM_RetainedFinalClaim)

_TXM_RetainedRollbackOutcomes() {
	Head := _TXM_RetainedCalls(7) . " commit owner.capture rollback"
	Absent := _TXM_Transition("absent")
	Run := _TXM_Api(Map("retained", true, "owner.capture", 0, "rollback", Absent))
	_TXM_AssertApiRefused(Run, Head . " owner.current notify owner.unbind release", _TXM_RESTORED,
		"no journal and a current source")
	; Fourteen looks revalidate the seven steps; the fifteenth follows the rollback.
	Looks := []
	loop 14
		Looks.Push(1)
	Looks.Push(0)
	Run := _TXM_Api(Map("retained", true, "owner.capture", 0, "rollback", Absent,
		"owner.current", _TXM_Sequence(Looks*)))
	_TXM_AssertApiRefused(Run, Head . " owner.current retain notify owner.unbind",
		"the API-entry transition ended as 'absent'", "no journal and a changed source", true,
		"Configuration transition failed (ok/absent): ")
	AssertTrue(_TXM_Calls(Run.rows, "retain")[1].args[1] == Run.bundle)
	Run := _TXM_Api(Map("retained", true, "owner.capture", 0, "rollback", _TXM_Transition("target_foreign", "retry")))
	_TXM_AssertApiRefused(Run, Head . " retain notify owner.unbind",
		"the API-entry transition ended as 'target_foreign'", "foreign bytes", true,
		"Configuration transition failed (retry/target_foreign): ")
	Run := _TXM_Api(Map("retained", true, "owner.capture", 0, "rollback", _TXM_Thrower("secret")))
	_TXM_AssertApiRefused(Run, Head . " retain notify owner.unbind",
		"the API-entry transition ended as 'private_rollback_refused'", "raising rollback", true,
		"Configuration transition failed (fatal/private_rollback_refused): ")
	AssertEqual("LLM|Private API candidate rollback was refused.", _TXM_Warnings(Run.lines))
}
Test("transactions retained: an unproved rollback keeps the barrier closed", _TXM_RetainedRollbackOutcomes)

_TXM_RetainedApplication() {
	Head := _TXM_RetainedCalls(7) . " commit owner.capture owner.candidate retire owner.publish"
	Run := _TXM_Api(Map("retained", true, "arg.apply", 0))
	AssertEqual(1, Run.result)
	AssertEqual(Head . " recover owner.unbind release", _TXM_Names(Run.rows))
	for Value in [0, 2, "1", _TXM_Thrower("secret")] {
		Run := _TXM_Api(Map("retained", true, "apply", Value))
		_TXM_AssertApiRefused(Run, Head . " apply retain notify owner.unbind",
			"both files are durable but native application was refused", "application " . A_Index, true)
		AssertTrue(_TXM_Calls(Run.rows, "retain")[1].args[1] == Run.bundle)
		AssertEqual(A_Index == 4 ? "LLM|Private API candidate application was refused." : "",
			_TXM_Warnings(Run.lines))
	}
	Run := _TXM_Api(Map("retained", true, "recover", _TXM_Transition("wal_busy", "retry")))
	_TXM_AssertApiRefused(Run, Head . " apply recover retain notify owner.unbind",
		"the API-entry transition ended as 'wal_busy'", "unresolved journal", true,
		"Configuration transition failed (retry/wal_busy): ")
	AssertTrue(_TXM_Calls(Run.rows, "retain")[1].args[1] == Run.bundle)
	Run := _TXM_Api(Map("retained", true, "recover", _TXM_Thrower("secret")))
	_TXM_AssertApiRefused(Run, Head . " apply recover retain notify owner.unbind",
		"the API-entry transition ended as 'private_cleanup_refused'", "raising cleanup", true,
		"Configuration transition failed (fatal/private_cleanup_refused): ")
	AssertEqual("LLM|Private API candidate cleanup was refused.", _TXM_Warnings(Run.lines))
}
Test("transactions retained: a refusal after publication keeps the barrier closed", _TXM_RetainedApplication)

; The warnings are diagnostics: a logger that raises must not change an outcome.
_TXM_RetainedSurvivesLogger() {
	Claimed := _TXM_RetainedCalls(7) . " commit owner.capture"
	Published := Claimed . " owner.candidate retire owner.publish"
	Restored := " rollback notify owner.unbind release"
	Kept := " retain notify owner.unbind"
	Raise := _TXM_Thrower("secret")
	Silence(Seams, Run) => Seams.Stub(LoggerWarn, _TXM_Thrower("logger down"))
	Cases := [
		[Map("admission", Raise), "owner.current admission notify"],
		[Map("owner.capture", Raise), Claimed . Restored],
		[Map("owner.publish", Raise), Published . Restored],
		[Map("apply", Raise), Published . " apply" . Kept],
		[Map("recover", Raise), Published . " apply recover" . Kept],
		[Map("owner.capture", 0, "rollback", Raise), Claimed . " rollback" . Kept]]
	for Case_ in Cases {
		Options := Case_[1]
		Options["retained"] := true
		Options["arrange"] := Silence
		Run := _TXM_Api(Options)
		AssertFalse(Run.raised, "case " . A_Index)
		AssertEqual(0, Run.result, "case " . A_Index)
		AssertEqual(Case_[2], _TXM_Names(Run.rows), "case " . A_Index)
	}
}
Test("transactions retained: a failing logger changes no outcome", _TXM_RetainedSurvivesLogger)
