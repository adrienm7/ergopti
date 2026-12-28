; tests/unit/core/fs/refusals/test_private_handoff_steps.ahk

; ==============================================================================
; MODULE: Private Handoff Steps
; DESCRIPTION:
; The retained file handed to another program, over a stand-in of Windows
; (private_handoff_body.ahk): the exact calls that make it private, and what is
; deleted, closed and given back when one of them is refused.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\support\core\report_child.ahk

class HandoffStep {
	static Token := " CloseHandle(p#1):i", Sid := " LocalFree(psid):p" . HandoffStep.Token, Asked := " LocalFree(pasked):p" . HandoffStep.Sid
	static Parent := " CloseHandle(p#2):i" . HandoffStep.Asked
	; The folder and the file are deleted through their own handles before these close.
	static Folder := HandoffStep.Gone(3) . HandoffStep.Parent, File := HandoffStep.Gone(4) . HandoffStep.Folder
	static Kept := " CloseHandle(p#4):i CloseHandle(p#3):i" . HandoffStep.Parent
	static Done := "C:\temp\own\note.txt <caf\C3\A9>", Written := HandoffStep.Done . " | FlushFileBuffers(p#4):i" . HandoffStep.Kept
	static Unsafe := ["Error the directory did not retain its private ACL |", "Error the handoff file did not retain its private ACL |"]

	static Gone(Rank) => " SetFileInformationByHandle(p#" . Rank . ",i4,p[1],u1):i{delete 1} CloseHandle(p#" . Rank . "):i"
	; The reading of the access rules of an object, whose list Windows lends at 119.
	static Read(Rank) {
		Rule := "EqualSid(p*,p*):i IsWellKnownSid(p*,i22):i "
		return " GetSecurityInfo(p#" . Rank . ",i1,u5,p&0,p0,p&0,p0,p&0):u EqualSid(p*,p*):i GetSecurityDescriptorControl(pfound,h&0,u&0):i "
			. "GetAclInformation(p119,p[12],u12,i2):i GetAce(p119,u0,p&0):i " . Rule . "GetAce(p119,u1,p&0):i " . Rule . "LocalFree(pfound):p"
	}
	static Whole() {
		return this.Done . " | GetCurrentProcess():p OpenProcessToken(p-1,u8,p&0):i GetTokenInformation(p#1,i1,p0,u0,u&0):i GetTokenInformation(p#1,i1,p[24],u24,u&24):i "
			. "ConvertSidToStringSidW(p*,p&0):i ConvertStringSecurityDescriptorToSecurityDescriptorW(s'O:S-1-7D:P(A;OICI;FA;;;SY)(A;OICI;FA;;;S-1-7)',u1,p&0,p0):i "
			; The parent is held to add a folder in it, shared for reading and writing but not for deletion.
			. "CreateFileW(s'C:\temp\',u0x100024,u3,p0,u3,u0x2000000,p0):p"
			. " NtCreateFile(p&0,u0x1301A2,p[48],p[16],p0,u16,u3,u2,u0x200021,p0,u0):u{p#2 own 6/6 size30 flags40 pasked}" . this.Read(3)
			; The file is new, shared with nobody and written through.
			. " NtCreateFile(p&0,u0xC0110000,p[48],p[16],p0,u128,u0,u2,u0x200062,p0,u0):u{p#3 note.txt 16/16 size30 flags40 pasked}" . this.Read(4)
			. " WriteFile(p#4,p*,u5,u&0,p0):i FlushFileBuffers(p#4):i" . this.Kept
	}
}

