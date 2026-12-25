; tests/unit/core/lifecycle/engine/shutdown/test_uninstall_stories.ahk

; ==============================================================================
; MODULE: Removal Stories
; DESCRIPTION:
; The removal of the application, asked, authorized and given up, over stand-ins
; of the system and of the dialogs (uninstall_body.ahk): the exact worker that is
; started, and what is closed, stopped and told when a step fails. A line is the
; answer and what stays pending, then the calls after the faulty one.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\..\support\core\report_child.ahk

; Texts several lines share.
class UninstallStoryPiece {
	static None := "0, nothing pending |"
	static Failed := " box(dialog.uninstall.failed,dialog.uninstall.window_title,Icon!)"
	static Cancelled := " I<Removal authorization was canceled.>"
	static Closed := " close(22) close(21) close(13) close(11) close(12)"
	static Stopped := " terminate(21) wait(21,5000)"
	static Unused := " close(0) close(0) close(0)"
	static Prepared := " E<Removal preparation failed: "
	static Nonce := "0b0c0d0e0f101112131415161718191a"
	; The product's name, from the manifest.
	static Product := Identifiers.ProductNames.ByName["app"]
}

; The removal that keeps the personal data.
_UninstallStory_Kept() {
	P := UninstallStoryPiece
	return ["kept", P.None . " source read(itself) digest root logs box(dialog.uninstall.confirm_with_locations,dialog.uninstall.window_title,YesNo Default2 Icon?) box(dialog.uninstall.erase_question,dialog.uninstall.window_title,YesNoCancel Default2 Icon!) I<Uninstall confirmed; personal data kept.> random(bcrypt\BCryptGenRandom Ptr 0 Ptr [16] UInt 16 UInt 2 UInt) exists(V:\vendor\ergopti_uninstall.ps1) event(Local\" . P.Product . ".Uninstall.Ready." . P.Nonce . ") event(Local\" . P.Product . ".Uninstall.Commit." . P.Nonce . ") parent(100000) create(ps.exe,<ps.exe -NoProfile -NonInteractive -File V:\vendor\ergopti_uninstall.ps1 -ParentHandle 13 -ReadyName Local\" . P.Product . ".Uninstall.Ready." . P.Nonce . " -CommitName Local\" . P.Product . ".Uninstall.Commit." . P.Nonce . " -ExpectedHash 0000000000000000000000000000000000000000000000000000000000000009 -Executable ITSELF -FailureTitle dialog.uninstall.window_title -FailureText dialog.uninstall.failed>,8000004,104/104/0,24/0/0) resume(22) wait(11,0) note(the uninstaller) exit(phase Ready)" . P.Stopped . P.Closed . P.Cancelled . P.Failed,
		"kept without digest1", P.None . P.Unused . P.Cancelled . " E<Executable identity capture failed: Could not capture the executable identity.>" . P.Failed,
		"kept without box1", P.None . P.Unused . P.Cancelled,
		"kept without box2", P.None . P.Unused . P.Cancelled,
		"kept without exists1", P.None . P.Unused . P.Cancelled . P.Prepared . "The removal worker is missing: V:\vendor\ergopti_uninstall.ps1.>" . P.Failed,
		"kept without parent1", P.None . " close(0) close(11) close(12)" . P.Cancelled . P.Prepared . "Could not acquire the exact parent process.>" . P.Failed,
		"kept without exit1", P.None . P.Stopped . P.Closed . P.Cancelled . P.Failed,
		"kept without terminate1", P.None . " E<Could not cancel the exact removal worker.> wait(21,5000)" . P.Closed . P.Cancelled . P.Failed,
		"kept without wait2", P.None . P.Closed . P.Cancelled . P.Failed,
		"kept without digest1 raising", P.None . P.Unused . P.Cancelled . " E<Executable identity capture failed: no digest1.>" . P.Failed,
		"kept without box1 raising", "raised Error no box1 |",
		"kept without box2 raising", "raised Error no box2 |",
		"kept without exists1 raising", P.None . P.Unused . P.Cancelled . P.Prepared . "no exists1.>" . P.Failed,
		"kept without parent1 raising", P.None . " close(0) close(11) close(12)" . P.Cancelled . P.Prepared . "no parent1.>" . P.Failed,
		"kept without exit1 raising", P.None . P.Stopped . P.Closed . P.Cancelled . P.Prepared . "no exit1.>" . P.Failed,
		"kept without terminate1 raising", P.None . " close(0) close(0) close(13) close(11) close(12)" . P.Prepared . "no terminate1.>" . P.Failed,
		"kept without wait2 raising", P.None . " close(0) close(0) close(13) close(11) close(12)" . P.Prepared . "no wait2.>" . P.Failed]
}

