; tests/fixtures/core/stand_ins/fake_windows.ahk

; ==============================================================================
; MODULE: Fake Windows For The File Adapter
; DESCRIPTION:
; Stands in for the native calls of the file system adapter, in a process of its
; own. Every call is written down with the kind and the value of each argument;
; any of them can be refused or made to raise. Included by the bodies beside it.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include references.ahk

class FakeWindows {
	; What is refused, what raises (call name and rank), and the answers that differ from the usual ones.
	static Refused := Map(), Raised := Map(), Answers := Map()
	static Trace := "", Mark := 0, Faults := "", Counts := Map(), Order := [], Handles := Map(), Memory := Map(), Bytes := Map(), Places := Map()
	; Handles start where no other number of these calls is.
	static NextHandle := 0x5000
	; The functions asked by their address, by the address given for them.
	static Addresses := Map()
	; What the files hold when they are opened by their path: a text of one byte a character, or bytes.
	static Files := Map()

	static Reset(Refused := "", Raised := "", Answers := 0) {
		this.Refused := Map(), this.Raised := Map(), this.Answers := IsObject(Answers) ? Answers : Map()
		for Name in StrSplit(Refused, " ")
			this.Refused[Name] := true
		for Name in StrSplit(Raised, " ")
			this.Raised[Name] := true
		this.Trace := "", this.Mark := 0, this.Faults := "", this.Counts := Map(), this.Order := []
		this.Handles := Map(), this.Memory := Map(), this.Bytes := Map(), this.Places := Map(), this.NextHandle := 0x5000
	}
	static Say(Text) => this.Trace .= Text
	static Fault(Text) => this.Faults .= " " . Text
	static Give() {
		this.NextHandle += 4, this.Handles[this.NextHandle] := "#" . (this.NextHandle - 0x5000) // 4
		this.Bytes[this.NextHandle] := [], this.Places[this.NextHandle] := 0
		return this.NextHandle
	}
	static Opened(Path) {
		Handle := this.Give(), Held := this.Files.Get(Path, "")
		for Part in Held is Array ? Held : StrSplit(Held)
			this.Bytes[Handle].Push(Held is Array ? Part : Ord(Part))
		return Handle
	}
	static Take(Handle) {
		if !this.Handles.Has(Handle)
			return this.Fault("closed " . Handle . " which nobody holds")
		this.Handles.Delete(Handle)
	}
	; Memory the caller has to give back.
	static Lend(Name, Size := 64) {
		Room := Buffer(Size, 0), this.Memory[Room.Ptr] := {name: Name, room: Room}
		return Room.Ptr
	}
	static Free(Pointer) {
		if !this.Memory.Has(Pointer)
			return this.Fault("freed what was not lent")
		this.Memory.Delete(Pointer)
	}
	; Windows gives no memory below: a smaller number is one of these stand-ins'.
	static LowestAddress := 0x10000
	; One argument: the first letter of its type, then what it is worth reading of its value.
	static Show(Type, Value) {
		static Letters := Map("Ptr", "p", "UInt", "u", "Int", "i", "Int64", "l", "UPtr", "q", "Str", "s", "WStr", "w", "AStr", "a",
			"Ptr*", "p&", "UInt*", "u&", "Int64*", "l&", "UShort*", "h&")
		Letter := Letters.Get(Type, "?" . Type)
		if Value is VarRef
			return Letter . (this.Memory.Has(%Value%) ? this.Memory[%Value%].name : %Value%)
		if Value is Buffer
			return Letter . "[" . Value.Size . "]"
		if Value is String
			return Letter . "'" . Value . "'"
		if this.Handles.Has(Value)
			return Letter . this.Handles[Value]
		if this.Memory.Has(Value)
			return Letter . this.Memory[Value].name
		if Letter == "p" && Value >= this.LowestAddress
			return "p*"
		return Letter . (Value > 255 ? Format("0x{:X}", Value) : Value)
	}
	static Call(Target, Parts) {
		Name := RegExReplace(this.Addresses.Get(Target, Target), "^.*\\"), Items := [], Shown := ""
		if Name == "GetCurrentProcessId"
			return ProcessExist()
		loop Parts.Length // 2
			Items.Push(Parts[A_Index * 2]), Shown .= (A_Index == 1 ? "" : ",") . this.Show(Parts[A_Index * 2 - 1], Parts[A_Index * 2])
		Result := Mod(Parts.Length, 2) ? ":" . this.Show(Parts[Parts.Length], "") : ""
		this.Counts[Name] := this.Counts.Get(Name, 0) + 1
		Step := Name . this.Counts[Name], this.Order.Push(Step)
		this.Say(" " . Name . "(" . Shown . ")" . StrReplace(Result, "''"))
		if this.Refused.Has(Step) || this.Raised.Has(Step)
			this.Mark := this.Mark ? this.Mark : StrLen(this.Trace) + 1
		if this.Raised.Has(Step)
			throw Error("raised by " . Step)
		Refused := this.Refused.Has(Step)
		Answer := FakeWindowsCalls.%Name%(Items, Refused)
		A_LastError := this.Answers.Get("error " . Step, this.Answers.Get("error", 5))
		return Answer
	}
}

