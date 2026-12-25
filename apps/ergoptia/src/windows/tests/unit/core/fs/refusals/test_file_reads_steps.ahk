; tests/unit/core/fs/refusals/test_file_reads_steps.ahk

; ==============================================================================
; MODULE: File Reads And Conditions Steps
; DESCRIPTION:
; What the file adapter asks of Windows to read, to compare and to publish on a
; condition, over a stand-in of it (file_reads_body.ahk): what each entry answers
; and closes when a call is refused or raises, and the configuration entries when
; one of their own functions was replaced.
; A line is the answer, what stays held, then the calls after the refused one.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\support\core\report_child.ahk

; Texts several lines share.
class ReadStepPiece {
	; For reading, shared for reading only.
	static Exact := " CreateFileW(s'C:\a',u0x80000000,u1,p0,u3,u128,p0):p"
	; The size is asked again: the file did not grow meanwhile.
	static Read := " GetFileSizeEx(p#1,l&0):i ReadFile(p#1,p*,u5,u&0,p0):i GetFileSizeEx(p#1,l&0):i RtlCompareMemory(p[5],p[6],q5):q"
	static Closed := " CloseHandle(p#1):i"
	static Shut := " FileClose(p#1)"
	static Opened := " FileOpen(s'C:\a',s'r',s'UTF-8-RAW')"
	static Known := " GetFileInformationByHandle(p#1,p*):i"
	static Published := " NtSetInformationFile(p#3,p[16],p[24],u24,u10):u{1 p#2 a 2} FlushFileBuffers(p#3):i CloseHandle(p#3):i CloseHandle(p#2):i"
	static Unfit := "0 <a publication needs a path, a string payload and a source precondition> | told 'a publication needs a path, a string payload and a source precondition'"
}

; Whole texts and texts within a bound.
_ReadStep_Texts() {
	P := ReadStepPiece
	return ["read", "<oneé> |" . P.Opened . " FileText(p#1,s''):s" . P.Shut,
		"read refused FileOpen1", "0 |",
		"read refused FileText1", "<oneé> |" . P.Shut,
		"read refused FileClose1", "<oneé> |",
		"read raised FileOpen1", "0 |",
		"read raised FileText1", "0 held #1 |",
		"read raised FileClose1", "0 held #1 |",
		"bounded", "<oneé> |" . P.Opened . " FileText(p#1,s6):s" . P.Shut,
		"bounded refused FileOpen1", "0 |",
		"bounded refused FileText1", "<oneé> |" . P.Shut,
		"bounded refused FileClose1", "<oneé> |",
		"bounded raised FileOpen1", "0 |",
		"bounded raised FileText1", "0 |" . P.Shut,
		"bounded raised FileClose1", "<oneé> held #1 |",
		"bounded too long", "0 |" . P.Opened . P.Shut,
		"bounded grown", "0 |",
		"bounded grown at once", "0 |",
		"bounded by 0", "0 |",
		"bounded by 0.5", "0 |" . P.Opened . P.Shut,
		"bounded by x", "0 |",
		"stream", "1 held #1 |" . P.Opened . " place0",
		"stream refused", "<> |",
		"stream raised", "<> |",
		"reader", "1 held #1 | FileOpen(s'C:\a',s'r',s'UTF-8')"]
}

