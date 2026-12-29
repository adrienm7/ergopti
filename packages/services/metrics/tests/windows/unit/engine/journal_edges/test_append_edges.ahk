; tests/unit/metrics/engine/journal_edges/test_append_edges.ahk

; ==============================================================================
; MODULE: Ledger Append Edge Tests
; DESCRIPTION:
; The refusals of an append to data.sql, the receipt it leaves, the repair of a cut
; it could not make, and the admission of a ledger at startup.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/journal_home.ahk
#Include %A_ScriptDir%/support/metrics/refusal.ahk

_KAE_Size(Path) => FileGetSize(Path)

_KAE_Cut(Home) {
	Path := Home.Root . "\cut.txt"
	FileAppend("0123456789", Path, "UTF-8-RAW")
	Accepts := (*) => true
	Fh := FileOpen(Path, "a", "UTF-8-RAW")
	AssertFalse(KL_RollbackDataSqlAppend(Fh, -1, Accepts), "no place before the start of a file")
	AssertFalse(KL_RollbackDataSqlAppend(Fh, "x", Accepts))
	AssertFalse(KL_RollbackDataSqlAppend(0, 4, Accepts))
	AssertEqual(10, _KAE_Size(Path), "a refused cut cuts nothing")
	AssertFalse(KL_RollbackDataSqlAppend(Fh, 6, (*) => false), "a cut that is not on the disk is not made")
	AssertTrue(KL_RollbackDataSqlAppend(Fh, 4), "the disk is asked by default")
	AssertEqual("0123", FileRead(Path, "UTF-8"))
	AssertTrue(_KL_JournalRollbackAppend(Fh, 2))
	AssertFalse(_KL_JournalRollbackAppend(Fh, 1, (*) => false))
	Fh.Close()
	Reader := FileOpen(Path, "r")
	AssertFalse(KL_RollbackDataSqlAppend(Reader, 0, Accepts), "a reader cannot cut")
	Reader.Close()
	AssertEqual("0", FileRead(Path, "UTF-8"))
}
Test("Ledger append: a cut is made whole or refused (ledger-append-edges)", JournalHome_Run.Bind(_KAE_Cut))

_KAE_Receipt(Home) {
	Path := Keystats.data_sql_path
	AssertEqual(0, KL_DataSqlAckReceipt(Path), "nothing is known of a ledger never written")
	AssertTrue(KL_AppendDataSqlDurable(Path, "SELECT 1;"))
	Receipt := KL_DataSqlAckReceipt(StrUpper(Path))
	AssertTrue(_KL_DataSqlReceiptValid(Receipt))
	AssertEqual(FileGetSize(Path), Receipt["end"])
	for Name in ["volume", "index_high", "index_low", "end"] {
		Lacking := Receipt.Clone(), Negative := Receipt.Clone(), Zero := Receipt.Clone(), Spelled := Receipt.Clone()
		Lacking.Delete(Name), Negative[Name] := -1, Zero[Name] := 0, Spelled[Name] := "5"
		AssertFalse(_KL_DataSqlReceiptValid(Lacking), Name)
		AssertFalse(_KL_DataSqlReceiptValid(Negative), Name)
		AssertFalse(_KL_DataSqlReceiptValid(Spelled), Name)
		AssertTrue(_KL_DataSqlReceiptValid(Zero), Name)
	}
	AssertFalse(_KL_DataSqlReceiptValid(0))
	; A writer whose file Windows cannot name leaves no receipt to compare later.
	Nameless := {Handle: 0, Length: 5, Encoding: "UTF-8", Close: (*) => 0}
	Whole := (Handle, Bytes, Count, &Written) => (Written := Count, true)
	AssertTrue(KL_AppendDataSqlDurable(Path, "x", (*) => Nameless, (*) => true, Whole))
	AssertEqual(0, KL_DataSqlAckReceipt(Path))
}
Test("Ledger append: the receipt names the file and its length (ledger-append-edges)",
	JournalHome_Run.Bind(_KAE_Receipt))

_KAE_TailRepair(Home) {
	Path := Keystats.data_sql_path
	KL_AppendDataSqlDurable(Path, "SELECT 1;")
	Receipt := KL_DataSqlAckReceipt(Path), End := Receipt["end"]
	JournalHome_ForgetLines(Home)
	AssertEqual(0, KL_DataSqlRepairTail(Path, Receipt))
	Keystats.data_sql_receipt := Receipt
	AssertTrue(KL_AdmitExistingDataSql())
	AssertEqual(0, Home.Lines.Length, "a whole ledger is admitted without a word")
	FileAppend("torn", Path, "UTF-8-RAW")
	AssertEqual(4, KL_DataSqlRepairTail(Path, Receipt))
	AssertEqual(End, FileGetSize(Path))
	FileAppend("again", Path, "UTF-8-RAW")
	AssertTrue(KL_AdmitExistingDataSql())
	AssertEqual(1, JournalHome_Logged(Home, " 5 byte(s) of an interrupted data.sql append"))
	FileAppend("x", Path, "UTF-8-RAW")
	AssertRefused("Error", "tail repair", () => KL_DataSqlRepairTail(Path, Receipt, (*) => false))
	Writer := FileOpen(Path, "a-w")
	Writer.Close()
	Longer := Receipt.Clone(), Longer["end"] := End + 7
	AssertEqual(0, KL_DataSqlRepairTail(Path, Longer), "a ledger shorter than its receipt is left as it is")
	AssertEqual(1, JournalHome_Logged(Home, " 7 byte(s) shorter"))
	Lock := FileOpen(Path, "r-w")
	try AssertFalse(KL_AdmitExistingDataSql())
	finally Lock.Close()
	AssertEqual(1, JournalHome_Logged(Home, "data.sql is not writable"))
	AssertTrue(KL_AdmitExistingDataSql(), "the refusal left the file free")
}
Test("Ledger append: startup cuts what was never acknowledged (ledger-append-edges)",
	JournalHome_Run.Bind(_KAE_TailRepair))