DllCall(Target, Parts*) => (DllCallRefuseUnsetReferences(Parts), FakeWindows.Call(Target, Parts))

; The answer of each call, by its name.
class FakeWindowsCalls {
	static GetModuleHandle(Items, Refused) => 0x44
	static GetProcAddress(Items, Refused) {
		Address := 0x9000 + 16 * FakeWindows.Addresses.Count, FakeWindows.Addresses[Address] := Items[2]
		return Address
	}
	static SetLastError(Items, Refused) => A_LastError := Items[1]
	static CreateFileW(Items, Refused) {
		if Refused
			return -1
		return FakeWindows.Opened(Items[1])
	}
	static CloseHandle(Items, Refused) => Refused ? 0 : (FakeWindows.Take(Items[1]), 1)
	static FlushFileBuffers(Items, Refused) => !Refused
	static LocalFree(Items, Refused) => (FakeWindows.Free(Items[1]), 0)
	static DeleteFileW(Items, Refused) => !Refused
	static NtCreateFile(Items, Refused) {
		Object := Items[3], Unicode := NumGet(Object, 16, "Ptr"), Length := NumGet(Unicode, 0, "UShort"), Handle := Items[1]
		FakeWindows.Say("{" . FakeWindows.Show("Ptr", NumGet(Object, 8, "Ptr")) . " " . StrGet(NumGet(Unicode, 8, "Ptr"), Length // 2, "UTF-16")
			. " " . Length . "/" . NumGet(Unicode, 2, "UShort") . Format(" size{:X} flags{:X} ", NumGet(Object, 0, "UInt"), NumGet(Object, 24, "UInt"))
			. FakeWindows.Show("Ptr", NumGet(Object, 32, "Ptr")) . "}")
		if NumGet(Object, 4, "UInt") || NumGet(Object, 40, "Int64")
			FakeWindows.Fault("the object attributes hold more than was asked")
		if Refused
			return 0xC0000022
		%Handle% := FakeWindows.Give()
		return 0
	}
	; FILE_RENAME_INFORMATION: the replace flag, the folder at 8, the bytes of the name at 16, the name at 20.
	static NtSetInformationFile(Items, Refused) {
		Info := Items[3], Length := NumGet(Info, 16, "UInt")
		FakeWindows.Say("{" . NumGet(Info, 0, "Int64") . " " . FakeWindows.Show("Ptr", NumGet(Info, 8, "Ptr")) . " " . StrGet(Info.Ptr + 20, Length // 2, "UTF-16")
			. " " . Length . "}")
		return Refused ? 0xC0000022 : 0
	}
	static WriteFile(Items, Refused) {
		Written := Items[4], Limit := FakeWindows.Answers.Get("write limit", Items[3]), Count := Min(Items[3], Limit)
		loop Refused ? 0 : Count
			FakeWindows.Bytes[Items[1]].Push(NumGet(Items[2], A_Index - 1, "UChar"))
		%Written% := Count + FakeWindows.Answers.Get("write excess", 0)
		return !Refused
	}
	static SetFileInformationByHandle(Items, Refused) {
		if Items[2] == 4
			FakeWindows.Say("{delete " . NumGet(Items[3], 0, "UChar") . "}")
		else {
			FakeWindows.Say("{")
			loop 4
				FakeWindows.Say(NumGet(Items[3], 8 * (A_Index - 1), "Int64") . " ")
			FakeWindows.Say(Format("{:X}/{:X}", NumGet(Items[3], 32, "UInt"), NumGet(Items[3], 36, "UInt")) . "}")
		}
		return !Refused
	}
	static GetFileInformationByHandleEx(Items, Refused) {
		loop 4
			NumPut("Int64", 0x100000001 * A_Index, Items[3], 8 * (A_Index - 1))
		NumPut("UInt", FakeWindows.Answers.Get("attributes" . FakeWindows.Handles[Items[1]], 0x10), "UInt", 0x7F000000, Items[3], 32)
		return !Refused
	}
	static SetFilePointerEx(Items, Refused) => (FakeWindows.Places[Items[1]] := Items[2], !Refused)
	; A backup context is memory; the call that aborts gives it back.
	static BackupRead(Items, Refused) {
		Got := Items[4], Context := Items[7], Kept := FakeWindows.Bytes[Items[1]], Place := FakeWindows.Places[Items[1]]
		if Items[5]
			return FakeWindowsCalls.EndBackup(Context)
		if !%Context%
			%Context% := FakeWindows.Lend("reading" . FakeWindows.Handles[Items[1]])
		Count := Min(Items[3], Kept.Length - Place, FakeWindows.Answers.Get("read limit" . FakeWindows.Handles[Items[1]], Items[3]))
		loop Count
			NumPut("UChar", Kept[Place + A_Index], Items[2], A_Index - 1)
		FakeWindows.Places[Items[1]] := Place + Count, %Got% := Count
		return !Refused
	}
	static BackupWrite(Items, Refused) {
		Put := Items[4], Context := Items[7]
		if Items[5]
			return FakeWindowsCalls.EndBackup(Context)
		if !%Context%
			%Context% := FakeWindows.Lend("writing" . FakeWindows.Handles[Items[1]])
		loop Refused ? 0 : Items[3]
			FakeWindows.Bytes[Items[1]].Push(NumGet(Items[2], A_Index - 1, "UChar") ^ FakeWindows.Answers.Get("altered", 0))
		loop FakeWindows.Answers.Get("grown", 0) == FakeWindows.Counts["BackupWrite"]
			FakeWindows.Bytes[Items[1]].Push(0)
		%Put% := Items[3] - FakeWindows.Answers.Get("short", 0)
		return !Refused
	}
	static EndBackup(Context) => (FakeWindows.Free(%Context%), 1)
	static RtlCompareMemory(Items, Refused) {
		loop Items[3]
			if NumGet(Items[1], A_Index - 1, "UChar") != NumGet(Items[2], A_Index - 1, "UChar")
				return A_Index - 1
		return Items[3]
	}
	static RtlMoveMemory(Items, Refused) {
		loop Items[3]
			NumPut("UChar", NumGet(Items[2], A_Index - 1, "UChar"), Items[1], A_Index - 1)
	}
}

; Adds the calls a body answers itself.
FakeWindowsLearn(Calls) {
	for Name in Calls.OwnProps()
		if Name != "Prototype" && Name != "__Init"
			FakeWindowsCalls.DefineProp(Name, Calls.GetOwnPropDesc(Name))
}

; The bytes a handle got, as text.
FakeWindowsHeld(Rank) {
	Text := ""
	for Byte in FakeWindows.Bytes.Get(0x5000 + 4 * Rank, [])
		Text .= Byte > 31 && Byte < 127 ? Chr(Byte) : Format("\{:02X}", Byte)
	return Text
}

; Writes one line: the answer, what stays held, what Windows would complain about and the calls,
; or only those that follow the first refused one, or that start at the first one named by From.
FakeWindowsTell(Label, Work, From := "") {
	try Answer := Work.Call()
	catch as Err
		Answer := Type(Err) . " " . Err.Message . (Err is OSError ? " at " . Err.What . (Err.Extra == "" ? "" : " [" . Err.Extra . "]") : "")
	Held := ""
	for , Name in FakeWindows.Handles
		Held .= " " . Name
	for , Lent in FakeWindows.Memory
		Held .= " " . Lent.name
	; The words Windows gives with an error number depend on its language.
	Answer := RegExReplace(Answer, "\(5\)[^;>]*?(?=; |> | at |$)", "(5)")
	if From != "" && !(FakeWindows.Mark := RegExMatch(FakeWindows.Trace, " (" . From . ")"))
		FakeWindows.Mark := StrLen(FakeWindows.Trace) + 1
	FileAppend(Label . ": " . Answer . (Held == "" ? "" : " held" . Held) . (FakeWindows.Faults == "" ? "" : " fault" . FakeWindows.Faults)
		. " |" . SubStr(FakeWindows.Trace, Max(FakeWindows.Mark, 1)) . "`n", A_Args[1], "UTF-8-RAW")
}

; Tells the whole work, then the same work with each of its calls refused, then raising.
; Except is the pattern of the calls whose refusal changes nothing worth telling.
FakeWindowsTellEach(Label, Work, Answers := 0, Except := "^$") {
	FakeWindows.Reset(, , Answers), FakeWindowsTell(Label, Work)
	Steps := FakeWindows.Order
	for Kind in ["refused", "raised"]
		for Step in Steps {
			if Step ~= Except
				continue
			FakeWindows.Reset(Kind == "refused" ? Step : "", Kind == "raised" ? Step : "", Answers)
			FakeWindowsTell(Label . " " . Kind . " " . Step, Work)
		}
}
OnError((Err, *) => (FileAppend("failed: " . Err.Message . " " . Err.What . " " . Err.Line . "`n", A_Args[1], "UTF-8-RAW"), ExitApp(1)))