; Other answers of the user and of the system.
_UninstallStory_Asked() {
	P := UninstallStoryPiece
	return ["erased", P.None . " Icon?) box(dialog.uninstall.erase_question,dialog.uninstall.window_title,YesNoCancel Default2 Icon!) I<Uninstall confirmed; personal data will be erased.> random(bcrypt\BCryptGenRandom Ptr 0 Ptr [16] UInt 16 UInt 2 UInt) exists(V:\vendor\ergopti_uninstall.ps1) event(Local\" . P.Product . ".Uninstall.Ready." . P.Nonce . ") event(Local\" . P.Product . ".Uninstall.Commit." . P.Nonce . ") parent(100000) create(ps.exe,<ps.exe -NoProfile -NonInteractive -File V:\vendor\ergopti_uninstall.ps1 -ParentHandle 13 -ReadyName Local\" . P.Product . ".Uninstall.Ready." . P.Nonce . " -CommitName Local\" . P.Product . ".Uninstall.Commit." . P.Nonce . " -ExpectedHash 0000000000000000000000000000000000000000000000000000000000000009 -Executable ITSELF -FailureTitle dialog.uninstall.window_title -FailureText dialog.uninstall.failed -EraseData -DataFolders C:\App|D:\logs -AppFolderNames App|Old|Older -EraseIncompleteText dialog.uninstall.erase_incomplete>,8000004,104/104/0,24/0/0) resume(22) wait(11,0) note(the uninstaller) exit(phase Ready)" . P.Stopped . P.Closed . P.Cancelled . P.Failed,
		"cancelled", P.None . P.Unused . P.Cancelled,
		"asked twice", "0, pending,Phase=Confirming | source",
		"no random number", P.None . P.Unused . P.Cancelled . P.Prepared . "Could not create a private uninstall identity.>" . P.Failed,
		"a longer digest", P.None . P.Unused . P.Cancelled . " E<Executable identity capture failed: Could not capture the executable identity.>" . P.Failed,
		"no root", P.None . P.Unused . P.Cancelled . " E<Data folders could not be resolved: The data folders could not be resolved.>" . P.Failed,
		"no logs", P.None . P.Unused . P.Cancelled . " E<Data folders could not be resolved: The data folders could not be resolved.>" . P.Failed,
		"the worker is not resumed", P.None . " resume(22)" . P.Stopped . P.Closed . P.Cancelled . P.Prepared . "Could not resume the removal worker.>" . P.Failed,
		"the worker ends early", P.None . " resume(22) wait(11,0) wait(21,0)" . P.Stopped . P.Closed . P.Cancelled . P.Prepared . "The removal worker did not become ready.>" . P.Failed,
		"the worker is slow", P.None . " resume(22) wait(11,0) wait(21,0) sleep(20) wait(11,0) note(the uninstaller) exit(phase Ready)" . P.Stopped . P.Closed . P.Cancelled . P.Failed,
		"revoked at root", P.None . P.Cancelled . " logs box(dialog.uninstall.confirm_with_locations,dialog.uninstall.window_title,YesNo Default2 Icon?) box(dialog.uninstall.erase_question,dialog.uninstall.window_title,YesNoCancel Default2 Icon!) I<Uninstall confirmed; personal data kept.>",
		"revoked at box", P.None . " Icon?)" . P.Unused . P.Cancelled . " box(dialog.uninstall.erase_question,dialog.uninstall.window_title,YesNoCancel Default2 Icon!) I<Uninstall confirmed; personal data kept.>",
		"revoked at create", P.None . " Icon?) box(dialog.uninstall.erase_question,dialog.uninstall.window_title,YesNoCancel Default2 Icon!) I<Uninstall confirmed; personal data kept.> random(bcrypt\BCryptGenRandom Ptr 0 Ptr [16] UInt 16 UInt 2 UInt) exists(V:\vendor\ergopti_uninstall.ps1) event(Local\" . P.Product . ".Uninstall.Ready." . P.Nonce . ") event(Local\" . P.Product . ".Uninstall.Commit." . P.Nonce . ") parent(100000) create(ps.exe,<ps.exe -NoProfile -NonInteractive -File V:\vendor\ergopti_uninstall.ps1 -ParentHandle 13 -ReadyName Local\" . P.Product . ".Uninstall.Ready." . P.Nonce . " -CommitName Local\" . P.Product . ".Uninstall.Commit." . P.Nonce . " -ExpectedHash 0000000000000000000000000000000000000000000000000000000000000009 -Executable ITSELF -FailureTitle dialog.uninstall.window_title -FailureText dialog.uninstall.failed>,8000004,104/104/0,24/0/0) close(0) close(0) close(13) close(11) close(12)" . P.Cancelled . P.Stopped . " close(22) close(21)" . P.Unused . P.Prepared . "Removal was canceled during worker creation.>" . P.Failed,
		"revoked at resume", P.None . " Icon?) box(dialog.uninstall.erase_question,dialog.uninstall.window_title,YesNoCancel Default2 Icon!) I<Uninstall confirmed; personal data kept.> random(bcrypt\BCryptGenRandom Ptr 0 Ptr [16] UInt 16 UInt 2 UInt) exists(V:\vendor\ergopti_uninstall.ps1) event(Local\" . P.Product . ".Uninstall.Ready." . P.Nonce . ") event(Local\" . P.Product . ".Uninstall.Commit." . P.Nonce . ") parent(100000) create(ps.exe,<ps.exe -NoProfile -NonInteractive -File V:\vendor\ergopti_uninstall.ps1 -ParentHandle 13 -ReadyName Local\" . P.Product . ".Uninstall.Ready." . P.Nonce . " -CommitName Local\" . P.Product . ".Uninstall.Commit." . P.Nonce . " -ExpectedHash 0000000000000000000000000000000000000000000000000000000000000009 -Executable ITSELF -FailureTitle dialog.uninstall.window_title -FailureText dialog.uninstall.failed>,8000004,104/104/0,24/0/0) resume(22)" . P.Stopped . P.Closed . P.Cancelled . " wait(0,0) wait(0,0)" . P.Unused . " close(0) close(0)" . P.Prepared . "The removal worker did not become ready.>" . P.Failed,
		"revoked at exit", P.None . " Icon?) box(dialog.uninstall.erase_question,dialog.uninstall.window_title,YesNoCancel Default2 Icon!) I<Uninstall confirmed; personal data kept.> random(bcrypt\BCryptGenRandom Ptr 0 Ptr [16] UInt 16 UInt 2 UInt) exists(V:\vendor\ergopti_uninstall.ps1) event(Local\" . P.Product . ".Uninstall.Ready." . P.Nonce . ") event(Local\" . P.Product . ".Uninstall.Commit." . P.Nonce . ") parent(100000) create(ps.exe,<ps.exe -NoProfile -NonInteractive -File V:\vendor\ergopti_uninstall.ps1 -ParentHandle 13 -ReadyName Local\" . P.Product . ".Uninstall.Ready." . P.Nonce . " -CommitName Local\" . P.Product . ".Uninstall.Commit." . P.Nonce . " -ExpectedHash 0000000000000000000000000000000000000000000000000000000000000009 -Executable ITSELF -FailureTitle dialog.uninstall.window_title -FailureText dialog.uninstall.failed>,8000004,104/104/0,24/0/0) resume(22) wait(11,0) note(the uninstaller) exit(phase Ready)" . P.Stopped . P.Closed . P.Cancelled . P.Failed]
}

