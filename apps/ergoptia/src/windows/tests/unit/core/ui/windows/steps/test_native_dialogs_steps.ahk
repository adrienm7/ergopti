; tests/unit/core/ui/windows/steps/test_native_dialogs_steps.ahk

; ==============================================================================
; MODULE: Dialogs Of Windows
; DESCRIPTION:
; A folder chosen with the dialog of Windows, whose calls come back while it is open,
; then the other dialogs, each call refused or raising in turn
; (folder_choice_body.ahk). A line is the answer, then the calls in their order.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\..\support\core\report_child.ahk

; Texts several lines share.
class _NDSPiece {
	static Owned := "process thread is window(800) owner of(800) com(0,2) "
	static Rooted := "root(C:\root,0,0,0) callback(F,4) browse(800,500,Prompt,240,700,64) "
	static Ready := "is window(900) owner of(900) lease(900,NativeFolderPickerLease) take lease(900,NativeFolderPickerLease) caption(900,[Title]) lease(900,NativeFolderPickerLease) initial(900,1127,1,C:\start) back 0"
	static Closing := "is window(900) owner of(900) lease(900,NativeFolderPickerLease) post(900,16,0,0)"
	static Validated := "is window(900) owner of(900) back 0 is window(900) owner of(900) lease(900,NativeFolderPickerLease) back 1"
	static Taken := "is window(900) owner of(900) lease(900,NativeFolderPickerLease) take lease(900,NativeFolderPickerLease) caption(900,[Title])"
	static Freed := "free(600) free(500) free callback(700) com end"
	static Stays := "raised Error Native folder ownership settlement failed: the native folder modal did not acknowledge window retirement"
	static Unsettled := "raised Error Native folder ownership settlement failed: "
	static Unretired := " | settlement the native folder modal did not acknowledge window retirement"
	static Stranger := "raised Error The native folder callback does not own this window"
	static Other := "raised ValueError The native folder owner belongs to another window context"
	static Chosen := "C:\chosen | "
	static Mine := "is window(900) owner of(900) "
	static Lease := "lease(900,NativeFolderPickerLease)"
}