; Exact texts, whose bytes are proven.
_ReadStep_Exact() {
	P := ReadStepPiece
	return ["exact", "<oneé> |" . P.Exact . P.Read . P.Closed,
		"exact refused CreateFileW1", "0 |",
		"exact refused GetFileSizeEx1", "0 |" . P.Closed,
		"exact refused ReadFile1", "0 |" . P.Closed,
		"exact refused GetFileSizeEx2", "0 |" . P.Closed,
		"exact refused RtlCompareMemory1", "<oneé> |" . P.Closed,
		"exact refused CloseHandle1", "0 busy on #1 held #1 |",
		"exact raised CreateFileW1", "0 busy on nothing |",
		"exact raised GetFileSizeEx1", "0 |" . P.Closed,
		"exact raised ReadFile1", "0 |" . P.Closed,
		"exact raised GetFileSizeEx2", "0 |" . P.Closed,
		"exact raised RtlCompareMemory1", "0 |" . P.Closed,
		"exact raised CloseHandle1", "0 busy on #1 held #1 |",
		"exact in pieces", "<oneé> | ReadFile(p#1,p*,u5,u&0,p0):i ReadFile(p#1,p*,u3,u&0,p0):i ReadFile(p#1,p*,u1,u&0,p0):i GetFileSizeEx(p#1,l&0):i RtlCompareMemory(p[5],p[6],q5):q" . P.Closed,
		"exact cut", "0 | ReadFile(p#1,p*,u5,u&0,p0):i" . P.Closed,
		"exact with its mark", "<(mark)x> | CreateFileW(s'C:\mark',u0x80000000,u1,p0,u3,u128,p0):p GetFileSizeEx(p#1,l&0):i ReadFile(p#1,p*,u4,u&0,p0):i GetFileSizeEx(p#1,l&0):i RtlCompareMemory(p[4],p[5],q4):q" . P.Closed,
		"exact broken", "0 |" . P.Closed,
		"exact empty", "<> | CreateFileW(s'C:\none',u0x80000000,u1,p0,u3,u128,p0):p GetFileSizeEx(p#1,l&0):i GetFileSizeEx(p#1,l&0):i" . P.Closed,
		"exact of size -1", "0 |" . P.Closed,
		"exact of size 2147483648", "0 |" . P.Closed,
		"exact resized", "0 |" . P.Closed,
		"exact within 4", "0 |" . P.Closed,
		"exact within 5", "<oneé> |" . P.Closed,
		"exact bound 1", "0",
		"exact bound 2", "0",
		"exact bound 3", "0",
		"matches", "100 |"]
}

; The configuration's read, which tells why the file did not open.
_ReadStep_Config() {
	P := ReadStepPiece
	return ["config", "<oneé> 0 |" . P.Exact . P.Read . P.Closed,
		"config refused CreateFileW1", "0 5 |",
		"config refused GetFileSizeEx1", "0 0 |" . P.Closed,
		"config refused ReadFile1", "0 0 |" . P.Closed,
		"config refused GetFileSizeEx2", "0 0 |" . P.Closed,
		"config refused RtlCompareMemory1", "<oneé> 0 |" . P.Closed,
		"config refused CloseHandle1", "0 0 busy on #1 held #1 |",
		"config raised CreateFileW1", "0 0 busy on nothing |",
		"config raised GetFileSizeEx1", "0 0 |" . P.Closed,
		"config raised ReadFile1", "0 0 |" . P.Closed,
		"config raised GetFileSizeEx2", "0 0 |" . P.Closed,
		"config raised RtlCompareMemory1", "0 0 |" . P.Closed,
		"config raised CloseHandle1", "0 0 busy on #1 held #1 |",
		"config alone", "<oneé> |",
		"status", "<oneé> ok  |",
		"status 2", "<> absent  |",
		"status 3", "<> absent  |",
		"status 5", "<> error the source cannot be read | told the source cannot be read",
		"status cut", "<> error the source cannot be read |"]
}