; The authorization, once this program ends.
_UninstallStory_Commit() {
	P := UninstallStoryPiece
	return ["commit", "1, nothing pending owner 000 0/0 | wait(21,0) signal(12)" . P.Closed . " I<Removal worker authorized to wait for this process's exit.>",
		"commit without wait1", "0, nothing pending owner 000 0/0 |" . P.Stopped . P.Closed . P.Cancelled . " E<The removal worker did not accept terminal authorization.>" . P.Failed,
		"commit without signal1", "0, nothing pending owner 000 0/0 |" . P.Stopped . P.Closed . P.Cancelled . " E<The removal worker did not accept terminal authorization.>" . P.Failed,
		"commit without wait1 raising", "raised Error no wait1 |",
		"commit without signal1 raising", "raised Error no signal1 |",
		"commit of nothing", "1, nothing pending |",
		"commit for a reload", "0, nothing pending owner 000 0/0 |" . P.Stopped . P.Closed . P.Cancelled,
		"commit too soon", "0, nothing pending owner 000 0/0 |" . P.Stopped . P.Closed . P.Cancelled,
		"commit without a phase", "0, nothing pending owner 000 0/0 |" . P.Stopped . P.Closed . P.Cancelled,
		"commit after the worker ended", "0, nothing pending owner 000 0/0 | wait(21,0)" . P.Stopped . P.Closed . P.Cancelled . " E<The removal worker did not accept terminal authorization.>" . P.Failed,
		"cancel", "nothing pending |" . P.Stopped . P.Closed . P.Cancelled,
		"cancel without terminate1", "nothing pending | E<Could not cancel the exact removal worker.> wait(21,5000)" . P.Closed . P.Cancelled,
		"cancel without wait1", "nothing pending |" . P.Closed . P.Cancelled,
		"cancel without terminate1 raising", "raised Error no terminate1 |",
		"cancel without wait1 raising", "raised Error no wait1 |",
		"cancel of nothing", "nothing pending |",
		"cancel before the worker", "nothing pending |" . P.Unused . P.Cancelled,
		"cancel without a process", "nothing pending | close(22) close(0) close(13) close(11) close(12)" . P.Cancelled]
}

