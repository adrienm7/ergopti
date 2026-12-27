; tests/unit/metrics/engine/reader/test_zone_offsets.ahk

; ==============================================================================
; MODULE: Time Zone Offset Tests
; DESCRIPTION:
; The offset stored with each row, in a zone with a summer time whatever the zone
; of the machine running the test, and the timestamps and values the codec reads.
; ==============================================================================

#Requires AutoHotkey v2.0

; A zone one hour east of UTC, two from the last Sunday of March to that of October.
; Windows looks its name up in the registry and refuses a zone without one.
_KZO_Zone() {
	Zone := Buffer(432, 0)
	StrPut("Romance Standard Time", Zone.Ptr + 172, 128, "UTF-16")
	NumPut("Int", -60, Zone, 0)
	; The standard time starts in month 10, last Sunday, at 3
	NumPut("UShort", 10, Zone, 70), NumPut("UShort", 5, Zone, 74), NumPut("UShort", 3, Zone, 76)
	NumPut("UShort", 3, Zone, 154), NumPut("UShort", 5, Zone, 158), NumPut("UShort", 2, Zone, 160)
	NumPut("Int", -60, Zone, 168), NumPut("UChar", 1, Zone, 428)
	return Zone
}

_KZO_Offsets() {
	Zone := _KZO_Zone()
	for Row in [["20260115120000", 60], ["20260715120000", 120], ["20260329005959", 60], ["20260329010000", 120],
		["20261025005959", 120], ["20261025010000", 60], ["20251231233000", 60]]
		AssertEqual(Row[2], KL_UtcOffsetAt(Row[1], Zone), Row[1])
	for Row in [["2026-01-15 12:00:00.123", "2026-01-15 11:00:00.123", 60], ["2026-07-15 01:30:05", "2026-07-14 23:30:05", 120],
		["2026-01-01 00:10:00.5", "2025-12-31 23:10:00.5", 60], ["2026-07-15T12:00:00", "2026-07-15 10:00:00", 120]] {
		Instant := KL_TimestampFromLocal(Row[1], Zone)
		AssertEqual(Row[2] . " " . Row[3], Instant["ts"] . " " . Instant["utc_offset_min"], Row[1])
	}
	Here := KL_TimestampFromLocal("2026-01-15 12:00:00")
	AssertEqual("2026-01-15 12:00:00", KL_TimestampShift(Here["ts"], Here["utc_offset_min"]), "without a zone, this computer's")
	AssertEqual(KL_UtcOffsetAt(A_NowUTC), KL_CurrentUtcOffset())
	Said := ""
	try KL_TimestampFromLocal("yesterday")
	catch ValueError as Err
		Said := Err.Message
	AssertEqual("not a metrics timestamp: yesterday", Said)
}
Test("Row offset: each instant keeps the offset of its own season (zone-offsets)", _KZO_Offsets)

_KZO_Fields() {
	Fields := KL_TimestampFields("2026-01-02 03:04:05.678")
	Text := ""
	for Name in ["year", "month", "day", "hour", "min", "sec", "fraction"]
		Text .= Fields[Name] . (Fields[Name] is Integer ? "i " : "s ")
	AssertEqual("2026i 1i 2i 3i 4i 5i .678s ", Text)
	AssertEqual("", KL_TimestampFields("2026-01-02T03:04:05")["fraction"])
	for Bad in ["", 5, "2026-1-02 03:04:05", "x2026-01-02 03:04:05", "2026-01-02_03:04:05", "2026-01-02 03:04"]
		AssertEqual(0, KL_TimestampFields(Bad), "no timestamp " . A_Index)
	AssertEqual("2026-01-02 02:04:05.678", KL_TimestampShift("2026-01-02 03:04:05.678", -60))
	AssertEqual("", KL_TimestampShift("yesterday", 5))
	AssertEqual("2026-01-02 03:04:05", KL_RowLocalTimestamp("2026-01-02 03:04:05", ""))
	AssertEqual("2026-01-02 03:04:05", KL_RowLocalTimestamp("2026-01-02 03:04:05", "", false, 60))
	Said := ""
	try KL_RowLocalTimestamp("2026-01-02 03:04:05", "", true)
	catch TypeError as Err
		Said := Err.Message
	AssertEqual("a row's offset must be whole minutes, got ", Said, "a row that held UTC needs an offset")
}
Test("Row offset: a timestamp is read whole or not at all (zone-offsets)", _KZO_Fields)

_KZO_Codec() {
	AssertEqual('{"a":[1,"x\\y",{}],"b":null,"c":1.5,"d":1}', KL_JsonEncode(Map("a", [1, "x\y", Map()], "b", {}, "c", 1.5, "d", true)))
	AssertEqual("[]", KL_JsonEncode([]))
	AssertEqual("1, 2, 3", KL_JoinArray([1, 2, 3], ", "))
	AssertEqual("", KL_JoinArray([], ","))
	Read := KL_JsonDecode('{"a":null,"b":[null,{"c":null}],"d":2,"e":"t"}')
	AssertTrue(Read["a"] == "" && Read["b"][1] == "" && Read["b"][2]["c"] == "", "a null is an empty text, at any depth")
	AssertEqual("2 t 2", Read["d"] . " " . Read["e"] . " " . Read["b"].Length)
	AssertEqual("", KL_JsonDecode("null"))
	for Bad in ["", "{", "text"] {
		Read := KL_JsonDecode(Bad)
		AssertTrue(Read is Map && Read.Count == 0, "unreadable " . A_Index)
	}
}
Test("Row codec: a value is written on one line and read back (zone-offsets)", _KZO_Codec)