; Identities, ranges and comparisons.
_ReadStep_Bytes() {
	P := ReadStepPiece
	return ["snapshot", " index_high=C0C0C0C index_low=D0D0D0D ok=1 size=90909090A0A0A0A volume=8080808 write_high=7070707 write_low=6060606 held #1 |" . P.Known,
		"snapshot refused", " ok=0 held #1 |",
		"snapshot of nothing", " ok=0 |",
		"written", "707070706060606 | FileOpen(s'C:\a',s'r',s'')" . P.Known . P.Shut,
		"written unknown", "OSError (5) at FSWriteFiletime [C:\a] |" . P.Shut,
		"range", "1+ 0 6E65 | FileOpen(s'C:\a',s'r',s'')" . P.Known . " place1 FileRawRead(p#1,p[2],u2):u" . P.Shut,
		"range blanked", "1+ 3 2061202062 | FileOpen(s'C:\holes',s'r',s'')" . P.Known . " place0 FileRawRead(p#1,p[5],u5):u" . P.Shut . " memchr(p*,i0,q5):?Cdecl Ptr memchr(p*,i0,q4):?Cdecl Ptr memchr(p*,i0,q2):?Cdecl Ptr memchr(p*,i0,q1):?Cdecl Ptr",
		"range whole", "1+ 0 0061000062 | FileOpen(s'C:\holes',s'r',s'')" . P.Known . " place0 FileRawRead(p#1,p[5],u5):u" . P.Shut,
		"range of nothing", "1+ 0  | FileOpen(s'C:\holes',s'r',s'')" . P.Known . " place0" . P.Shut,
		"range short", "0+ | FileOpen(s'C:\a',s'r',s'')" . P.Known . " place4 FileRawRead(p#1,p[2],u2):u" . P.Shut,
		"range unopened", "0 |",
		"range blanked at the end", "1+ 1 6120 | memchr(p*,i0,q2):?Cdecl Ptr",
		"same", "10 | RtlMoveMemory(p*,p*,q2) RtlMoveMemory(p*,p*,q2) RtlCompareMemory(p[2],p[2],q2):q RtlMoveMemory(p*,p*,q2) RtlMoveMemory(p*,p*,q2) RtlCompareMemory(p[2],p[2],q2):q",
		"same nothing", "1 |",
		"link ", "0 | FileExist(s'C:\a')",
		"link L", "1 | FileExist(s'C:\a')",
		"link DL", "1 | FileExist(s'C:\a')",
		"link D", "0 | FileExist(s'C:\a')",
		"temporary of a window", "1 | IsWindow(p*):i",
		"temporary of a live one", "0 | IsWindow(p7):i",
		"temporary past the windows", "0 |"]
}

; Publications on the condition that the source is still the one read.
_ReadStep_Publish() {
	P := ReadStepPiece
	return ["stages", "1-1 1-2",
		"publish", "1 <> |" . P.Published,
		"publish admitted", "1 <> | admitted16" . P.Exact . " GetFileSizeEx(p#4,l&0):i ReadFile(p#4,p*,u5,u&0,p0):i GetFileSizeEx(p#4,l&0):i RtlCompareMemory(p[5],p[6],q5):q CloseHandle(p#4):i" . P.Published,
		"publish new", "1 <> | NtSetInformationFile(p#2,p[16],p[24],u24,u10):u{0 p#1 a 2} FlushFileBuffers(p#2):i CloseHandle(p#2):i" . P.Closed,
		"publish changed", "0 <the source changed since it was read> | told 'the source changed since it was read'",
		"publish over a file", "0 <the source changed since it was read> | told 'the source changed since it was read'",
		"publish refused", "0 <the publication was refused> | told 'the publication was refused'",
		"publish unsettled", "0 <the publication changed the target but durability was not acknowledged> |" . P.Published . " told 'the publication changed the target but durability was not acknowledged'",
		"publish nowhere", "0 <the publication target cannot be captured> | told 'the publication target cannot be captured'",
		"publish alone", "1 |",
		"publish stage", "0 <the publication was refused> | told 'the publication was refused'",
		"publish on nothing 1", P.Unfit,
		"publish on nothing 2", P.Unfit,
		"publish on nothing 3", P.Unfit,
		"publish on nothing 4", P.Unfit,
		"publish on nothing 5", P.Unfit,
		"publish on nothing 6", P.Unfit,
		"publish no text", P.Unfit,
		"publish no path", P.Unfit,
		"publish without admission", "publication admission required |",
		"control", " | NtCreateFile(p&0,u0xC0110000,p[48],p[16],p0,u128,u0,u2,u0x200062,p0,u0):u{p#1 a.tmp 10/10 size30 flags40 p0} WriteFile(p#2,p*,u1,u&0,p0):i FlushFileBuffers(p#2):i NtSetInformationFile(p#2,p[16],p[24],u24,u10):u{1 p#1 a 2} FlushFileBuffers(p#2):i CloseHandle(p#2):i" . P.Closed,
		"control refused", "Error Diagnostic control publication failed: owned text stage flush was not acknowledged |",
		"control staged", " | staged WriteFile(p#2,p*,u1,u&0,p0):i FlushFileBuffers(p#2):i NtSetInformationFile(p#2,p[16],p[24],u24,u10):u{1 p#1 a 2} FlushFileBuffers(p#2):i CloseHandle(p#2):i" . P.Closed,
		"ports", "admitted_remover=0 delete=FSDelete exact_remover=0 owner=owner publisher=FSWriteIfUnchangedAdmitted reader=FSReadWithStatus remover=0 writer=FSWriteIfUnchanged",
		"adapter", "append=FSAppend delete=FSDelete exists=FSExists read=FSRead write=FSWrite"]
}