; A folder chosen, each call refused or raising.
__NDS_Folder() {
	P := _NDSPiece
	return ["choose a folder", P.Chosen . P.Owned . P.Rooted . P.Mine . P.Lease . " take " . P.Lease . " is window(900) caption(900,[Title]) " . P.Lease . " initial(900,1127,1,C:\start) back 0 " . P.Validated . " browse path(600,520) is window(900) " . P.Freed,
		"choose a folder without process1", P.Other . " | thread is window(800) owner of(800)",
		"choose a folder without thread1", P.Other . " | is window(800) owner of(800)",
		"choose a folder without is window1", P.Other . " |",
		"choose a folder without owner of1", P.Other . " |",
		"choose a folder without com1", P.Chosen . P.Rooted . P.Mine . P.Lease . " take " . P.Lease . " is window(900) caption(900,[Title]) " . P.Lease . " initial(900,1127,1,C:\start) back 0 " . P.Validated . " browse path(600,520) is window(900) " . P.Freed,
		"choose a folder without root1", P.Chosen . "callback(F,4) browse(800,500,Prompt,240,700,64) " . P.Mine . P.Lease . " take " . P.Lease . " is window(900) caption(900,[Title]) " . P.Lease . " initial(900,1127,1,C:\start) back 0 " . P.Validated . " browse path(600,520) is window(900) " . P.Freed,
		"choose a folder without callback1", "raised Error The native folder callback could not be acquired | free(500) com end",
		"choose a folder without is window2", P.Stranger . " | back 0 back 0 back 0 browse " . P.Freed,
		"choose a folder without owner of2", P.Stranger . " | back 0 back 0 back 0 browse " . P.Freed,
		"choose a folder without lease1", P.Chosen . "take " . P.Lease . " is window(900) caption(900,[Title]) " . P.Lease . " initial(900,1127,1,C:\start) back 0 " . P.Validated . " browse path(600,520) is window(900) " . P.Freed,
		"choose a folder without take lease1", "raised Error The native folder callback could not claim its exact window | back 0 back 0 back 0 browse " . P.Freed,
		"choose a folder without is window3", "raised Error The native folder window refused its shared caption | " . P.Closing . " back 0 back 0 back 0 browse is window(900) " . P.Freed,
		"choose a folder without caption1", "raised Error The native folder window refused its shared caption | " . P.Closing . " back 0 back 0 back 0 browse is window(900) " . P.Freed,
		"choose a folder without lease2", "raised Error The native folder caption lost its exact window lease | " . P.Closing . " back 0 back 0 back 0 browse is window(900) " . P.Freed,
		"choose a folder without initial1", P.Chosen . "back 0 " . P.Validated . " browse path(600,520) is window(900) " . P.Freed,
		"choose a folder without is window4", P.Stranger . " | " . P.Closing . " back 0 back 0 browse is window(900) " . P.Freed,
		"choose a folder without owner of3", P.Stranger . " | " . P.Closing . " back 0 back 0 browse is window(900) " . P.Freed,
		"choose a folder without is window5", P.Stranger . " | " . P.Closing . " back 0 browse is window(900) " . P.Freed,
		"choose a folder without owner of4", P.Stranger . " | " . P.Closing . " back 0 browse is window(900) " . P.Freed,
		"choose a folder without lease3", "raised Error Folder validation does not own the initialized window | " . P.Closing . " back 0 browse is window(900) " . P.Freed,
		"choose a folder without browse1", "- | is window(900) free(500) free callback(700) com end",
		"choose a folder without path1", "- | is window(900) " . P.Freed,
		"choose a folder without is window6", P.Chosen . P.Freed,
		"choose a folder without free1", P.Chosen . "free(500) free callback(700) com end",
		"choose a folder without free2", P.Chosen . "free callback(700) com end",
		"choose a folder without free callback1", P.Chosen . "com end",
		"choose a folder without com end1", "C:\chosen |",
		"choose a folder without process1 raising", "raised Error no process1 |",
		"choose a folder without thread1 raising", "raised Error no thread1 |",
		"choose a folder without is window1 raising", "raised Error no is window1 |",
		"choose a folder without owner of1 raising", "raised Error no owner of1 |",
		"choose a folder without com1 raising", "raised Error no com1 |",
		"choose a folder without root1 raising", "raised Error no root1 | com end",
		"choose a folder without callback1 raising", "raised Error no callback1 | free(500) com end",
		"choose a folder without is window2 raising", "raised Error no is window2 | back 0 back 0 back 0 browse " . P.Freed,
		"choose a folder without owner of2 raising", "raised Error no owner of2 | back 0 back 0 back 0 browse " . P.Freed,
		"choose a folder without lease1 raising", "raised Error no lease1 | back 0 back 0 back 0 browse " . P.Freed,
		"choose a folder without take lease1 raising", "raised Error no take lease1 | back 0 back 0 back 0 browse " . P.Freed,
		"choose a folder without is window3 raising", "raised Error no is window3 | " . P.Closing . " back 0 back 0 back 0 browse is window(900) " . P.Freed,
		"choose a folder without caption1 raising", "raised Error no caption1 | " . P.Closing . " back 0 back 0 back 0 browse is window(900) " . P.Freed,
		"choose a folder without lease2 raising", "raised Error no lease2 | " . P.Closing . " back 0 back 0 back 0 browse is window(900) " . P.Freed,
		"choose a folder without initial1 raising", "raised Error no initial1 | " . P.Closing . " back 0 back 0 back 0 browse is window(900) " . P.Freed,
		"choose a folder without is window4 raising", "raised Error no is window4 | " . P.Closing . " back 0 back 0 browse is window(900) " . P.Freed,
		"choose a folder without owner of3 raising", "raised Error no owner of3 | " . P.Closing . " back 0 back 0 browse is window(900) " . P.Freed,
		"choose a folder without is window5 raising", "raised Error no is window5 | " . P.Closing . " back 0 browse is window(900) " . P.Freed,
		"choose a folder without owner of4 raising", "raised Error no owner of4 | " . P.Closing . " back 0 browse is window(900) " . P.Freed,
		"choose a folder without lease3 raising", "raised Error no lease3 | " . P.Closing . " back 0 browse is window(900) " . P.Freed,
		"choose a folder without browse1 raising", "raised Error no browse1 | is window(900) free(500) free callback(700) com end",
		"choose a folder without path1 raising", "raised Error no path1 | is window(900) " . P.Freed,
		"choose a folder without is window6 raising", "raised Error no is window6 |",
		"choose a folder without free1 raising", P.Unsettled . "SelectedPidl: no free1 | free(500) free callback(700) com end",
		"choose a folder without free2 raising", P.Unsettled . "RootPidl: no free2 | free callback(700) com end",
		"choose a folder without free callback1 raising", P.Unsettled . "Callback: no free callback1 | com end",
		"choose a folder without com end1 raising", P.Unsettled . "COM: no com end1 |",
		"choose nothing", "- | " . P.Owned . P.Rooted . P.Mine . P.Lease . " take " . P.Lease . " is window(900) caption(900,[Title]) " . P.Lease . " initial(900,1127,1,C:\start) back 0 " . P.Validated . " browse is window(900) free(500) free callback(700) com end"]
}

