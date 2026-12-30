; tests/unit/core/fs/refusals/test_file_guards_steps.ahk

; ==============================================================================
; MODULE: File Guards
; DESCRIPTION:
; Every entry of the file adapter with a path that names nothing, then at the gate
; every write passes first, and the held calls one by one, over a stand-in of
; Windows (file_guards_body.ahk). A line is the answer, the handles left open and
; the calls after the faulty one.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\support\core\report_child.ahk

; Texts several lines share.
class FileGuardsPiece {
	static OwnFolder := " CreateFileW(s'C:\',u0x100022,u3,p0,u3,u0x2000000,p0):p"
	static Folder := "u0x1000A7,u3,p0,u3,u0x2000000,p0):p"
	static Stage := "u0xC0110000,p[48],p[16],p0,u128,u0,u2,u0x200062,p0,u0):u{p#1 "
	static Rename := " NtSetInformationFile(p#2,p[16],p[24],u24,u10):u{1 p#1 b 2} FlushFileBuffers(p#2):i CloseHandle(p#2):i CloseHandle(p#1):i"
	static Exact := ",u0x80000000,u1,p0,u3,u128,p0):p GetFileSizeEx(p#1,l&0):i ReadFile(p#1,p*,u3,u&0,p0):i GetFileSizeEx(p#1,l&0):i RtlCompareMemory(p[3],p[4],q3):q CloseHandle(p#1):i"
	static Parent := "text publication requires an existing parent and target leaf"
	static Suffix := "inadmissible text publication path or stage suffix"
	static Same := " RtlCompareMemory(p[3],p[3],q3):q"
	static Block := "p[65536],u0x10000,u&0,i0,i0,p&"
	static Pathless := " requires a non-empty path without NUL. |"
}

; No call for a path that names nothing.
_FileGuards_Paths1() {
	P := FileGuardsPiece
	return ["append without a path", "0 |",
		"append with a number", "0 |",
		"bytes without a path", "ValueError A byte write" . P.Pathless,
		"bytes with a number", "ValueError A byte write" . P.Pathless,
		"copy new without a path", "0 |",
		"copy new with a number", "0 |",
		"copy over without a path", "'0 'inadmissible path' none' |",
		"copy over with a number", "'0 'inadmissible path' none' |",
		"create without a path", "0 |",
		"create with a number", "0 |",
		"create new without a path", "0 |",
		"create new with a number", "0 |",
		"delete without a path", "0 |",
		"delete with a number", "0 |",
		"delete checked without a path", "0 |",
		"delete checked with a number", "0 |",
		"delete strict without a path", "ValueError A strict delete" . P.Pathless,
		"delete strict with a number", "ValueError A strict delete" . P.Pathless,
		"durable without a path", "0 |",
		"durable with a number", "0 |",
		"folder without a path", "ValueError A directory creation" . P.Pathless,
		"folder with a number", "ValueError A directory creation" . P.Pathless,
		"folder alone without a path", "ValueError Exclusive directory creation" . P.Pathless,
		"folder alone with a number", "ValueError Exclusive directory creation" . P.Pathless,
		"guard without a path", "ValueError An exclusive guard" . P.Pathless,
		"guard with a number", "ValueError An exclusive guard" . P.Pathless,
		"move new without a path", "0 |",
		"move new with a number", "0 |",
		"move over without a path", "0 |",
		"move over with a number", "0 |",
		"move to without a path", "0 |",
		"move to with a number", "0 |",
		"open to write without a path", "'' |",
		"open to write with a number", "'' |",
		"replace without a path", "'0 '" . P.Suffix . "' 00' |",
		"replace with a number", "'0 '" . P.Suffix . "' 00' |",
		"write without a path", "0 |",
		"write with a number", "0 |",
		"copy from without a path", "0 |",
		"copy from with a number", "0 |",
		"copy over from without a path", "0 |",
		"copy over from with a number", "0 |",
		"copy over to without a path", "0 |",
		"copy over to with a number", "0 |",
		"exists without a path", "0 |",
		"exists with a number", "0 |",
		"exists strict without a path", "ValueError A strict existence probe" . P.Pathless,
		"exists strict with a number", "ValueError A strict existence probe" . P.Pathless,
		"link without a path", "0 |",
		"link with a number", "0 |",
		"move from without a path", "0 |",
		"move from with a number", "0 |",
		"move new from without a path", "0 |",
		"move new from with a number", "0 |",
		"move over from without a path", "0 |",
		"move over from with a number", "0 |",
		"open without a path", "ValueError A strict open" . P.Pathless,
		"open with a number", "ValueError A strict open" . P.Pathless,
		"open encoded without a path", "ValueError A strict open" . P.Pathless,
		"open encoded with a number", "ValueError A strict open" . P.Pathless,
		"open to read without a path", "'' |",
		"open to read with a number", "'' |",
		"range without a path", "{ok=0} |",
		"range with a number", "{ok=0} |",
		"read without a path", "0 |",
		"read with a number", "0 |",
		"read bounded without a path", "0 |",
		"read bounded with a number", "0 |",
		"read bytes without a path", "ValueError A strict byte read" . P.Pathless,
		"read bytes with a number", "ValueError A strict byte read" . P.Pathless]
}