; Each step that can be refused, with the words of its refusal and what is left to undo.
_HandoffStep_Refusals() {
	S := HandoffStep, Found := " LocalFree(pfound):p", Relative := "Error relative open of a held folder refused (NTSTATUS 0xC0000022) |{p#"
	Refused := ["OpenProcessToken1", "OSError (5) at open user token |", "", "GetTokenInformation2", "OSError (5) at read token user |", S.Token,
		"ConvertSidToStringSidW1", "OSError (5) at format token SID |", S.Token,
		"ConvertStringSecurityDescriptorToSecurityDescriptorW1", "OSError (5) at build private directory security |", S.Sid,
		"CreateFileW1", "OSError (5) at anchor folder open |", S.Asked,
		"NtCreateFile1", Relative . "2 own 6/6 size30 flags40 pasked}", S.Parent, "NtCreateFile2", Relative . "3 note.txt 16/16 size30 flags40 pasked}", S.Folder,
		"WriteFile1", "OSError (5) at private handoff write |", S.File, "FlushFileBuffers1", "OSError (5) at private handoff flush |", S.File]
	for Rank, Undone in [S.Folder, S.File]
		for Step in ["GetSecurityInfo" . Rank, "EqualSid" . (3 * Rank - 2), "GetSecurityDescriptorControl" . Rank, "GetAclInformation" . Rank,
				"GetAce" . (2 * Rank - 1), "GetAce" . (2 * Rank)]
			Refused.Push(Step, S.Unsafe[Rank], Found . Undone)
	Expected := []
	loop Refused.Length // 3 {
		Step := Refused[3 * A_Index - 2], Undone := Refused[3 * A_Index]
		Expected.Push("whole refused " . Step, Refused[3 * A_Index - 1] . Undone)
		; A call that raises lends nothing, and its own words are kept.
		if Step ~= "^GetSecurityInfo"
			Undone := SubStr(Undone, StrLen(Found) + 1)
		Expected.Push("whole raised " . Step, "Error raised by " . Step . " |" . Undone)
	}
	return Expected
}

_HandoffStep_Contents() {
	S := HandoffStep, Write := "OSError (5) at private handoff write |"
	return ["whole", S.Whole(), "in pieces", S.Done . " | WriteFile(p#4,p*,u5,u&0,p0):i WriteFile(p#4,p*,u3,u&0,p0):i WriteFile(p#4,p*,u1,u&0,p0):i FlushFileBuffers(p#4):i" . S.Kept,
		"empty", StrReplace(S.Written, "caf\C3\A9"), "slash", StrReplace(S.Written, "C:\temp", "C:/temp"),
		"nothing written", Write . S.File, "too much written", Write . S.File, "too much written later", Write . S.File,
		"stuck file", "OSError (5); owned handoff file cleanup failed at private handoff write |" . S.File,
		"stuck folder", "OSError (5); owned handoff directory cleanup failed at private handoff write |" . S.File,
		"stuck both", "OSError (5); owned handoff file cleanup failed; owned handoff directory cleanup failed at private handoff write |" . S.File]
}

; Rules of access that are not exactly full rights for the user and for the system.
_HandoffStep_Rules() {
	S := HandoffStep, Expected := ["memory at the lowest address", "p*", "unprotected is enough when not asked", "1"]
	for Rank, Undone in [S.Folder, S.File]
		for Rule in ["no owner", "owner", "no list", "no descriptor", "control", "rules", "rule0 type", "rule1 type", "rule0 rights", "rule1 rights", "rule0 who",
				"rule1 who", "twice the user", "twice the system"]
			Expected.Push(Rule . Rank, S.Unsafe[Rank] . Undone)
	return Expected
}

_HandoffStep_Arguments() {
	Text := "A private handoff requires a parent and UTF-8 text", Leaf := "A private handoff requires literal leaf names"
	Expected := ["text with a NUL", "A private handoff cannot contain NUL", "arguments 1", Text, "arguments 2", Text]
	loop 6
		Expected.Push("arguments " . (A_Index + 2), Leaf)
	return Expected
}

_HandoffStep_All() {
	S := HandoffStep, Expected := _HandoffStep_Contents()
	Expected.Push(_HandoffStep_Refusals()*), Expected.Push(_HandoffStep_Rules()*), Expected.Push(_HandoffStep_Arguments()*)
	Before := " | GetCurrentProcess():p OpenProcessToken(p-1,u8,p&0):i GetTokenInformation(p#1,i1,p0,u0,u&0):i"
	Expected.Push("no size", "OSError (5) at size token user" . Before . S.Token, "nobody", "OSError (5) at format token SID" . Before . " GetTokenInformation(p#1,i1,p[24],u24,u&24):i" . S.Token,
		"least size", StrReplace(StrReplace(S.Whole(), "p[24],u24", "p[8],u8"), "u&24", "u&8"))
	AssertChildReport(Expected, TestReportOfChild("fixtures\core\fs\private_handoff_body.ahk"))
}
Test("private handoff: every refused step deletes, closes and gives back what it had (private-handoff-steps)", _HandoffStep_All)