; A dialog that stays open.
__NDS_Stays() {
	P := _NDSPiece
	return ["choose, the dialog stays", P.Stays . " | " . P.Owned . P.Rooted . P.Mine . P.Lease . " take " . P.Lease . " is window(900) caption(900,[Title]) " . P.Lease . " initial(900,1127,1,C:\start) back 0 " . P.Validated . " browse path(600,520) is window(900) " . P.Closing,
		"choose, the dialog stays without process1", P.Other . " | thread is window(800) owner of(800)",
		"choose, the dialog stays without thread1", P.Other . " | is window(800) owner of(800)",
		"choose, the dialog stays without is window1", P.Other . " |",
		"choose, the dialog stays without owner of1", P.Other . " |",
		"choose, the dialog stays without com1", P.Stays . " | " . P.Rooted . P.Mine . P.Lease . " take " . P.Lease . " is window(900) caption(900,[Title]) " . P.Lease . " initial(900,1127,1,C:\start) back 0 " . P.Validated . " browse path(600,520) is window(900) " . P.Closing,
		"choose, the dialog stays without root1", P.Stays . " | callback(F,4) browse(800,500,Prompt,240,700,64) " . P.Mine . P.Lease . " take " . P.Lease . " is window(900) caption(900,[Title]) " . P.Lease . " initial(900,1127,1,C:\start) back 0 " . P.Validated . " browse path(600,520) is window(900) " . P.Closing,
		"choose, the dialog stays without callback1", "raised Error The native folder callback could not be acquired | free(500) com end",
		"choose, the dialog stays without is window2", P.Stranger . " | back 0 back 0 back 0 browse " . P.Freed,
		"choose, the dialog stays without owner of2", P.Stranger . " | back 0 back 0 back 0 browse " . P.Freed,
		"choose, the dialog stays without lease1", P.Stays . " | take " . P.Lease . " is window(900) caption(900,[Title]) " . P.Lease . " initial(900,1127,1,C:\start) back 0 " . P.Validated . " browse path(600,520) is window(900) " . P.Closing,
		"choose, the dialog stays without take lease1", "raised Error The native folder callback could not claim its exact window | back 0 back 0 back 0 browse " . P.Freed,
		"choose, the dialog stays without is window3", "raised Error The native folder window refused its shared caption" . P.Unretired . " | " . P.Closing . " back 0 back 0 back 0 browse is window(900) " . P.Closing,
		"choose, the dialog stays without caption1", "raised Error The native folder window refused its shared caption" . P.Unretired . " | " . P.Closing . " back 0 back 0 back 0 browse is window(900) " . P.Closing,
		"choose, the dialog stays without lease2", "raised Error The native folder caption lost its exact window lease" . P.Unretired . " | " . P.Closing . " back 0 back 0 back 0 browse is window(900) " . P.Closing,
		"choose, the dialog stays without initial1", P.Stays . " | back 0 " . P.Validated . " browse path(600,520) is window(900) " . P.Closing,
		"choose, the dialog stays without is window4", P.Stranger . P.Unretired . " | " . P.Closing . " back 0 back 0 browse is window(900) " . P.Closing,
		"choose, the dialog stays without owner of3", P.Stranger . P.Unretired . " | " . P.Closing . " back 0 back 0 browse is window(900) " . P.Closing,
		"choose, the dialog stays without is window5", P.Stranger . P.Unretired . " | " . P.Closing . " back 0 browse is window(900) " . P.Closing,
		"choose, the dialog stays without owner of4", P.Stranger . P.Unretired . " | " . P.Closing . " back 0 browse is window(900) " . P.Closing,
		"choose, the dialog stays without lease3", "raised Error Folder validation does not own the initialized window" . P.Unretired . " | " . P.Closing . " back 0 browse is window(900) " . P.Closing,
		"choose, the dialog stays without browse1", P.Stays . " | is window(900) " . P.Closing,
		"choose, the dialog stays without path1", P.Stays . " | is window(900) " . P.Closing,
		"choose, the dialog stays without is window6", P.Chosen . P.Freed,
		"choose, the dialog stays without is window7", P.Stays . " |",
		"choose, the dialog stays without owner of5", P.Stays . " |",
		"choose, the dialog stays without lease4", P.Stays . " |",
		"choose, the dialog stays without post1", P.Unsettled . "the exact unfinished folder modal refused cancellation" . P.Unretired . " |",
		"choose, the dialog stays without process1 raising", "raised Error no process1 |",
		"choose, the dialog stays without thread1 raising", "raised Error no thread1 |",
		"choose, the dialog stays without is window1 raising", "raised Error no is window1 |",
		"choose, the dialog stays without owner of1 raising", "raised Error no owner of1 |",
		"choose, the dialog stays without com1 raising", "raised Error no com1 |",
		"choose, the dialog stays without root1 raising", "raised Error no root1 | com end",
		"choose, the dialog stays without callback1 raising", "raised Error no callback1 | free(500) com end",
		"choose, the dialog stays without is window2 raising", "raised Error no is window2 | back 0 back 0 back 0 browse " . P.Freed,
		"choose, the dialog stays without owner of2 raising", "raised Error no owner of2 | back 0 back 0 back 0 browse " . P.Freed,
		"choose, the dialog stays without lease1 raising", "raised Error no lease1 | back 0 back 0 back 0 browse " . P.Freed,
		"choose, the dialog stays without take lease1 raising", "raised Error no take lease1 | back 0 back 0 back 0 browse " . P.Freed,
		"choose, the dialog stays without is window3 raising", "raised Error no is window3" . P.Unretired . " | " . P.Closing . " back 0 back 0 back 0 browse is window(900) " . P.Closing,
		"choose, the dialog stays without caption1 raising", "raised Error no caption1" . P.Unretired . " | " . P.Closing . " back 0 back 0 back 0 browse is window(900) " . P.Closing,
		"choose, the dialog stays without lease2 raising", "raised Error no lease2" . P.Unretired . " | " . P.Closing . " back 0 back 0 back 0 browse is window(900) " . P.Closing,
		"choose, the dialog stays without initial1 raising", "raised Error no initial1" . P.Unretired . " | " . P.Closing . " back 0 back 0 back 0 browse is window(900) " . P.Closing,
		"choose, the dialog stays without is window4 raising", "raised Error no is window4" . P.Unretired . " | " . P.Closing . " back 0 back 0 browse is window(900) " . P.Closing,
		"choose, the dialog stays without owner of3 raising", "raised Error no owner of3" . P.Unretired . " | " . P.Closing . " back 0 back 0 browse is window(900) " . P.Closing,
		"choose, the dialog stays without is window5 raising", "raised Error no is window5" . P.Unretired . " | " . P.Closing . " back 0 browse is window(900) " . P.Closing,
		"choose, the dialog stays without owner of4 raising", "raised Error no owner of4" . P.Unretired . " | " . P.Closing . " back 0 browse is window(900) " . P.Closing,
		"choose, the dialog stays without lease3 raising", "raised Error no lease3" . P.Unretired . " | " . P.Closing . " back 0 browse is window(900) " . P.Closing,
		"choose, the dialog stays without browse1 raising", "raised Error no browse1" . P.Unretired . " | is window(900) " . P.Closing,
		"choose, the dialog stays without path1 raising", "raised Error no path1" . P.Unretired . " | is window(900) " . P.Closing,
		"choose, the dialog stays without is window6 raising", "raised Error no is window6 |",
		"choose, the dialog stays without is window7 raising", "raised Error no is window7 |",
		"choose, the dialog stays without owner of5 raising", "raised Error no owner of5 |",
		"choose, the dialog stays without lease4 raising", "raised Error no lease4 |",
		"choose, the dialog stays without post1 raising", P.Unsettled . "unfinished cancellation: no post1" . P.Unretired . " |"]
}