; No call for a path that names nothing.
_FileGuards_Paths2() {
	P := FileGuardsPiece
	return ["read configuration without a path", "0 |",
		"read configuration with a number", "0 |",
		"read exact without a path", "0 |",
		"read exact with a number", "0 |",
		"read strict without a path", "ValueError A strict read" . P.Pathless,
		"read strict with a number", "ValueError A strict read" . P.Pathless,
		"read with status without a path", "{content='',detail='the source cannot be read',status='error'} |",
		"read with status with a number", "{content='',detail='the source cannot be read',status='error'} |",
		"same as without a path", "0 |",
		"same as with a number", "0 |",
		"same with without a path", "0 |",
		"same with with a number", "0 |",
		"size without a path", "-1 |",
		"size with a number", "-1 |"]
}

; Each write asks the gate first.
_FileGuards_Gate() {
	P := FileGuardsPiece
	return ["append", "1 | gate(C:\b) FileOpen(s'C:\b',s'a',s'UTF-8-RAW') WriteFile(p#1,p[2],u1,u&0,p0):i FileClose(p#1)",
		"append, the gate closed", "Error closed to C:\b |",
		"bytes", "'' | gate(C:\b) FileOpen(s'C:\b',s'w',s'') FileRawWrite(p#1,p[1],u1):u FileClose(p#1)",
		"bytes, the gate closed", "Error closed to C:\b |",
		"copy new", "1 | gate(C:\b) CopyFileW(s'C:\a',s'C:\b',i1):i FileRead(s'C:\a',s'RAW') FileRead(s'C:\b',s'RAW')" . P.Same,
		"copy new, the gate closed", "Error closed to C:\b |",
		"copy over", "'1 '' none' | gate(C:\b\sub/x) CreateFileW(s'C:\b'," . P.Folder . " NtCreateFile(p&0,u0x1000A7,p[48],p[16],p0,u16,u3,u3,u0x200021,p0,u0):u{p#1 sub 6/6 size30 flags40 p0} GetFileInformationByHandleEx(p#2,i0,p[40],u40):i CreateFileW(s'C:\a',u0x80000000,u1,p0,u3,u0,p0):p GetFileInformationByHandleEx(p#3,i0,p[40],u40):i NtCreateFile(p&0,u0xC0110000,p[48],p[16],p0,u128,u0,u2,u0x200062,p0,u0):u{p#2 x.ergopti-restore.tmp 42/42 size30 flags40 p0} SetFilePointerEx(p#3,l0,p0,u0):i BackupRead(p#3," . P.Block . "0):i BackupWrite(p#4,p[65536],u3,u&0,i0,i0,p&0):i BackupRead(p#3," . P.Block . "reading#3):i BackupRead(p#3,p0,u0,u&0,i1,i0,p&reading#3):i BackupWrite(p#4,p0,u0,u&0,i1,i0,p&writing#4):i SetFilePointerEx(p#3,l0,p0,u0):i SetFilePointerEx(p#4,l0,p0,u0):i BackupRead(p#3,p*,u0x10000,u&0,i0,i0,p&0):i BackupRead(p#4,p*,u0x10000,u&0,i0,i0,p&0):i RtlCompareMemory(p[65536],p[65536],q3):q BackupRead(p#3,p*,u0x10000,u&0,i0,i0,p&reading#3):i BackupRead(p#4,p*,u0x10000,u&0,i0,i0,p&reading#4):i BackupRead(p#3,p0,u0,u&0,i1,i0,p&reading#3):i BackupRead(p#4,p0,u0,u&0,i1,i0,p&reading#4):i SetFileInformationByHandle(p#4,i0,p[40],u40):i{0 0 12884901891 0 80/0} FlushFileBuffers(p#4):i NtSetInformationFile(p#4,p[16],p[24],u24,u10):u{1 p#2 x 2} FlushFileBuffers(p#4):i CloseHandle(p#4):i CloseHandle(p#3):i CloseHandle(p#2):i CloseHandle(p#1):i",
		"copy over, the gate closed", "Error closed to C:\b\sub/x |",
		"create", "1 | gate(C:\b) CreateFileW(s'C:\b',u0x40000000,u0,p0,u1,u0x80000080,p0):p WriteFile(p#1,p*,u1,u&0,p0):i FlushFileBuffers(p#1):i CloseHandle(p#1):i",
		"create, the gate closed", "Error closed to C:\b |",
		"create new", "1 | gate(C:\b) CreateFileW(s'C:\b',u0x40000000,u0,p0,u1,u0x80000080,p0):p WriteFile(p#1,p*,u1,u&0,p0):i FlushFileBuffers(p#1):i CloseHandle(p#1):i",
		"create new, the gate closed", "Error closed to C:\b |",
		"delete", "1 | FileExist(s'C:\b') gate(C:\b) DeleteFileW(s'C:\b'):i",
		"delete, the gate closed", "Error closed to C:\b | FileExist(s'C:\b')",
		"delete checked", "1 | gate(C:\b) CreateFileW(s'C:\b',u0x80000000,u1,p0,u3,u0x200000,p0):p GetFileInformationByHandle(p#1,p[52]):i GetFileInformationByHandle(p#1,p*):i CloseHandle(p#1) CreateFileW(s'C:\b',u0x80010000,u0,p0,u3,u0x200000,p0):p GetFileInformationByHandle(p#2,p*):i SetFileInformationByHandle(p#2,i4,p[1],u1):i{delete 1} CloseHandle(p#2)",
		"delete checked, the gate closed", "Error closed to C:\b |",
		"delete strict", "1 | FileExist(s'C:\b') gate(C:\b) DeleteFileW(s'C:\b'):i",
		"delete strict, the gate closed", "Error closed to C:\b | FileExist(s'C:\b')",
		"durable", "1 | gate(C:\b) FileOpen(s'C:\b',s'w',s'UTF-8-RAW') WriteFile(p#1,p[2],u1,u&0,p0):i FlushFileBuffers(p#1):i FileClose(p#1)",
		"durable, the gate closed", "Error closed to C:\b |",
		"folder", "0 | DirExist(s'C:\b')",
		"folder, the gate closed", "0 | DirExist(s'C:\b')",
		"folder alone", "1 | gate(C:\b) CreateDirectoryW(w'C:\b',p0):i",
		"folder alone, the gate closed", "Error closed to C:\b |",
		"guard", "20484 held #1 | gate(C:\b) CreateFileW(s'C:\b',u0xC0000000,u0,p0,u4,u0x200080,p0):p GetFileInformationByHandle(p#1,p[52]):i",
		"guard, the gate closed", "Error closed to C:\b |",
		"move new", "1 | gate(C:\b) MoveFileExW(s'C:\a',s'C:\b',u8):i",
		"move new, the gate closed", "Error closed to C:\b |",
		"move over", "1 | gate(C:\b) SetLastError(u0) MoveFileExW(s'C:\a',s'C:\b',u9):i",
		"move over, the gate closed", "Error closed to C:\b |",
		"move to", "1 | gate(C:\b) FileMove(s'C:\a',s'C:\b',i0)",
		"move to, the gate closed", "Error closed to C:\b |",
		"open to write", "FakeFile held #1 | gate(C:\b) FileOpen(s'C:\b',s'w',s'UTF-8-RAW')",
		"open to write, the gate closed", "Error closed to C:\b |",
		"replace", "'1 '' 11' | gate(C:\b)" . P.OwnFolder . " NtCreateFile(p&0," . P.Stage . "b.tmp 10/10 size30 flags40 p0} WriteFile(p#2,p*,u1,u&0,p0):i FlushFileBuffers(p#2):i" . P.Rename,
		"replace, the gate closed", "Error closed to C:\b |",
		"write", "1 | gate(C:\b) FileOpen(s'C:\b',s'w',s'UTF-8-RAW') WriteFile(p#1,p[2],u1,u&0,p0):i FileClose(p#1)",
		"write, the gate closed", "Error closed to C:\b |"]
}