; A full disk takes a part of a batch and refuses its cut; once there is room again the
; next batch is stored whole, and the driver can close.
_KAE_FullDisk(Home) {
	Path := Keystats.data_sql_path
	KL_AppendDataSqlDurable(Path, "one`n")
	Partial := (Handle, Bytes, Count, &Written) => _FSNativeWrite(Handle, Bytes, 2, &Written)
	loop 3
		AssertRefused("Error", A_Index = 1 ? "rollback failed" : "still pending", () => KL_AppendDataSqlDurable(Path, "two`n", 0, (*) => false, Partial))
	KL_AppendDataSqlDurable(Path, "two`n")
	AssertEqual("one`ntwo`n", FileRead(Path, "UTF-8"))
	AssertTrue(KL_DataSqlShutdownReady())
}
Test("Ledger append: a full disk stops nothing once it has room again (ledger-append-edges)", JournalHome_Run.Bind(_KAE_FullDisk))

; An append whose cut is refused keeps its file until a repair makes it.
_KAE_Debt(Home) {
	Path := Keystats.data_sql_path
	KL_AppendDataSqlDurable(Path, "one")
	Size := FileGetSize(Path)
	Partial := (Handle, Bytes, Count, &Written) => _FSNativeWrite(Handle, Bytes, 2, &Written)
	AssertRefused("Error", "append was incomplete", () => KL_AppendDataSqlDurable(Path, "two", 0, 0, Partial))
	AssertRefused("Error", "stable-storage", () => KL_AppendDataSqlDurable(Path, "two", 0, _KAE_RefuseOnce(), 0))
	AssertEqual(Size, FileGetSize(Path), "both were cut")
	AssertRefused("Error", "rollback failed after: data.sql append was incomplete",
		() => KL_AppendDataSqlDurable(Path, "two", 0, (*) => false, Partial))
	AssertEqual(Size, FileGetSize(Path), "the cut is made, but the disk did not confirm it")
	AssertRefused("Error", "still pending", () => KL_AppendDataSqlDurable(Path, "two", 0, (*) => false, 0))
	AssertFalse(KL_DataSqlAppendActive())
	; A repair in progress is not started a second time by whoever interrupts it.
	Again := unset, Flushes := 0
	Reenter := (*) => (Again := _KL_RepairDataSqlAppend(Path), Flushes += 1, false)
	AssertFalse(_KL_RepairDataSqlAppend(Path, Reenter))
	AssertFalse(Again)
	AssertEqual(1, Flushes)
	AssertTrue(_KL_RepairDataSqlAppend(Path))
	AssertEqual(Size, FileGetSize(Path))
	Lock := FileOpen(Path, "a-rwd")
	Lock.Close()
	AssertTrue(_KL_RepairDataSqlAppend(Path), "nothing left to repair")
	AssertTrue(KL_DataSqlShutdownReady())
	AssertEqual("one", FileRead(Path, "UTF-8"))
}
_KAE_RefuseOnce() {
	Calls := 0
	return (*) => (Calls += 1) > 1
}
Test("Ledger append: a cut that is refused is owed until it is made (ledger-append-edges)",
	JournalHome_Run.Bind(_KAE_Debt))

_KAE_OneAtATime(Home) {
	Path := Keystats.data_sql_path, Said := "", Ready := unset
	Interrupt := (Fh) => (Said := _KAE_Nested(Path), Ready := KL_DataSqlShutdownReady(), FSFlushFileBuffers(Fh))
	AssertTrue(KL_AppendDataSqlDurable(Path, "outer", 0, Interrupt))
	AssertContains(Said, "active owner")
	AssertFalse(Ready, "the exit waits for the append under way")
	AssertEqual("outer", FileRead(Path, "UTF-8"))
	AssertTrue(KL_AppendDataSqlDurable(Path, "next"), "the path is free again")
}
_KAE_Nested(Path) {
	try KL_AppendDataSqlDurable(Path, "inner")
	catch Error as Err
		return Err.Message
	return ""
}
Test("Ledger append: one append at a time writes a ledger (ledger-append-edges)",
	JournalHome_Run.Bind(_KAE_OneAtATime))