; Configuration entries when one of their functions was replaced, before or during the admission.
_ReadStep_Span() {
	P := ReadStepPiece
	return ["span acknowledge", "1 |",
		"span admitted acknowledge", "1 | admitted16",
		"span not admitted acknowledge", "0 |",
		"span no admission acknowledge", "0 |",
		"span replaced acknowledge1", "0 |",
		"span replaced late acknowledge1", "0 |",
		"span rename", "1 | NtSetInformationFile(p1,p[16],p[24],u24,u10):u{1 p2 n 2}",
		"span admitted rename", "1 | admitted16 NtSetInformationFile(p1,p[16],p[24],u24,u10):u{1 p2 n 2}",
		"span not admitted rename", "0 |",
		"span no admission rename", "0 |",
		"span replaced rename1", "0 |",
		"span replaced late rename1", "0 |",
		"span replaced rename2", "0 |",
		"span replaced late rename2", "0 |",
		"span replace", "1,5 | SetLastError(u0) MoveFileExW(s'C:\a',s'C:\b',u9):i",
		"span admitted replace", "1,5 | admitted16 SetLastError(u0) MoveFileExW(s'C:\a',s'C:\b',u9):i",
		"span not admitted replace", "0,0 |",
		"span no admission replace", "0,0 |",
		"span replaced replace1", "0,0 |",
		"span replaced late replace1", "0,0 |",
		"span replaced replace2", "0,0 |",
		"span replaced late replace2", "0,0 |",
		"span create", "1 | MoveFileExW(s'C:\a',s'C:\b',u8):i",
		"span admitted create", "1 | admitted16 MoveFileExW(s'C:\a',s'C:\b',u8):i",
		"span not admitted create", "0 |",
		"span no admission create", "0 |",
		"span replaced create1", "0 |",
		"span replaced late create1", "0 |",
		"span replaced create2", "0 |",
		"span replaced late create2", "0 |",
		"span delete", "1 | DeleteFileW(s'C:\a'):i",
		"span admitted delete", "1 | admitted16 DeleteFileW(s'C:\a'):i",
		"span not admitted delete", "0 |",
		"span no admission delete", "0 |",
		"span replaced delete1", "0 |",
		"span replaced late delete1", "0 |",
		"span replaced delete2", "0 |",
		"span replaced late delete2", "0 |",
		"span replaced delete3", "0 |",
		"span replaced late delete3", "0 |",
		"span replaced delete4", "0 |",
		"span replaced late delete4", "0 |",
		"span replaced delete5", "0 |",
		"span replaced late delete5", "0 |",
		"span replaced read1", "0 0 |",
		"span replaced late read1", "0 0 |" . P.Exact . P.Closed,
		"span replaced read2", "0 0 |",
		"span replaced late read2", "0 0 |" . P.Exact . P.Closed,
		"span replaced read3", "0 0 |",
		"span replaced late read3", "0 0 |" . P.Exact . P.Closed,
		"span replaced read4", "0 0 |",
		"span replaced late read4", "0 0 |" . P.Exact . P.Closed,
		"span replaced read5", "0 0 |",
		"span replaced late read5", "0 0 busy on nothing |" . P.Exact . P.Closed . " replaced",
		"critical", "0"]
}

_ReadStep_All() {
	Expected := _ReadStep_Texts()
	Expected.Push(_ReadStep_Exact()*)
	Expected.Push(_ReadStep_Config()*)
	Expected.Push(_ReadStep_Bytes()*)
	Expected.Push(_ReadStep_Publish()*)
	Expected.Push(_ReadStep_Span()*)
	AssertChildReport(Expected, TestReportOfChild("fixtures\core\fs\file_reads_body.ahk"))
}
Test("file reads: every refused call and unmet condition is answered and closed (file-reads-steps)", _ReadStep_All)
