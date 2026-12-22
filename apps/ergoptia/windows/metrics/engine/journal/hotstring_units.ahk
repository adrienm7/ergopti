; metrics/engine/journal/hotstring_units.ahk

; ==============================================================================
; MODULE: Hotstring Count Unit Receipts
; DESCRIPTION: Preserve declared Windows accounting through redaction and mixed-device replay.
; A vault seals the trigger, and SQL cannot measure what it cannot read: the
; reader opens each sealed trigger once and keeps its two lengths, never its text.
; ==============================================================================

#Requires AutoHotkey v2.0

class KLHotstringUnitError extends Error {
}

class KLHotstringUnits {
	static Prefix := "hotstring_count_unit:"
	static WindowsUnit := "utf16"

	; DeviceId is the producer's raw identity, which the catalogue slot quotes.
	static DeclarationSql(DeviceId) {
		return KeystatsQuery("meta.seed", Map("key", this.Prefix . DeviceId, "value", this.WindowsUnit))
	}

	static Read(Db) {
		Units := Map()
		Units.CaseSense := "On"
		for Row in SQLite_Query(Db, "SELECT key,value FROM meta WHERE substr(key,1,"
			. StrLen(this.Prefix) . ")=" . SQLite_Q(this.Prefix) . ";") {
			Device := SubStr(Row["key"], StrLen(this.Prefix) + 1)
			if Device = "" || Row["value"] !== this.WindowsUnit
				throw KLHotstringUnitError("Unsupported hotstring count unit declaration.")
			Units[Device] := Row["value"]
		}
		return Units
	}

	static InputSql(Column, DeviceColumn) {
		Text := "COALESCE(" . Column . ",'')"
		Bytes := "CAST(" . Text . " AS BLOB)"
		Remaining := Bytes
		; Valid UTF-8 has one F0..F4 leading byte per supplementary scalar.
		; Removing those bytes adds exactly the extra UTF-16 code units.
		for Leader in ["F0", "F1", "F2", "F3", "F4"]
			Remaining := "REPLACE(" . Remaining . ",x'" . Leader . "',x'')"
		Utf16 := "LENGTH(" . Text . ")+LENGTH(" . Bytes . ")-LENGTH(CAST(" . Remaining . " AS BLOB))"
		return "CASE WHEN EXISTS(SELECT 1 FROM meta AS units WHERE units.key="
			. SQLite_Q(this.Prefix) . "||" . DeviceColumn . " AND units.value="
			. SQLite_Q(this.WindowsUnit) . ") THEN " . Utf16 . " ELSE LENGTH(" . Text . ") END"
	}
}

; The condition that a stored trigger is a vault envelope.
_KLR_SealedTriggerSql() {
	Prefix := KL_VAULT_MARKER . ":"
	return "substr(h.trigger,1," . StrLen(Prefix) . ")=" . SQLite_Q(Prefix)
}

; Measures the sealed triggers of a scope that were not measured yet. One that
; cannot be opened here counts zero: its saving is stored in clear and stays right.
; @returns {Boolean} False when the image refused the measures.
_KLR_MeasureSealedTriggers(Db, Scope) {
	static BATCH_ROWS := 500
	Pending := "SELECT h.device_id,h.id,h.trigger FROM events_hotstring AS h WHERE h.kind='fired' AND "
		. _KLR_SealedTriggerSql() . Scope . " AND NOT EXISTS(SELECT 1 FROM klr_reader_hotstring_units AS u "
		. "WHERE u.device_id=h.device_id AND u.event_id=h.id) LIMIT " . BATCH_ROWS . ";"
	if !SQLite_Exec(Db, "CREATE TABLE IF NOT EXISTS klr_reader_hotstring_units(device_id TEXT NOT NULL,"
			. "event_id INTEGER NOT NULL,scalars INTEGER NOT NULL,utf16 INTEGER NOT NULL,"
			. "PRIMARY KEY(device_id,event_id)) WITHOUT ROWID;")
		return false
	loop {
		Sql := "", Rows := SQLite_Query(Db, Pending)
		for Row in Rows {
			Trigger := KL_Enc_Decrypt(Row["trigger"])
			; A UTF-16 pair is one scalar
			RegExReplace(Trigger, "[\x{10000}-\x{10FFFF}]", , &Pairs)
			Sql .= "INSERT INTO klr_reader_hotstring_units VALUES(" . SQLite_Q(Row["device_id"]) . "," . Row["id"] . ","
				. (StrLen(Trigger) - Pairs) . "," . StrLen(Trigger) . ");"
		}
		if Rows.Length && !SQLite_Exec(Db, Sql)
			return false
	} until Rows.Length < BATCH_ROWS
	return true
}

KLR_RebuildHotstringCounts(Db, Dates := 0, Device := unset) {
	Scope := _KLR_DateScope(Dates, "h.date")
	if IsSet(Device)
		Scope .= " AND h.device_id=" . SQLite_Q(Device)
	if !_KLR_MeasureSealedTriggers(Db, Scope)
		return false
	Measured := "(SELECT CASE WHEN EXISTS(SELECT 1 FROM meta AS units WHERE units.key="
		. SQLite_Q(KLHotstringUnits.Prefix) . "||h.device_id AND units.value=" . SQLite_Q(KLHotstringUnits.WindowsUnit)
		. ") THEN u.utf16 ELSE u.scalars END FROM klr_reader_hotstring_units AS u "
		. "WHERE u.device_id=h.device_id AND u.event_id=h.id)"
	Input := "CASE WHEN " . _KLR_SealedTriggerSql() . " THEN " . Measured . " ELSE "
		. KLHotstringUnits.InputSql("h.trigger", "h.device_id") . " END"
	return KLR_ExecAggregateStep(Db, "hotstring-fired",
		"INSERT INTO agg_app_day(device_id,date,app,hs_chars,hs_triggers,hs_input_chars) "
		. "SELECT h.device_id,h.date,h.app,SUM(COALESCE(h.net_saved_chars,0)+(" . Input . ")),"
		. "COUNT(*),SUM(" . Input . ") FROM events_hotstring AS h WHERE h.kind='fired'"
		. Scope . " GROUP BY h.device_id,h.date,h.app ON CONFLICT(device_id,date,app) DO UPDATE SET "
		. "hs_chars=excluded.hs_chars,hs_triggers=excluded.hs_triggers,hs_input_chars=excluded.hs_input_chars;")
}

; A first declaration changes the interpretation of older rows from this device.
; Recount only SQL-owned expansion fields, leaving historical walker state alone.
KLR_ApplyIncrementalWithCountUnits(Db, Tails, LogPath) {
	try {
		Before := KLHotstringUnits.Read(Db)
		Result := KLR_ApplyIncremental(Db, Tails, LogPath)
		if !Result.Get("ok", false)
			return Result
		After := KLHotstringUnits.Read(Db)
		for Device, Unit in Before
			if !After.Has(Device) || After[Device] != Unit
				throw KLHotstringUnitError("Hotstring count unit declaration changed after consumption.")
		for Device in After
			if !Before.Has(Device) && !KLR_RebuildHotstringCounts(Db, 0, Device)
				throw Error("Historical hotstring unit recount failed.")
		return Result
	} catch Error as Failure {
		try LoggerError("KLReader", "Hotstring count unit replay failed: {1}", Failure.Message)
		; Query/recount failures do not prove the source bytes are invalid.
		return Map("ok", false, "incomplete", false, "retry", !(Failure is KLHotstringUnitError))
	}
}