; What an odd answer or an odd name does.
_FileGuards_Answers1() {
	P := FileGuardsPiece
	return ["copy from", "1 | gate(C:\b) CopyFileW(s'C:\b',s'C:\b',i1):i FileRead(s'C:\b',s'RAW') FileRead(s'C:\b',s'RAW')" . P.Same,
		"copy from, the gate closed", "Error closed to C:\b |",
		"copy over from", "1 | gate(C:\\x) CreateFileW(s'C:\'," . P.Folder . " CreateFileW(s'C:\b',u0x80000000,u1,p0,u3,u0,p0):p GetFileInformationByHandleEx(p#2,i0,p[40],u40):i NtCreateFile(p&0," . P.Stage . "x.ergopti-restore.tmp 42/42 size30 flags40 p0} SetFilePointerEx(p#2,l0,p0,u0):i BackupRead(p#2," . P.Block . "0):i BackupWrite(p#3,p[65536],u3,u&0,i0,i0,p&0):i BackupRead(p#2," . P.Block . "reading#2):i BackupRead(p#2,p0,u0,u&0,i1,i0,p&reading#2):i BackupWrite(p#3,p0,u0,u&0,i1,i0,p&writing#3):i SetFilePointerEx(p#2,l0,p0,u0):i SetFilePointerEx(p#3,l0,p0,u0):i BackupRead(p#2,p*,u0x10000,u&0,i0,i0,p&0):i BackupRead(p#3,p*,u0x10000,u&0,i0,i0,p&0):i RtlCompareMemory(p[65536],p[65536],q3):q BackupRead(p#2,p*,u0x10000,u&0,i0,i0,p&reading#2):i BackupRead(p#3,p*,u0x10000,u&0,i0,i0,p&reading#3):i BackupRead(p#2,p0,u0,u&0,i1,i0,p&reading#2):i BackupRead(p#3,p0,u0,u&0,i1,i0,p&reading#3):i SetFileInformationByHandle(p#3,i0,p[40],u40):i{0 0 12884901891 0 80/0} FlushFileBuffers(p#3):i NtSetInformationFile(p#3,p[16],p[24],u24,u10):u{1 p#1 x 2} FlushFileBuffers(p#3):i CloseHandle(p#3):i CloseHandle(p#2):i CloseHandle(p#1):i",
		"copy over from, the gate closed", "Error closed to C:\\x |",
		"copy over to", "0 | gate(C:\\C:\b)",
		"copy over to, the gate closed", "Error closed to C:\\C:\b |",
		"exists", "1 | FileExist(s'C:\b')",
		"exists, the gate closed", "1 | FileExist(s'C:\b')",
		"exists strict", "1 | GetFileAttributesW(s'C:\b'):u",
		"exists strict, the gate closed", "1 | GetFileAttributesW(s'C:\b'):u",
		"link", "0 | FileExist(s'C:\b')",
		"link, the gate closed", "0 | FileExist(s'C:\b')",
		"move from", "1 | gate(C:\b) FileMove(s'C:\b',s'C:\b',i0)",
		"move from, the gate closed", "Error closed to C:\b |",
		"move new from", "1 | gate(C:\b) MoveFileExW(s'C:\b',s'C:\b',u8):i",
		"move new from, the gate closed", "Error closed to C:\b |",
		"move over from", "1 | gate(C:\b) SetLastError(u0) MoveFileExW(s'C:\b',s'C:\b',u9):i",
		"move over from, the gate closed", "Error closed to C:\b |",
		"open", "FakeFile held #1 | FileOpen(s'C:\b',s'r',s'')",
		"open, the gate closed", "FakeFile held #1 | FileOpen(s'C:\b',s'r',s'')",
		"open encoded", "FakeFile held #1 | FileOpen(s'C:\b',s'r',s'UTF-16')",
		"open encoded, the gate closed", "FakeFile held #1 | FileOpen(s'C:\b',s'r',s'UTF-16')",
		"open to read", "FakeFile held #1 | FileOpen(s'C:\b',s'r',s'UTF-8-RAW')",
		"open to read, the gate closed", "FakeFile held #1 | FileOpen(s'C:\b',s'r',s'UTF-8-RAW')",
		"range", "{buffer=Buffer,nul_bytes=0,ok=1,snapshot=Map} | FileOpen(s'C:\b',s'r',s'') GetFileInformationByHandle(p#1,p*):i place0 FileRawRead(p#1,p[1],u1):u FileClose(p#1)",
		"range, the gate closed", "{buffer=Buffer,nul_bytes=0,ok=1,snapshot=Map} | FileOpen(s'C:\b',s'r',s'') GetFileInformationByHandle(p#1,p*):i place0 FileRawRead(p#1,p[1],u1):u FileClose(p#1)",
		"read", "'one' | FileOpen(s'C:\b',s'r',s'UTF-8-RAW') FileText(p#1,s''):s FileClose(p#1)",
		"read, the gate closed", "'one' | FileOpen(s'C:\b',s'r',s'UTF-8-RAW') FileText(p#1,s''):s FileClose(p#1)",
		"read bounded", "'one' | FileOpen(s'C:\b',s'r',s'UTF-8-RAW') FileText(p#1,s10):s FileClose(p#1)",
		"read bounded, the gate closed", "'one' | FileOpen(s'C:\b',s'r',s'UTF-8-RAW') FileText(p#1,s10):s FileClose(p#1)",
		"read bytes", "Buffer | FileRead(s'C:\b',s'RAW')",
		"read bytes, the gate closed", "Buffer | FileRead(s'C:\b',s'RAW')",
		"read configuration", "'one' | CreateFileW(s'C:\b'" . P.Exact,
		"read configuration, the gate closed", "'one' | CreateFileW(s'C:\b'" . P.Exact,
		"read exact", "'one' | CreateFileW(s'C:\b'" . P.Exact,
		"read exact, the gate closed", "'one' | CreateFileW(s'C:\b'" . P.Exact,
		"read strict", "'one' | FileRead(s'C:\b',s'UTF-8')",
		"read strict, the gate closed", "'one' | FileRead(s'C:\b',s'UTF-8')",
		"read with status", "{content='one',detail='',status='ok'} | CreateFileW(s'C:\b'" . P.Exact,
		"read with status, the gate closed", "{content='one',detail='',status='ok'} | CreateFileW(s'C:\b'" . P.Exact,
		"same as", "1 | FileRead(s'C:\b',s'RAW') FileRead(s'C:\b',s'RAW')" . P.Same,
		"same as, the gate closed", "1 | FileRead(s'C:\b',s'RAW') FileRead(s'C:\b',s'RAW')" . P.Same,
		"same with", "1 | FileRead(s'C:\a',s'RAW') FileRead(s'C:\b',s'RAW')" . P.Same,
		"same with, the gate closed", "1 | FileRead(s'C:\a',s'RAW') FileRead(s'C:\b',s'RAW')" . P.Same,
		"size", "12 | FileGetSize(s'C:\b')",
		"size, the gate closed", "12 | FileGetSize(s'C:\b')",
		"size unknown", "-1 |",
		"exists not", "0 | FileExist(s'C:\a')",
		"same bytes", "'1011' | FileRead(s'C:\a',s'RAW') FileRead(s'C:\b',s'RAW')" . P.Same . " FileRead(s'C:\a',s'RAW') FileRead(s'C:\c',s'RAW')" . P.Same . " FileRead(s'C:\a',s'RAW') FileRead(s'C:\b',s'RAW')" . P.Same . " RtlMoveMemory(p*,p*,q3) FileRead(s'C:\c',s'RAW')" . P.Same,
		"same bytes unread", "0 |",
		"copy refused", "0 |",
		"copy of another text", "0 | CopyFileW(s'C:\a',s'C:\c',i1):i FileRead(s'C:\a',s'RAW') FileRead(s'C:\c',s'RAW')" . P.Same,
		"folder there", "0 | DirExist(s'C:\b')",
		"folder missing", "1 | DirCreate(s'C:\b')",
		"exists as a text", "0 |",
		"folder missing at the gate", "1 | gate(C:\b) DirCreate(s'C:\b')",
		"replace C:\", "'0 '" . P.Parent . "' 00' |",
		"replace x.txt", "'0 '" . P.Parent . "' 00' |",
		"replace C:\..", "'0 '" . P.Parent . "' 00' |",
		"replace C:\.", "'0 '" . P.Parent . "' 00' |",
		"replace C:\x:y", "'0 '" . P.Parent . "' 00' |",
		"replace with a stage 1", "'0 '" . P.Suffix . "' 00' |",
		"replace with a stage 2", "'0 '" . P.Suffix . "' 00' |",
		"replace with a stage 3", "'0 '" . P.Suffix . "' 00' |",
		"replace with a stage 4", "'0 '" . P.Suffix . "' 00' |",
		"copy over a//b", "'0 'invalid relative path' none' |",
		"copy over a/./b", "'0 'invalid relative path' none' |",
		"copy over ../b", "'0 'invalid relative path' none' |",
		"copy over a/x:y", "'0 'invalid relative path' none' |",
		"copy over a\b", "'1 '' none' | CreateFileW(s'C:\r'," . P.Folder . " NtCreateFile(p&0,u0x1000A7,p[48],p[16],p0,u16,u3,u3,u0x200021,p0,u0):u{p#1 a 2/2 size30 flags40 p0} GetFileInformationByHandleEx(p#2,i0,p[40],u40):i CreateFileW(s'C:\a',u0x80000000,u1,p0,u3,u0,p0):p GetFileInformationByHandleEx(p#3,i0,p[40],u40):i NtCreateFile(p&0,u0xC0110000,p[48],p[16],p0,u128,u0,u2,u0x200062,p0,u0):u{p#2 b.ergopti-restore.tmp 42/42 size30 flags40 p0} SetFilePointerEx(p#3,l0,p0,u0):i BackupRead(p#3," . P.Block . "0):i BackupWrite(p#4,p[65536],u3,u&0,i0,i0,p&0):i BackupRead(p#3," . P.Block . "reading#3):i BackupRead(p#3,p0,u0,u&0,i1,i0,p&reading#3):i BackupWrite(p#4,p0,u0,u&0,i1,i0,p&writing#4):i SetFilePointerEx(p#3,l0,p0,u0):i SetFilePointerEx(p#4,l0,p0,u0):i BackupRead(p#3,p*,u0x10000,u&0,i0,i0,p&0):i BackupRead(p#4,p*,u0x10000,u&0,i0,i0,p&0):i RtlCompareMemory(p[65536],p[65536],q3):q BackupRead(p#3,p*,u0x10000,u&0,i0,i0,p&reading#3):i BackupRead(p#4,p*,u0x10000,u&0,i0,i0,p&reading#4):i BackupRead(p#3,p0,u0,u&0,i1,i0,p&reading#3):i BackupRead(p#4,p0,u0,u&0,i1,i0,p&reading#4):i SetFileInformationByHandle(p#4,i0,p[40],u40):i{0 0 12884901891 0 80/0} FlushFileBuffers(p#4):i NtSetInformationFile(p#4,p[16],p[24],u24,u10):u{1 p#2 b 2} FlushFileBuffers(p#4):i CloseHandle(p#4):i CloseHandle(p#3):i CloseHandle(p#2):i CloseHandle(p#1):i"]
}