; What the folder is asked with.
__NDS_Asked() {
	P := _NDSPiece
	return ["choose", P.Chosen . P.Owned . P.Rooted . "browse path(600,520) " . P.Freed,
		"choose without root nor owner", P.Chosen . "process thread com(0,2) callback(F,4) browse(0,0,Prompt,240,700,64) " . P.Mine . P.Lease . " take " . P.Lease . " is window(900) caption(900,[Title]) " . P.Lease . " back 0 " . P.Validated . " browse path(600,520) is window(900) free(600) free callback(700) com end",
		"choose with 0", P.Chosen . P.Owned . P.Rooted . "browse path(600,520) " . P.Freed,
		"choose with 1", P.Chosen . P.Owned . "root(C:\root,0,0,0) callback(F,4) browse(800,500,Prompt,40,700,64) browse path(600,520) " . P.Freed,
		"choose with 2", P.Chosen . P.Owned . "root(C:\root,0,0,0) callback(F,4) browse(800,500,Prompt,250,700,64) browse path(600,520) " . P.Freed,
		"choose with 3", P.Chosen . P.Owned . "root(C:\root,0,0,0) callback(F,4) browse(800,500,Prompt,50,700,64) browse path(600,520) " . P.Freed,
		"choose with 4", P.Chosen . P.Owned . "root(C:\root,0,0,0) callback(F,4) browse(800,500,Prompt,200,700,64) browse path(600,520) " . P.Freed,
		"choose with 5", P.Chosen . P.Owned . "root(C:\root,0,0,0) callback(F,4) browse(800,500,Prompt,0,700,64) browse path(600,520) " . P.Freed,
		"choose with 6", P.Chosen . P.Owned . "root(C:\root,0,0,0) callback(F,4) browse(800,500,Prompt,210,700,64) browse path(600,520) " . P.Freed,
		"choose with 7", P.Chosen . P.Owned . "root(C:\root,0,0,0) callback(F,4) browse(800,500,Prompt,10,700,64) browse path(600,520) " . P.Freed,
		"choose with 8", "raised ValueError Native folder options must contain only the three supported bits |",
		"choose with -1", "raised ValueError Native folder options must contain only the three supported bits |",
		"choose with '7'", P.Chosen . P.Owned . "root(C:\root,0,0,0) callback(F,4) browse(800,500,Prompt,10,700,64) browse path(600,520) " . P.Freed,
		"choose with 'x'", "raised ValueError Native folder options must contain only the three supported bits |",
		"choose with a real", "raised ValueError Native folder options must contain only the three supported bits |",
		"choose in a blank alone", P.Chosen . P.Owned . "callback(F,4) browse(800,0,Prompt,240,700,64) " . P.Mine . P.Lease . " take " . P.Lease . " is window(900) caption(900,[Title]) " . P.Lease . " back 0 browse path(600,520) is window(900) free(600) free callback(700) com end",
		"choose in a blank root", P.Chosen . P.Owned . "callback(F,4) browse(800,0,Prompt,240,700,64) " . P.Mine . P.Lease . " take " . P.Lease . " is window(900) caption(900,[Title]) " . P.Lease . " initial(900,1127,1,C:\start) back 0 browse path(600,520) is window(900) free(600) free callback(700) com end",
		"choose in a root alone", P.Chosen . P.Owned . P.Rooted . P.Mine . P.Lease . " take " . P.Lease . " is window(900) caption(900,[Title]) " . P.Lease . " back 0 browse path(600,520) is window(900) " . P.Freed,
		"choose in a root and a blank", P.Chosen . P.Owned . P.Rooted . P.Mine . P.Lease . " take " . P.Lease . " is window(900) caption(900,[Title]) " . P.Lease . " initial(900,1127,1,C:\start) back 0 browse path(600,520) is window(900) " . P.Freed,
		"choose in a root and a tab", P.Chosen . P.Owned . P.Rooted . P.Mine . P.Lease . " take " . P.Lease . " is window(900) caption(900,[Title]) " . P.Lease . " initial(900,1127,1,C:\start) back 0 browse path(600,520) is window(900) " . P.Freed,
		"choose in a root and two blanks", P.Chosen . P.Owned . "root(C:\root ,0,0,0) callback(F,4) browse(800,500,Prompt,240,700,64) " . P.Mine . P.Lease . " take " . P.Lease . " is window(900) caption(900,[Title]) " . P.Lease . " initial(900,1127,1,C:\start) back 0 browse path(600,520) is window(900) " . P.Freed,
		"choose in a root that ends in a blank", P.Chosen . P.Owned . "root(C:\root ,0,0,0) callback(F,4) browse(800,500,Prompt,240,700,64) " . P.Mine . P.Lease . " take " . P.Lease . " is window(900) caption(900,[Title]) " . P.Lease . " back 0 browse path(600,520) is window(900) " . P.Freed,
		"choose in a start alone", P.Chosen . P.Owned . "callback(F,4) browse(800,0,Prompt,240,700,64) " . P.Mine . P.Lease . " take " . P.Lease . " is window(900) caption(900,[Title]) " . P.Lease . " initial(900,1127,1,C:\start) back 0 browse path(600,520) is window(900) free(600) free callback(700) com end",
		"choose in two stars", P.Chosen . P.Owned . P.Rooted . P.Mine . P.Lease . " take " . P.Lease . " is window(900) caption(900,[Title]) " . P.Lease . " initial(900,1127,1,C:\a*b) back 0 browse path(600,520) is window(900) " . P.Freed,
		"choose with a number for prompt", "raised ValueError Native folder text must be a string without a NUL |",
		"choose with a number for root", "raised ValueError Native folder text must be a string without a NUL |",
		"choose with a number for title", P.Chosen . P.Owned . "callback(F,4) browse(800,0,Prompt,240,700,64) browse path(600,520) free(600) free callback(700) com end",
		"choose with an owner below nothing", "raised ValueError The native folder owner must be an explicit HWND or zero |",
		"choose with an owner in words", "raised ValueError The native folder owner must be an explicit HWND or zero |",
		"choose with an owner of one", P.Chosen . "process thread is window(1) owner of(1) com(0,2) root(C:\root,0,0,0) callback(F,4) browse(1,500,Prompt,240,700,64) browse path(600,520) " . P.Freed,
		"choose for the window of another", P.Other . " | process thread is window(800) owner of(800)",
		"choose for the window of another thread", P.Other . " | process thread is window(800) owner of(800)",
		"choose without a root found", "raised Error The native folder navigation root could not be resolved: 0 | " . P.Owned . "root(C:\root,0,0,0) com end",
		"choose with a root refused", "raised Error The native folder navigation root could not be resolved: 5 | " . P.Owned . "root(C:\root,0,0,0) free(500) com end",
		"choose, COM there already", P.Chosen . P.Owned . P.Rooted . "browse path(600,520) " . P.Freed,
		"choose, COM of another kind", "raised Error The native folder picker could not acquire its COM apartment: 2 | process thread is window(800) owner of(800) com(0,2)",
		"choose by another native", "raised ValueError The native folder ABI owner must be an object or default zero |",
		"choose by no native", "raised ValueError The native folder ABI owner must be an object or default zero |"]
}

