; tests/support/updater/chosen_install.ahk

; ==============================================================================
; MODULE: Chosen Release Install Doubles
; DESCRIPTION:
; Every port of an install asked from the Versions window: what each answers is a
; field the test sets, what was done is one list, and what the page was told is
; another, so no file, network or window is touched.
; ==============================================================================

#Requires AutoHotkey v2.0

class ChosenInstall {
	; What each port answers; an Error is thrown instead.
	Busy := false, Blocked := "", Asset := {}, Starts := true, Page := 0
	Admitted := true, Classified := 0, Acted := true, Retried := true, Stage := "the stage"
	Done := "", Told := "", Asked := ""
	Observer := 0, Installing := 0

	__New() {
		this.Release := {Tag: "v1", RawJson: "{}"}
		this.Found := Map("release", this.Release)
		this.Saved := Map("path", "C:\backup")
		this.Classified := Map("cause", "proxy", "message_key", "m", "actions", [])
		this.Ports := Map(
			"busy", () => this.Busy,
			"blocked", () => this.Blocked,
			"find", (Tag, Channel) => (this.Asked := Tag . " " . Channel, this._Do("find", this.Found)),
			"backup", (Release) => this._Do("save", this.Saved),
			"asset", (Release) => this._Do("asset", this.Asset),
			"install", (Release, Observer) => (this.Installing := Release, this.Observer := Observer,
				this._Do("install", this.Starts)),
			"report", (Message) => this._Tell(Message),
			"failure_owner", () => "the window")
	}

	; Adds the ports of the actions a network failure offers.
	OfferActions() {
		this.Ports["failure_stage_owner"] := (Release) => (this.StageOf := Release, this.Stage)
		this.Ports["failure_current"] := (Current) => (this.Checked := Current, this.Admitted)
		this.Ports["failure_classify"] := (Receipt, IsCurrent, Retry) => (this.Receipt := Receipt, this.IsCurrent := IsCurrent,
			this.Retry := Retry, this._Do("classify", this.Classified))
		this.Ports["failure_action"] := (Cause, Id, IsCurrent, Retry) => (this.Action := Cause . " " . Id,
			this.ActionCurrent := IsCurrent, this.ActionRetry := Retry, this._Do("act", this.Acted))
		this.Ports["failure_retry"] := (Stage, Observer) => (this.RetriedStage := Stage, this.Observer := Observer,
			this._Do("retry", this.Retried))
	}

	_Do(What, Answer) {
		this.Done .= (this.Done == "" ? "" : " ") . What
		if Answer is Error
			throw Answer
		return Answer
	}

	_Tell(Message) {
		if this.Page is Error
			throw this.Page
		this.Message := Message
		this.Told .= (this.Told == "" ? "" : ", ") . Message["tag"] . " " . Message["phase"]
			. (Message.Has("reason_key") ? " " . StrReplace(Message["reason_key"], "changelog_window.install_error_") : "")
			. (Message.Has("backup_path") && Message["backup_path"] != "" ? " " . Message["backup_path"] : "")
	}

	; What the page was told since the last call.
	TakeTold() {
		Told := this.Told
		this.Told := ""
		return Told
	}
}

; Runs Fn while each critical section that ends must have begun: the interpreter
; would otherwise let another install in between a check and what it decides.
ChosenInstall_Undivided(Fn) {
	Native := Func.Prototype.Call
	Ended := 0
	Answer(This, Asked) {
		if Asked != "On" {
			AssertTrue(A_IsCritical, "a section ends that had not begun")
			Ended += 1
		}
		return Native.Call(This, Asked)
	}
	Critical.DefineProp("Call", {Call: Answer})
	try Fn.Call()
	finally Critical.DeleteProp("Call")
	AssertTrue(Ended > 0)
}

; Runs Fn(Install) as if no release had been installed from the window yet.
ChosenInstall_With(Fn) {
	global _ReleaseInstallTag, _ReleaseInstallCurrent, _ReleaseInstallTerminal, _ReleaseInstallOperation
	global _ReleaseInstallFailureEpoch
	Saved := [_ReleaseInstallTag, _ReleaseInstallCurrent, _ReleaseInstallTerminal, _ReleaseInstallOperation,
		_ReleaseInstallFailureEpoch]
	try {
		_ReleaseInstallTag := "", _ReleaseInstallCurrent := 0, _ReleaseInstallTerminal := 0
		_ReleaseInstallOperation := 5, _ReleaseInstallFailureEpoch := 8
		return Fn.Call(ChosenInstall())
	} finally {
		_ReleaseInstallTag := Saved[1], _ReleaseInstallCurrent := Saved[2], _ReleaseInstallTerminal := Saved[3]
		_ReleaseInstallOperation := Saved[4], _ReleaseInstallFailureEpoch := Saved[5]
	}
}