; What an odd answer or an odd name does.
_FileGuards_Answers2() {
	P := FileGuardsPiece
	return ["replace flushed by nobody", "'0 'owned text flush adapter is not callable' 00' |",
		"replace checked by nobody", "'0 'owned text publication preflight is not callable' 00' |" . P.OwnFolder . " NtCreateFile(p&0," . P.Stage . "b.t 6/6 size30 flags40 p0} WriteFile(p#2,p*,u1,u&0,p0):i FlushFileBuffers(p#2):i SetFileInformationByHandle(p#2,i0,p[40],u40):i{0 0 0 0 80/0} SetFileInformationByHandle(p#2,i4,p[4],u1):i{delete 1} CloseHandle(p#2):i CloseHandle(p#1):i",
		"replace admitted by nobody", "'0 'owned text publication final admission refused' 00' |" . P.OwnFolder . " NtCreateFile(p&0," . P.Stage . "b.t 6/6 size30 flags40 p0} WriteFile(p#2,p*,u1,u&0,p0):i FlushFileBuffers(p#2):i SetFileInformationByHandle(p#2,i0,p[40],u40):i{0 0 0 0 80/0} SetFileInformationByHandle(p#2,i4,p[4],u1):i{delete 1} CloseHandle(p#2):i CloseHandle(p#1):i",
		"replace strictly", "'' |" . P.OwnFolder . " NtCreateFile(p&0," . P.Stage . "b.tmp 10/10 size30 flags40 p0} WriteFile(p#2,p*,u1,u&0,p0):i FlushFileBuffers(p#2):i" . P.Rename,
		"replace strictly refused", "Error Diagnostic control publication failed: (5) |",
		"delete with a receipt of nothing", "0 |",
		"delete with an error as a text", "0 |",
		"delete with deleted", "1 |",
		"delete with deleted 2", "0 |",
		"delete with deleted as a text", "0 |",
		"delete with denied", "0 |",
		"delete with gone", "1 |",
		"delete with its folder gone", "1 |",
		"delete with no receipt", "0 |",
		"delete raising", "0 |",
		"admission of 0", "0 |",
		"admission of 1", "1 |",
		"admission of 2", "0 |",
		"admission of true as a text", "0 |",
		"admission raising", "0 |",
		"admission of a text", "0 |",
		"admission of 1 itself", "0 |",
		"no admission", "1 |",
		"acknowledge", "1 |",
		"acknowledge by a yes", "1 | asked!",
		"acknowledge by a no", "0 |",
		"delete admitted", "1 | DeleteFileW(s'C:\a'):i",
		"delete admitted by a yes", "1 | asked! DeleteFileW(s'C:\a'):i",
		"delete admitted by a no", "0 |",
		"move new admitted", "1 | MoveFileExW(s'C:\a',s'C:\b',u8):i",
		"move new admitted by a yes", "1 | asked! MoveFileExW(s'C:\a',s'C:\b',u8):i",
		"move new admitted by a no", "0 |",
		"move over admitted", "1 | SetLastError(u0) MoveFileExW(s'C:\a',s'C:\b',u9):i",
		"move over admitted by a yes", "1 | asked! SetLastError(u0) MoveFileExW(s'C:\a',s'C:\b',u9):i",
		"move over admitted by a no", "0 |",
		"rename admitted", "1 held #1 #2 | NtSetInformationFile(p#1,p[16],p[24],u24,u10):u{1 p#2 n 2}",
		"rename admitted by a yes", "1 held #1 #2 | asked! NtSetInformationFile(p#1,p[16],p[24],u24,u10):u{1 p#2 n 2}",
		"rename admitted by a no", "0 held #1 #2 |",
		"exact text of -1 byte(s)", "0 held #1 | GetFileSizeEx(p#1,l&0):i",
		"exact text of 2147483648 byte(s)", "0 held #1 | GetFileSizeEx(p#1,l&0):i",
		"exact text of 0 byte(s)", "'' held #1 | GetFileSizeEx(p#1,l&0):i GetFileSizeEx(p#1,l&0):i",
		"exact text within one byte", "0 | CreateFileW(s'C:\a',u0x80000000,u1,p0,u3,u128,p0):p GetFileSizeEx(p#1,l&0):i CloseHandle(p#1):i",
		"exact text within nothing", "0 |",
		"exact text within a text", "0 |",
		"range of nothing", "{buffer=Buffer,nul_bytes=0,ok=1,snapshot=Map} | FileOpen(s'C:\a',s'r',s'') GetFileInformationByHandle(p#1,p*):i place0 FileClose(p#1)",
		"snapshot raising", "{ok=0} held #1 |",
		"snapshot of nothing", "{ok=0} |",
		"flush of nothing", "0 |",
		"flush raising", "0 |",
		"owner of a.txt.12-3.tmp", "1 | IsWindow(p12):i",
		"owner of b.txt.12-3.tmp", "0 |",
		"owner of A.txt.12-3.tmp", "0 |",
		"owner of a.txt.0-3.tmp", "0 |",
		"owner of a.txt.12-3.tmp2", "0 |",
		"owner of no target", "0 |",
		"move over, error kept", "0 |",
		"move over, error of Windows", "5 |",
		"move over, raising", "'00' |",
		"ports", "{admitted_remover=0,delete=Func,exact_remover=0,owner=Map,publisher=Func,reader=Func,remover=0,writer=Func} |",
		"read configuration of a file that does not open", "'0' |",
		"read exact of a file that does not open", "'0' |",
		"move from, raising", "0 |",
		"exists strict of nothing", "0 | GetFileAttributesW(s'C:\a'):u",
		"same bytes of another length", "0 | FileRead(s'C:\a',s'RAW') FileRead(s'C:\d',s'RAW')",
		"replace with its own stage", "'1 '' 11' |" . P.OwnFolder . " stage(b.t,0) WriteFile(p#2,p*,u1,u&0,p0):i FlushFileBuffers(p#2):i" . P.Rename,
		"replace that writes too much later", "'0 'owned text stage write (Win32 5): (5) |" . P.OwnFolder . " NtCreateFile(p&0," . P.Stage . "b.t 6/6 size30 flags40 p0} WriteFile(p#2,p*,u5,u&0,p0):i WriteFile(p#2,p*,u2,u&0,p0):i SetFileInformationByHandle(p#2,i0,p[40],u40):i{0 0 0 0 80/0} SetFileInformationByHandle(p#2,i4,p[4],u1):i{delete 1} CloseHandle(p#2):i CloseHandle(p#1):i",
		"exact text that needs 2147483647", "Error closed to a room of 2147483647 held #1 | GetFileSizeEx(p#1,l&0):i",
		"exact text that needs 2147483648", "0 held #1 | GetFileSizeEx(p#1,l&0):i"]
}

