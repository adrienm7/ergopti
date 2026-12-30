; tests/fixtures/core/fs/private_handoff_body.ahk

; ==============================================================================
; MODULE: Private Handoff Over A Fake Windows
; DESCRIPTION:
; Writes one private handoff over stand-ins of the native calls, with each call
; refused or raising in turn and each access rule Windows could answer.
; Argument: the report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Include ..\stand_ins\fake_windows.ahk
#Include ..\..\..\..\core\fs\adapters\file_system.ahk

; Security identifiers are memory whose first number tells who it is.
class HandoffPeople {
	static User := 7, System := 18, Stranger := 9
	static Of(Who) {
		static Kept := Map()
		if !Kept.Has(Who)
			Kept[Who] := Buffer(16, 0), NumPut("UInt", Who, Kept[Who])
		return Kept[Who].Ptr
	}
	; The answer asked of the directory (1) or of the file (2), else the usual one.
	static Said(Key, Usual) => FakeWindows.Answers.Get(Key . FakeWindows.Counts["GetSecurityInfo"], Usual)
}
class HandoffCalls {
	static GetCurrentProcess(Items, Refused) => -1
	static OpenProcessToken(Items, Refused) {
		Token := Items[3]
		if !Refused
			%Token% := FakeWindows.Give()
		return !Refused
	}
	static GetTokenInformation(Items, Refused) {
		Needed := Items[5], %Needed% := FakeWindows.Answers.Get("needed", 24)
		if Items[3] is Buffer
			NumPut("Ptr", FakeWindows.Answers.Has("nobody") ? 0 : HandoffPeople.Of(HandoffPeople.User), Items[3])
		return !Refused && Items[3] is Buffer
	}
	static ConvertSidToStringSidW(Items, Refused) {
		Text := Items[2]
		if !Refused
			%Text% := FakeWindows.Lend("sid"), StrPut("S-1-" . NumGet(Items[1], "UInt"), %Text%, "UTF-16")
		return !Refused
	}
	static ConvertStringSecurityDescriptorToSecurityDescriptorW(Items, Refused) {
		Made := Items[3]
		if !Refused
			%Made% := FakeWindows.Lend("asked")
		return !Refused
	}
	static GetSecurityInfo(Items, Refused) {
		Owner := Items[4], Dacl := Items[6], Found := Items[8]
		%Owner% := HandoffPeople.Said("no owner", 0) ? 0 : HandoffPeople.Of(HandoffPeople.Said("owner", HandoffPeople.User))
		%Dacl% := HandoffPeople.Said("no list", 0) ? 0 : 0x77
		%Found% := HandoffPeople.Said("no descriptor", 0) ? 0 : FakeWindows.Lend("found")
		return Refused ? 5 : 0
	}
	static EqualSid(Items, Refused) => !Refused && NumGet(Items[1], "UInt") == NumGet(Items[2], "UInt")
	static GetSecurityDescriptorControl(Items, Refused) {
		Control := Items[2], Revision := Items[3]
		%Control% := HandoffPeople.Said("control", 0x9004), %Revision% := 1
		return !Refused
	}
	static GetAclInformation(Items, Refused) => (NumPut("UInt", HandoffPeople.Said("rules", 2), "UInt", 72, "UInt", 0, Items[2]), !Refused)
	; An access rule: its type, flags and size, its rights at 4 and its owner at 8.
	static GetAce(Items, Refused) {
		static Room := Buffer(64, 0)
		Rule := Items[3], Rank := Items[2]
		if Rank > 1
			return 0
		Who := HandoffPeople.Said("rule" . Rank . " who", Rank ? HandoffPeople.User : HandoffPeople.System)
		NumPut("UChar", HandoffPeople.Said("rule" . Rank . " type", 0), "UChar", 3, "UShort", 0x24, "UInt", HandoffPeople.Said("rule" . Rank . " rights", 0x1F01FF),
			"UInt", Who, Room, 32)
		%Rule% := Room.Ptr + 32
		return !Refused
	}
	static IsWellKnownSid(Items, Refused) => !Refused && Items[2] == 22 && NumGet(Items[1], "UInt") == HandoffPeople.System
}
FakeWindowsLearn(HandoffCalls)

