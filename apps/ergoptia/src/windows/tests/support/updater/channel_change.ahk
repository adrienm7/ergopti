; tests/support/updater/channel_change.ahk

; ==============================================================================
; MODULE: Channel Change Doubles
; DESCRIPTION:
; Stands for what a change of channel touches outside the updater: the shared
; hold on the configuration files, the automatic checks and the tray menu. A test
; reads what was done from one list and says how each of them answers.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\function_double.ahk

class UpdaterChannelScene {
	; What each part answers; an Error is thrown instead.
	Start := 1, Stop := 1, Menu := 1, Hold := 1, Retain := 1, Write := 1
	Done := ""
	Holding := 0
	Retained := false
	Updates := 0
	Bundle := {Name: "the hold"}

	; Runs Fn in this scene. The list of what was done starts empty.
	Play(Fn) {
		this.Done := ""
		return UpdaterDouble_During([
			ConfigWriteAcquireLifecycleBundle, (*) => (this._Answer("Hold") ? this.Bundle : 0),
			_ConfigWriteTerminalRelease, (Bundle) => this._Note("free the files"),
			_ConfigWriteLeaseSelectOwner, (Bundle, Path) => Bundle,
			_Updater_ChannelConfigBundleReceipt, (Arguments*) => this._Receipt(Arguments*),
			ConfigCommitBorrowedUpdates, (Arguments*) => this._Commit(Arguments*),
			Updater_StartBackgroundChecks, (*) => (this._Note("start"), this._Answer("Start")),
			Updater_StopBackgroundChecks, (Cancel := true, *) => (this._Note(Cancel ? "stop all" : "stop"), this._Answer("Stop")),
			RebuildTrayMenu, (*) => (this._Note("menu"), this._Answer("Menu"))], Fn)
	}

	_Note(What) {
		this.Done .= (this.Done == "" ? "" : ", ") . What
		return true
	}

	_Answer(Part) {
		if this.%Part% is Error
			throw this.%Part%
		return this.%Part%
	}

	_Receipt(Bundle, Operation := "inspect", Owner := 0) {
		AssertEqual(ObjPtr(this.Bundle), ObjPtr(Bundle), "the hold is lent as it is")
		switch Operation {
			case "register":
				this.Holding += this.Retain ? 1 : 0
				return this.Retain
			case "retain":
				if !this.Retain
					return false
				this.Retained := true, Owner.ConfigBundle := Bundle
				return true
			case "retained":
				return this.Retained
			case "release":
				if this.Holding
					this._Note("release")
				this.Holding := 0, this.Retained := false
				return true
		}
		throw ValueError("Unknown receipt operation " . Operation)
	}

	_Commit(Owner, Path, Updates, Context, Writer, Notify) {
		this._Note("write")
		this.Updates := Updates, this.Context := Context, this.Writer := Writer, this.Notify := Notify
		return this._Answer("Write")
	}
}