; What the dialog calls badly.
__NDS_Back() {
	P := _NDSPiece
	return ["dialog, an unknown call", P.Chosen . P.Owned . P.Rooted . P.Mine . P.Lease . " take " . P.Lease . " is window(900) caption(900,[Title]) " . P.Lease . " initial(900,1127,1,C:\start) back 0 " . P.Mine . "back 0 " . P.Mine . "back 0 browse path(600,520) is window(900) " . P.Freed,
		"dialog, ready for another", "raised Error The native folder callback does not own this invocation | " . P.Owned . P.Rooted . "back 0 browse " . P.Freed,
		"dialog, ready in no window", P.Stranger . " | " . P.Owned . P.Rooted . "back 0 browse " . P.Freed,
		"dialog, ready twice", "raised Error The native folder window was initialized twice | " . P.Owned . P.Rooted . P.Mine . P.Lease . " take " . P.Lease . " is window(900) caption(900,[Title]) " . P.Lease . " initial(900,1127,1,C:\start) back 0 " . P.Mine . P.Closing . " back 0 back 0 browse is window(900) " . P.Freed,
		"dialog, typed before it is ready", "raised Error Folder validation does not own the initialized window | " . P.Owned . P.Rooted . P.Mine . "back 0 browse " . P.Freed,
		"dialog, typed for another", "raised Error The native folder callback does not own this invocation | " . P.Owned . P.Rooted . P.Mine . P.Lease . " take " . P.Lease . " is window(900) caption(900,[Title]) " . P.Lease . " initial(900,1127,1,C:\start) back 0 " . P.Closing . " back 0 browse is window(900) " . P.Freed,
		"dialog, typed in another window", "raised Error Folder validation does not own the initialized window | " . P.Owned . P.Rooted . P.Mine . P.Lease . " take " . P.Lease . " is window(900) caption(900,[Title]) " . P.Lease . " initial(900,1127,1,C:\start) back 0 is window(901) owner of(901) " . P.Closing . " back 0 browse is window(900) " . P.Freed,
		"dialog of another process", P.Stranger . " | " . P.Owned . P.Rooted . P.Mine . "back 0 browse " . P.Freed,
		"dialog lent already", "raised Error The native folder callback could not claim its exact window | " . P.Owned . P.Rooted . P.Mine . P.Lease . " back 0 browse " . P.Freed,
		"dialog whose lease is lost", "raised Error Folder validation does not own the initialized window | " . P.Owned . P.Rooted . P.Mine . P.Lease . " take " . P.Lease . " is window(900) caption(900,[Title]) " . P.Lease . " initial(900,1127,1,C:\start) back 0 " . P.Mine . P.Lease . " " . P.Mine . P.Lease . " back 0 browse is window(900) " . P.Freed,
		"dialog, no lease, stays", P.Chosen . P.Owned . P.Rooted . P.Mine . P.Lease . " take " . P.Lease . " is window(900) caption(900,[Title]) " . P.Lease . " initial(900,1127,1,C:\start) back 0 browse path(600,520) is window(900) " . P.Freed,
		"dialog, no caption nor end", "raised Error The native folder window refused its shared caption | The refused native folder window could not be closed | " . P.Owned . P.Rooted . P.Mine . P.Lease . " take " . P.Lease . " is window(900) caption(900,[Title]) " . P.Closing . " back 0 browse is window(900) " . P.Freed,
		"dialog, no caption, end raises", "raised Error The native folder window refused its shared caption | no post | " . P.Owned . P.Rooted . P.Mine . P.Lease . " take " . P.Lease . " is window(900) caption(900,[Title]) " . P.Closing . " back 0 browse is window(900) " . P.Freed,
		"dialog called back once done", "0 | " . P.Owned . P.Rooted . "browse path(600,520) " . P.Freed,
		"dialog, nothing freed", P.Unsettled . "SelectedPidl: no free | settlement RootPidl: no free again | settlement Callback: no callback | settlement COM: no com | " . P.Owned . P.Rooted . "browse path(600,520) " . P.Freed,
		"no window", "0 |",
		"no window to match", "0 |",
		"no path", "- | path(5,520)"]
}