PrivateHandoff(Parent := "C:\temp\", Text := "caf" . Chr(0xE9)) {
	Path := FSWritePrivateRetained(Parent, "own", "note.txt", Text)
	return Path . " <" . FakeWindowsHeld(4) . ">"
}
Handoff := PrivateHandoff.Bind()
FakeWindowsTellEach("whole", Handoff, , "^(GetCurrentProcess1|GetTokenInformation1|EqualSid[2356]|IsWellKnownSid[1-4]|LocalFree\d|CloseHandle\d)$")
PrivateHandoffWith(Label, Refused, Settings*) {
	FakeWindows.Reset(Refused, , Map(Settings*)), FakeWindowsTell(Label, PrivateHandoff.Bind(), Settings.Length && Refused == "" ? "SetFileInformationByHandle" : "")
}
FakeWindows.Reset(, , Map("write limit", 2)), FakeWindowsTell("in pieces", Handoff, "WriteFile")
FakeWindows.Reset(), FakeWindowsTell("empty", PrivateHandoff.Bind(, ""), "FlushFileBuffers")
FakeWindows.Reset(), FakeWindowsTell("slash", PrivateHandoff.Bind("C:/temp/"), "FlushFileBuffers")
PrivateHandoffWith("nothing written", "", "write limit", 0)
PrivateHandoffWith("too much written", "", "write excess", 1)
PrivateHandoffWith("too much written later", "", "write limit", 2, "write excess", 1)
for Row in [["no size", "needed", 7], ["least size", "needed", 8], ["nobody", "nobody", 1]]
	FakeWindows.Reset(, , Map(Row[2], Row[3])), FakeWindowsTell(Row[1], Handoff)
PrivateHandoffWith("stuck file", "WriteFile1 SetFileInformationByHandle1")
PrivateHandoffWith("stuck folder", "WriteFile1 SetFileInformationByHandle2")
PrivateHandoffWith("stuck both", "WriteFile1 SetFileInformationByHandle1 SetFileInformationByHandle2")
for Rank in [1, 2] {
	for Key, Value in Map("no owner", 1, "owner", 9, "no list", 1, "no descriptor", 1, "control", 0x8005, "rules", 3, "rule0 type", 1, "rule1 type", 1,
			"rule0 rights", 0x1F01FE, "rule1 rights", 0x1201FF, "rule0 who", 9, "rule1 who", 9)
		PrivateHandoffWith(Key . Rank, "", Key . Rank, Value)
	PrivateHandoffWith("twice the user" . Rank, "", "rule0 who" . Rank, 7)
	PrivateHandoffWith("twice the system" . Rank, "", "rule1 who" . Rank, 18)
}
FileAppend("memory at the lowest address: " . FakeWindows.Show("Ptr", 0x10000) . "`n", A_Args[1], "UTF-8-RAW")
FileAppend("unprotected is enough when not asked: " . HandoffUnprotected() . "`n", A_Args[1], "UTF-8-RAW")
HandoffUnprotected() {
	FakeWindows.Reset(, , Map("control1", 0x8005))
	return _FSPrivateRetainedSecurityMatches(1, HandoffPeople.Of(7), false)
}
HandoffRefusal(Row*) {
	try FSWritePrivateRetained(Row*)
	catch as Err
		return Err.Message
}
for Row in [["", "d", "f", "x"], ["C:\t", "d", "f", 5], ["C:\t", "..", "f", "x"], ["C:\t", "d", ".", "x"], ["C:\t", "", "f", "x"], ["C:\t", "a\b", "f", "x"],
		["C:\t", "a/b", "f", "x"], ["C:\t", "d", "a:b", "x"]]
	FileAppend("arguments " . A_Index . ": " . HandoffRefusal(Row*) . "`n", A_Args[1], "UTF-8-RAW")
Text := "abcd"
NumPut("UShort", 0, StrPtr(Text), 4)
FileAppend("text with a NUL: " . HandoffRefusal("C:\t", "d", "f", Text) . "`n", A_Args[1], "UTF-8-RAW")
ExitApp(0)
