; metrics/engine/view/hotstring_usage.ahk

; ==============================================================================
; MODULE: Hotstring Usage Counter
; DESCRIPTION: Adds up the hotstrings a range of the store recorded, by trigger and
; family, for the typing dashboard's ranking. Twin of the shared
; metrics/engine/view/hotstring_usage.lua; both replay
; _shared/tests/corpus/metrics/hotstring_usage_vectors.json.
; The store seals each trigger under its own random IV, so every row is opened,
; counted and forgotten here. The sums are the only place the triggers are in
; clear: the detached worker that counts seals them again under an open vault
; before it stages them, and the driver opens those few to hand them to the page.
; Without a vault the store itself holds them in clear.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include ../privacy/hotstring_family.ahk

class KLHotstringUsage {
	; @param Decrypt {Func} (stored, quiet) -> plain, "" for a value it cannot open.
	__New(Decrypt) {
		if !HasMethod(Decrypt, "Call")
			throw TypeError("KLHotstringUsage: Decrypt must be callable.")
		this.Decrypt := Decrypt
		this.Sums := Map()
		this.Unreadable := 0
	}

	; Counts one fired hotstring.
	; @param Stored {String} The stored trigger.
	; @param Group {String} The stored family (h_type).
	; @param Saved {Integer} net_saved_chars, "" when absent.
	Add(Stored, Group, Saved) {
		if Stored = ""
			return
		Trigger := this.Decrypt.Call(Stored, true)
		if Trigger = "" {
			this.Unreadable += 1
			return
		}
		; A private expansion is stored with its characters masked: it names nothing.
		if StrReplace(Trigger, PI_MASK_FALLBACK_CHAR) = ""
			return
		Family := KL_HotstringFamily(Group)
		; Not Chr(0): a map key ends at it
		Key := Family . Chr(1) . Trigger
		if !this.Sums.Has(Key)
			this.Sums[Key] := Map("trigger", Trigger, "family", Family, "uses", 0, "saved_chars", 0)
		Sum := this.Sums[Key]
		Sum["uses"] += 1
		if IsNumber(Saved)
			Sum["saved_chars"] += Integer(Saved)
	}

	; @returns {Map} { rows: Array of { trigger, family, uses, saved_chars }, unreadable },
	;   ordered by family then trigger, as the map's own key order.
	Result() {
		Rows := []
		for , Sum in this.Sums
			Rows.Push(Sum)
		return Map("rows", Rows, "unreadable", this.Unreadable)
	}
}

; Counts the hotstrings that fired in a range and seals the result for the stage.
; @param db Open SQLite handle.
; @param StartDate {String} Inclusive first day, or "".
; @param EndDate {String} Inclusive last day, or "".
; @param Apps {Array} The selected applications.
; @returns {String} The JSON KLR_OpenHotstringUsage reads.
KLR_BuildHotstringUsageJson(db, StartDate, EndDate, Apps) {
	Where := KLR_BuildNgramFilter(StartDate, EndDate, Apps)
	PageRows := TimingsGet("keystats", "hotstring_usage_page_rows")
	Counter := KLHotstringUsage(KL_Enc_Decrypt)
	After := 0
	loop {
		Rows := SQLite_Query(db, KeystatsQuery("hotstring.fired", Map("where", Where,
			"conjunction", Where = "" ? " WHERE " : " AND ", "after", After, "page_rows", PageRows)))
		for Row in Rows {
			Counter.Add(Row["trigger"], Row["h_type"], Row["net_saved_chars"])
			After := Row["position"]
		}
	} until Rows.Length < PageRows
	Usage := Counter.Result()
	Usage["locked"] := KL_VAULT_State == "locked" ? 1 : 0
	if KL_VAULT_State == "unlocked" {
		for Row in Usage["rows"] {
			Row["trigger"] := KL_Vault_SealText(Row["trigger"], &Reason)
			if Row["trigger"] = ""
				throw Error("A counted hotstring could not be sealed (" . Reason . ").")
		}
	}
	return KL_JsonEncode(Usage)
}

; Opens a staged usage for the page.
; @param Json {String} What KLR_BuildHotstringUsageJson returned.
; @returns {String} The JSON of { rows, unreadable, locked }, triggers in clear.
KLR_OpenHotstringUsage(Json) {
	Usage := KL_JsonDecode(Json)
	Rows := []
	for Row in Usage["rows"] {
		Row["trigger"] := KL_Enc_Decrypt(Row["trigger"])
		if Row["trigger"] = ""
			Usage["unreadable"] += Row["uses"]
		else
			Rows.Push(Row)
	}
	Usage["rows"] := Rows
	return KL_JsonEncode(Usage)
}