; The held calls one by one, with the name their failure carries.
_FileGuards_Held() {
	P := FileGuardsPiece
	return ["root folder", "1 held #1 | CreateFileW(s'C:\r'," . P.Folder,
		"root folder without CreateFileW1", "OSError (5) at anchor folder open |",
		"child folder", "1 held #1 #2 | NtCreateFile(p&0,u0x1000A7,p[48],p[16],p0,u16,u3,u3,u0x200021,p0,u0):u{p#1 sub 6/6 size30 flags40 p0} GetFileInformationByHandleEx(p#2,i0,p[40],u40):i",
		"child folder without NtCreateFile1", "Error relative open of a held folder refused (NTSTATUS 0xC0000022) held #1 |{p#1 sub 6/6 size30 flags40 p0}",
		"child folder without GetFileInformationByHandleEx1", "OSError (5) at folder identity held #1 | CloseHandle(p#2):i",
		"held source", "1 held #1 | CreateFileW(s'C:\a',u0x80000000,u1,p0,u3,u0,p0):p",
		"held source without CreateFileW1", "OSError (5) at source open |",
		"child folder that is a link", "Error a folder of the path is a link held #1 | NtCreateFile(p&0,u0x1000A7,p[48],p[16],p0,u16,u3,u3,u0x200021,p0,u0):u{p#1 sub 6/6 size30 flags40 p0} GetFileInformationByHandleEx(p#2,i0,p[40],u40):i CloseHandle(p#2):i",
		"child folder that is read-only", "1 held #1 #2 | NtCreateFile(p&0,u0x1000A7,p[48],p[16],p0,u16,u3,u3,u0x200021,p0,u0):u{p#1 sub 6/6 size30 flags40 p0} GetFileInformationByHandleEx(p#2,i0,p[40],u40):i",
		"metadata", "40 held #1 | GetFileInformationByHandleEx(p#1,i0,p[40],u40):i",
		"metadata without GetFileInformationByHandleEx1", "OSError (5) at file metadata read held #1 |",
		"rewind", "'' held #1 | SetFilePointerEx(p#1,l0,p0,u0):i",
		"rewind without SetFilePointerEx1", "OSError (5) at rewind held #1 |",
		"metadata carried", "'' held #1 | SetFileInformationByHandle(p#1,i0,p[40],u40):i{0 0 0 0 80/0}",
		"metadata carried without SetFileInformationByHandle1", "OSError (5) at stage metadata held #1 |{0 0 0 0 80/0}",
		"streams copied", "'' held #1 #2 | SetFilePointerEx(p#1,l0,p0,u0):i BackupRead(p#1," . P.Block . "0):i BackupWrite(p#2,p[65536],u3,u&0,i0,i0,p&0):i BackupRead(p#1," . P.Block . "reading#1):i BackupRead(p#1,p0,u0,u&0,i1,i0,p&reading#1):i BackupWrite(p#2,p0,u0,u&0,i1,i0,p&writing#2):i",
		"streams copied without BackupRead1", "OSError (5) at stream read held #1 #2 | BackupRead(p#1,p0,u0,u&0,i1,i0,p&reading#1):i",
		"streams copied without BackupWrite1", "OSError (5) at stream write held #1 #2 | BackupRead(p#1,p0,u0,u&0,i1,i0,p&reading#1):i BackupWrite(p#2,p0,u0,u&0,i1,i0,p&writing#2):i",
		"streams compared", "'' held #1 #2 | SetFilePointerEx(p#1,l0,p0,u0):i SetFilePointerEx(p#2,l0,p0,u0):i BackupRead(p#1,p*,u0x10000,u&0,i0,i0,p&0):i BackupRead(p#2,p*,u0x10000,u&0,i0,i0,p&0):i RtlCompareMemory(p[65536],p[65536],q3):q BackupRead(p#1,p*,u0x10000,u&0,i0,i0,p&reading#1):i BackupRead(p#2,p*,u0x10000,u&0,i0,i0,p&reading#2):i BackupRead(p#1,p0,u0,u&0,i1,i0,p&reading#1):i BackupRead(p#2,p0,u0,u&0,i1,i0,p&reading#2):i",
		"streams compared without BackupRead1", "OSError (5) at stream read back held #1 #2 | BackupRead(p#1,p0,u0,u&0,i1,i0,p&reading#1):i",
		"streams compared without BackupRead2", "OSError (5) at stream read back held #1 #2 | BackupRead(p#1,p0,u0,u&0,i1,i0,p&reading#1):i BackupRead(p#2,p0,u0,u&0,i1,i0,p&reading#2):i",
		"status 7FFFFFFF of an opening", "0 | NtCreateFile(p&0,u0x100000,p[48],p[16],p0,u0,u0,u0,u0x200020,p0,u0):u",
		"status 7FFFFFFF of a rename", "'' held #1 | NtSetInformationFile(p#1,p[16],p[24],u24,u10):u",
		"status 80000000 of an opening", "Error relative open of a held folder refused (NTSTATUS 0x80000000) | NtCreateFile(p&0,u0x100000,p[48],p[16],p0,u0,u0,u0,u0x200020,p0,u0):u",
		"status 80000000 of a rename", "Error rename refused (NTSTATUS 0x80000000) held #1 | NtSetInformationFile(p#1,p[16],p[24],u24,u10):u",
		"status C0000022 of an opening", "Error relative open of a held folder refused (NTSTATUS 0xC0000022) | NtCreateFile(p&0,u0x100000,p[48],p[16],p0,u0,u0,u0,u0x200020,p0,u0):u",
		"status C0000022 of a rename", "Error rename refused (NTSTATUS 0xC0000022) held #1 | NtSetInformationFile(p#1,p[16],p[24],u24,u10):u",
		"discard", "'' held #1 | SetFileInformationByHandle(p#1,i0,p[40],u40):i{0 0 0 0 80/0} SetFileInformationByHandle(p#1,i4,p[4],u1):i{delete 1}",
		"discard refused", "'; the stage stayed on disk (error 5)' held #1 |{0 0 0 0 80/0}",
		"discard refused at the end", "'; the stage stayed on disk (error 5)' held #1 |{delete 1}",
		"bytes of two letters", "3 | RtlMoveMemory(p*,p*,q3)",
		"write of one letter nobody counted", "0 | FileOpen(s'C:\b',s'w',s'UTF-8-RAW') my write FileClose(p#1) my delete",
		"write, its own delete", "0 | FileOpen(s'C:\b',s'w',s'UTF-8-RAW') my write FileClose(p#1) my delete",
		"durable, its own delete", "0 | FileOpen(s'C:\b',s'w',s'UTF-8-RAW') my write FileClose(p#1) my delete",
		"streams compared out of step", "'' held #1 #2 | SetFilePointerEx(p#1,l0,p0,u0):i SetFilePointerEx(p#2,l0,p0,u0):i BackupRead(p#1,p*,u4,u&0,i0,i0,p&0):i BackupRead(p#2,p*,u4,u&0,i0,i0,p&0):i RtlCompareMemory(p[4],p[4],q3):q RtlMoveMemory(p[4],p*,q1) BackupRead(p#1,p*,u3,u&0,i0,i0,p&reading#1):i BackupRead(p#2,p*,u4,u&0,i0,i0,p&reading#2):i RtlCompareMemory(p[4],p[4],q3):q RtlMoveMemory(p[4],p*,q1) BackupRead(p#1,p*,u3,u&0,i0,i0,p&reading#1):i BackupRead(p#2,p*,u4,u&0,i0,i0,p&reading#2):i RtlCompareMemory(p[4],p[4],q3):q RtlMoveMemory(p[4],p*,q1) BackupRead(p#1,p*,u3,u&0,i0,i0,p&reading#1):i BackupRead(p#2,p*,u4,u&0,i0,i0,p&reading#2):i RtlCompareMemory(p[4],p[4],q1):q BackupRead(p#1,p*,u4,u&0,i0,i0,p&reading#1):i BackupRead(p#2,p*,u4,u&0,i0,i0,p&reading#2):i BackupRead(p#1,p0,u0,u&0,i1,i0,p&reading#1):i BackupRead(p#2,p0,u0,u&0,i1,i0,p&reading#2):i"]
}

_FileGuards_All() {
	Expected := _FileGuards_Paths1()
	Expected.Push(_FileGuards_Paths2()*)
	Expected.Push(_FileGuards_Gate()*)
	Expected.Push(_FileGuards_Answers1()*)
	Expected.Push(_FileGuards_Answers2()*)
	Expected.Push(_FileGuards_Held()*)
	AssertChildReport(Expected, TestReportOfChild("fixtures\core\fs\file_guards_body.ahk"))
}
Test("file guards: a path that names nothing and a closed gate both stop before Windows is called (file-guards-steps)", _FileGuards_All)