; The folders erased, and the wait for the worker.
_UninstallStory_Folders() {
	return ["folders 1", "C:\App\config,D:\logs,C:\App: C:\App D:\logs",
		"folders 2", "D:\Config,d:\config,C:\App: C:\App D:\Config",
		"folders 3", "C:\Apple,c:\app,C:\App: C:\App C:\Apple",
		"folders 4", "C:\APP\x,E:\l,C:\App: C:\App E:\l",
		"await", "1 | wait 11,0",
		"await twice", "1 | wait 11,0 wait 21,0 nap 20 wait 11,0",
		"await too long", "raised Error The removal worker did not become ready | wait 11,0",
		"await an ended worker", "raised Error The removal worker did not become ready | wait 11,0 wait 21,0",
		"await a revoked readiness", "raised Error The removal worker readiness was revoked during its native wait | wait 11,0",
		"await no readiness", "raised Error The removal worker readiness was revoked during its native wait | wait 0,0"]
}

_UninstallStory_All() {
	Expected := _UninstallStory_Kept()
	Expected.Push(_UninstallStory_Asked()*)
	Expected.Push(_UninstallStory_Commit()*)
	Expected.Push(_UninstallStory_Folders()*)
	AssertChildReport(Expected, TestReportOfChild("fixtures\core\lifecycle\uninstall_body.ahk"))
}
Test("removal: each step that fails stops the worker, closes its handles and says so (removal-stories)", _UninstallStory_All)