; The other dialogs.
__NDS_Others() {
	return ["message", "OK | message(t,[title],Iconx)",
		"message without message1", "0 |",
		"message without message1 raising", "raised Error no message1 |",
		"message bare", "OK | message(,[],)",
		"file", "C:\f | file(S,C:\,[title],*.txt)",
		"file without file1", "0 |",
		"file without file1 raising", "raised Error no file1 |",
		"file bare", "C:\f | file(,,[],)",
		"input", "Object OK 'typed' | input(p,[title],w5,d)",
		"input without input1", "0 |",
		"input without input1 raising", "raised Error no input1 |",
		"input bare", "Object OK 'typed' | input(,[],,)",
		"input twice", "Object OK 'typed' | input(a,[],,) input(b,[],,)",
		"input after one that failed", "Object OK 'typed' | input(a,[],,) input(b,[],,)",
		"input in an input", "Object OK 'outer' | input(p,[title],,) process find([title] ahk_pid 41) activate(77) inside Object Cancel ''",
		"input in an input not found", "Object OK 'outer' | input(p,[title],,) process find([title] ahk_pid 41) inside Object Cancel ''"]
}

__NDS_All() {
	Expected := __NDS_Folder()
	Expected.Push(__NDS_Stays()*)
	Expected.Push(__NDS_Asked()*)
	Expected.Push(__NDS_Back()*)
	Expected.Push(__NDS_Others()*)
	AssertChildReport(Expected, TestReportOfChild("fixtures\core\ui\folder_choice_body.ahk"))
}
Test("native dialogs: whatever Windows refuses, one folder or one error comes back and everything made is freed (native-dialogs)", __NDS_All)
