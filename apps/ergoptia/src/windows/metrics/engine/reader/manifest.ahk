; metrics/engine/reader/manifest.ahk

; ==============================================================================
; MODULE: Keystats Reader — Manifest projection
; DESCRIPTION:
; Projects the in-memory SQLite aggregates into the legacy manifest Map shape
; consumed by the metrics_typing and metrics_apps webview frontends. Extracted
; from reader.ahk so the manifest projection can be read and maintained
; independently from the database layer (db.ahk) and the n-gram
; projection (ngrams.ahk).
;
; FEATURES & RATIONALE:
; 1. KLR_ReadManifest: entry-point that fans out to every KLR__Sum* helper,
;    mirroring sqlite_reader.lua read_manifest line-for-line.
; 2. KLR_GetCell: lazily materialises the manifest[date][app] bucket on first
;    access, keyed by the canonical YYYY-MM-DD / app strings.
; 3. KLR_BumpMap: safe numeric accumulator (nil-tolerant) used for all per-key
;    sub-maps (time_buckets, layouts_seen, kc_hold, etc.).
; ==============================================================================

#Include manifest_json.ahk
#Include ../../../_generated/keystats_queries.ahk





; ======================================
; ======================================
; ======= 1/ Manifest projection =======
; ======================================
; ======================================

; Build the legacy `manifest[date][app] = { chars, time, ... }` Map.
; Mirrors sqlite_reader.lua read_manifest line-for-line but in AHK.
KLR_ReadManifest(db, start_date := "", end_date := "", Now := unset) {
		manifest := KLR_ReadManifestBase(db, start_date, end_date)
		if !db
				return manifest
		where := KLR_DateFilter(start_date, end_date)
		KLR__SumHourly(db, manifest, where)
		KLR__SumAppHours(db, manifest, where)
		KLR__SumHourlyMin5(db, manifest, where)
		KLR_AddLiveForegroundTime(manifest, start_date, end_date, Now?)
		return manifest
}

; Ordinary callers retain title Maps; encoded publication supplies native JSON.
; Other non-series field producers are shared by both output representations.
KLR_ReadManifestBase(db, start_date := "", end_date := "", IncludeTitles := true) {
		manifest := Map()
		if !db
				return manifest

		where := KLR_DateFilter(start_date, end_date)
		KLR__SumAppDay(db, manifest, where)
		KLR__SumBuckets(db, manifest, where)
		KLR__SumBurst(db, manifest, where)
		KLR__SumSession(db, manifest, where)
		KLR__SumCharsClass(db, manifest, where)
		KLR__SumErrors(db, manifest, where)
		KLR__SumErgo(db, manifest, where)
		KLR__SumLayouts(db, manifest, where)
		KLR__SumKcHold(db, manifest, where)
		KLR__SumMedia(db, manifest, where)
		if IncludeTitles
				KLR__SumTitles(db, manifest, where)
		KLR__SumSwitchesTo(db, manifest, where)
		KLR__SumSystemDay(db, manifest, where)
		return manifest
}

; Directed application transitions, summed across devices, under the source
; application's cell. Both dashboards read switches_to (switch counts and the
; app pair affinity); an app without any transition keeps the field absent.
KLR__SumSwitchesTo(db, manifest, where) {
		sql := "SELECT date, app_from, app_to, COALESCE(SUM(count), 0) AS count"
				. " FROM agg_app_day_switches_to" . where . " GROUP BY date, app_from, app_to"
		for r in KLR_ProjectionQuery(db, sql, "manifest", "switches_to") {
				a := KLR_GetCell(manifest, r["date"], r["app_from"])
				if !a.Has("switches_to")
						a["switches_to"] := Map()
				a["switches_to"][r["app_to"]] := r["count"]
		}
}

; System counters belong to the reserved daily pseudo-app consumed by both
; dashboards. Keep missing battery extrema absent instead of inventing samples.
KLR__SumSystemDay(db, manifest, where) {
		Fields := ["wifi_changes", "space_switches", "battery_sum", "battery_count",
				"audio_muted_ms", "locked_ms", "sleep_ms", "awake_ms", "passive_count", "night_wake_count"]
		Sql := "SELECT date"
		for Field in Fields
				Sql .= ",COALESCE(SUM(" . Field . "),0) AS " . Field
		Sql .= ",MIN(CASE WHEN battery_count>0 THEN battery_min END) AS battery_min"
				. ",MAX(CASE WHEN battery_count>0 THEN battery_max END) AS battery_max"
				. " FROM agg_system_day" . where . " GROUP BY date;"
		for Row in KLR_ProjectionQuery(db, Sql, "manifest", "system_day") {
				Day := Row["date"]
				Row.Delete("date")
				for Field in ["battery_min", "battery_max"]
						if Row[Field] = ""
								Row.Delete(Field)
				if !manifest.Has(Day)
						manifest[Day] := Map()
				manifest[Day]["_system"] := Row
		}
}

; A detached reader receives only an immutable projection, never fabricated
; hook/session state. Its parent retains and validates the native source owner.
class KLRForegroundProjection {
	static worker_snapshot := 0
}

KLR_ForegroundSnapshotValid(Snapshot) {
	if !(Snapshot is Map) || Snapshot.Count != 6
		return false
	App := Snapshot.Get("app", ""), Day := Snapshot.Get("day", "")
	if !(App is String) || App == ""
			|| !(Day is String) || !RegExMatch(Day, "^\d{4}-\d{2}-\d{2}$")
		return false
	if RegExMatch(App, "\x00")
		return false
	for Field in ["origin", "activity", "now", "timeout"] {
		Value := Snapshot.Get(Field, "")
		if !(Value is Integer) || Value < 0
			return false
	}
	return Snapshot["origin"] > 0 && Snapshot["origin"] <= Snapshot["now"]
		&& Snapshot["activity"] <= Snapshot["now"] && Snapshot["timeout"] > 0
}

KLR_AddCapturedForegroundTime(Manifest, Snapshot, StartDate := "", EndDate := "") {
	if !(Manifest is Map)
		return
	if !KLR_ForegroundSnapshotValid(Snapshot)
		throw ValueError("Detached foreground projection requires a complete snapshot.")
	Day := Snapshot["day"], Now := Snapshot["now"]
	Elapsed := TickElapsed64(Snapshot["origin"], Now)
	if Elapsed <= 0 || (Snapshot["activity"] > 0
			&& TickElapsed64(Snapshot["activity"], Now) >= Snapshot["timeout"])
		return
	if (StartDate != "" && StrCompare(Day, StartDate) < 0)
			|| (EndDate != "" && StrCompare(Day, EndDate) > 0)
		return
	Cell := KLR_GetCell(Manifest, Day, Snapshot["app"])
	Cell["app_time_ms"] += Elapsed
}

; Adds the foreground interval that has not yet ended in an app_switch event.
; Aggregates are persisted at focus changes, so without this projection-only
; addition a dashboard opened during a long uninterrupted task reports zero
; time for the current application until the user leaves it.
KLR_AddLiveForegroundTime(manifest, start_date := "", end_date := "", Now := unset) {
		if KLRForegroundProjection.worker_snapshot is Map
				return KLR_AddCapturedForegroundTime(manifest, KLRForegroundProjection.worker_snapshot, start_date, end_date)
		if !(manifest is Map)
				return
		; Snapshot mutable publication before the final clock observation.
		App := KLHook.prev_app
		AppEnteredAt := KLHook.app_entered_at
		if (App = "" || AppEnteredAt = 0)
				return
		LastActivity := KLHook.last_tick
		if LastActivity = 0 && KLWatch.is_session_active
				LastActivity := KLWatch.last_authorized_tick
		date_str := A_YYYY . "-" . A_MM . "-" . A_DD
		now := IsSet(Now) ? Now : A_TickCount
		elapsed := TickElapsed64(AppEnteredAt, now)
		if (elapsed <= 0)
				return
		; Synthetic callbacks clear physical timing without ending accepted sessions.
		; Retain that session clock so abandonment cannot become foreground work.
		if (LastActivity > 0 && TickElapsed64(LastActivity, now) >= KLWatchConst.SESSION_TIMEOUT_MS)
				return
		if (start_date != "" && StrCompare(date_str, start_date) < 0)
				return
		if (end_date != "" && StrCompare(date_str, end_date) > 0)
				return
		cell := KLR_GetCell(manifest, date_str, App)
		cell["app_time_ms"] += elapsed
}

KLR_DateFilter(start_date, end_date) {
		clauses := []
		if (start_date != "")
				clauses.Push("date >= " . SQLite_Q(start_date))
		if (end_date != "")
				clauses.Push("date <= " . SQLite_Q(end_date))
		if (clauses.Length = 0)
				return ""
		out := " WHERE "
		for i, c in clauses
				out .= (i = 1 ? "" : " AND ") . c
		return out
}

KLR_NewAppEntry() {
		return Map(
				"chars", 0, "pauses", 0, "time", 0, "think_time", 0,
				"hs_chars", 0, "llm_chars", 0,
				"hs_triggers", 0, "llm_triggers", 0,
				"hs_suggested", 0, "llm_suggested", 0,
				"hs_input_chars", 0, "llm_input_chars", 0,
				"app_time_ms", 0, "category", "",
				"burst_count_total", 0, "burst_max_cpm", 0, "burst_max_chars", 0,
				"burst_length_buckets", Map(),
				"burst_inter_delay_count", 0, "burst_inter_delay_sum", 0, "burst_inter_delay_sumsq", 0,
				"session_count_total", 0, "session_longest_ms", 0, "session_longest_chars", 0,
				"session_total_active_ms", 0, "session_durations", [],
				"bs_total", 0, "cascade_count_total", 0, "cascade_max_len", 0,
				"recovery_time_sum_ms", 0, "recovery_time_count", 0,
				"same_finger_streak_max", 0, "same_hand_streak_max", 0, "auto_repeat_count", 0,
				"char_letter", 0, "char_digit", 0, "char_punct", 0,
				"char_space", 0, "char_other", 0,
				"first_typed_min", "", "last_typed_min", "",
				"layouts_seen", Map(), "kc_hold", Map(), "win_titles", Map(),
				"media_keys", Map(), "media_hold", Map(),
				"hourly", Map(), "hourly_min5", Map(),
				"time_buckets", Map(), "credited_buckets", Map(),
				"hs_input_time_buckets", Map(), "hs_input_credited_buckets", Map(),
				"llm_input_time_buckets", Map(), "llm_input_credited_buckets", Map()
		)
}

; Renders a named manifest query of the shared catalogue
; (common/metrics/data/db/queries.sql), the statement macOS and Linux run too.
KLR_ManifestSql(Name, Where) {
		return KeystatsQuery(Name, Map("where", Where))
}

KLR_ManifestAppKey(app) {
		return (app == "_system" || app == "_sys" || SubStr(app, 1, 1) == "~") ? "~" app : app
}

KLR_ManifestAppLabel(key) {
		return SubStr(key, 1, 1) == "~" ? SubStr(key, 2) : key
}

KLR_GetCell(manifest, date_str, app) {
		app := KLR_ManifestAppKey(app)
		if !manifest.Has(date_str)
				manifest[date_str] := Map()
		d := manifest[date_str]
		if !d.Has(app)
				d[app] := KLR_NewAppEntry()
		return d[app]
}

KLR__SumAppDay(db, manifest, where) {
		sql := KLR_ManifestSql("manifest.app_day", where)
		for r in KLR_ProjectionQuery(db, sql, "manifest", "app_day") {
				a := KLR_GetCell(manifest, r["date"], r["app"])
				a["chars"] := r["chars"]
				a["pauses"] := r["pauses"]
				a["time"] := r["time_ms"]
				a["think_time"] := r["think_time_ms"]
				a["hs_chars"] := r["hs_chars"]
				a["llm_chars"] := r["llm_chars"]
				a["hs_triggers"] := r["hs_triggers"]
				a["llm_triggers"] := r["llm_triggers"]
				a["hs_suggested"] := r["hs_suggested"]
				a["llm_suggested"] := r["llm_suggested"]
				a["hs_input_chars"] := r["hs_input_chars"]
				a["llm_input_chars"] := r["llm_input_chars"]
				a["app_time_ms"] := r["app_time_ms"]
				a["category"] := r["category"]
		}
}

KLR__SumBuckets(db, manifest, where) {
		sql := KLR_ManifestSql("manifest.buckets", where)
		for r in KLR_ProjectionQuery(db, sql, "manifest", "buckets") {
				a := KLR_GetCell(manifest, r["date"], r["app"])
				k := String(r["bucket_ms"])
				KLR_BumpMap(a["time_buckets"], k, r["time_sum"])
				KLR_BumpMap(a["credited_buckets"], k, r["credited"])
				KLR_BumpMap(a["hs_input_time_buckets"], k, r["hs_in_t"])
				KLR_BumpMap(a["hs_input_credited_buckets"], k, r["hs_in_c"])
				KLR_BumpMap(a["llm_input_time_buckets"], k, r["llm_in_t"])
				KLR_BumpMap(a["llm_input_credited_buckets"], k, r["llm_in_c"])
		}
}

KLR_BumpMap(m, k, delta) {
		if !IsNumber(delta)
				delta := 0
		if m.Has(k)
				m[k] := m[k] + delta
		else
				m[k] := delta
}

KLR_NumberOrZero(value) {
		return IsNumber(value) ? Number(value) : 0
}

; Merge a persisted JSON histogram into the canonical Map consumed by both
; metrics WebViews. The database can contain one blob per synced device; every
; numeric member is additive. Malformed legacy rows are isolated and logged
; without exposing their payload or aborting the rest of the dashboard.
KLR_MergeJsonNumberMap(target, raw_json, field_name, source_rows := 1) {
		if !(target is Map)
				throw TypeError("KLR JSON-map target must be a Map.")
		if (raw_json = "" || raw_json = "{}")
				return true
		try decoded := JsonParse(raw_json)
		catch as err {
				try LoggerError("KLReader", "Invalid {1} JSON ignored: {2}.", field_name, err.Message)
				return false
		}
		if !(decoded is Map) {
				try LoggerError("KLReader", "Invalid {1} JSON shape ignored; expected an object.", field_name)
				return false
		}
		; GROUP BY a JSON string preserves its value, not how many devices supplied it.
		for bucket, count in decoded
				KLR_BumpMap(target, String(bucket), KLR_NumberOrZero(count) * source_rows)
		return true
}

KLR_AppendJsonNumberArray(target, raw_json, field_name) {
		if !(target is Array)
				throw TypeError("KLR JSON-array target must be an Array.")
		if (raw_json = "" || raw_json = "[]")
				return true
		try decoded := JsonParse(raw_json)
		catch as err {
				try LoggerError("KLReader", "Invalid {1} JSON ignored: {2}.", field_name, err.Message)
				return false
		}
		if !(decoded is Array) {
				try LoggerError("KLReader", "Invalid {1} JSON shape ignored; expected an array.", field_name)
				return false
		}
		for _, value in decoded {
				if IsNumber(value)
						target.Push(Number(value))
		}
		return true
}

KLR__SumBurst(db, manifest, where) {
		sql := KLR_ManifestSql("manifest.burst", where)
		for r in KLR_ProjectionQuery(db, sql, "manifest", "burst") {
				a := KLR_GetCell(manifest, r["date"], r["app"])
				a["burst_count_total"] += KLR_NumberOrZero(r["count_total"])
				max_cpm := KLR_NumberOrZero(r["max_cpm"])
				if (max_cpm > a["burst_max_cpm"])
						a["burst_max_cpm"] := max_cpm
				max_chars := KLR_NumberOrZero(r["max_chars"])
				if (max_chars > a["burst_max_chars"])
						a["burst_max_chars"] := max_chars
				a["burst_inter_delay_count"] += KLR_NumberOrZero(r["inter_count"])
				a["burst_inter_delay_sum"] += KLR_NumberOrZero(r["inter_sum"])
				a["burst_inter_delay_sumsq"] += KLR_NumberOrZero(r["inter_sumsq"])
				KLR_MergeJsonNumberMap(a["burst_length_buckets"],
						r["length_buckets_json"], "burst length buckets", r["source_rows"])
		}
}

KLR__SumSession(db, manifest, where) {
		sql := KLR_ManifestSql("manifest.session", where)
		for r in KLR_ProjectionQuery(db, sql, "manifest", "session") {
				a := KLR_GetCell(manifest, r["date"], r["app"])
				a["session_count_total"] += KLR_NumberOrZero(r["count_total"])
				if (IsNumber(r["longest_ms"]) && r["longest_ms"] > a["session_longest_ms"])
						a["session_longest_ms"] := r["longest_ms"]
				if (IsNumber(r["longest_chars"]) && r["longest_chars"] > a["session_longest_chars"])
						a["session_longest_chars"] := r["longest_chars"]
				a["session_total_active_ms"] += KLR_NumberOrZero(r["total_active_ms"])
				KLR_AppendJsonNumberArray(a["session_durations"],
						r["durations_json"], "session durations")
		}
}

KLR__SumCharsClass(db, manifest, where) {
		sql := KLR_ManifestSql("manifest.chars_class", where)
		for r in KLR_ProjectionQuery(db, sql, "manifest", "chars_class") {
				a := KLR_GetCell(manifest, r["date"], r["app"])
				a["char_letter"] := r["letter"]
				a["char_digit"] := r["digit"]
				a["char_punct"] := r["punct"]
				a["char_space"] := r["space"]
				a["char_other"] := r["other"]
				a["first_typed_min"] := r["first_min"]
				a["last_typed_min"] := r["last_min"]
		}
}

KLR__SumErrors(db, manifest, where) {
		sql := KLR_ManifestSql("manifest.errors", where)
		for r in KLR_ProjectionQuery(db, sql, "manifest", "errors") {
				a := KLR_GetCell(manifest, r["date"], r["app"])
				a["bs_total"] := r["bs_total"]
				a["cascade_count_total"] := r["cascade_count"]
				a["cascade_max_len"] := r["cascade_max_len"]
				a["recovery_time_sum_ms"] := r["recovery_sum"]
				a["recovery_time_count"] := r["recovery_count"]
		}
}

KLR__SumErgo(db, manifest, where) {
		sql := "SELECT date, app,"
				. " MAX(same_finger_streak_max) AS f_max,"
				. " MAX(same_hand_streak_max) AS h_max,"
				. " SUM(auto_repeat_count) AS ar_count"
				. " FROM agg_app_day_ergo" . where . " GROUP BY date, app"
		for r in KLR_ProjectionQuery(db, sql, "manifest", "ergo") {
				a := KLR_GetCell(manifest, r["date"], r["app"])
				a["same_finger_streak_max"] := r["f_max"]
				a["same_hand_streak_max"] := r["h_max"]
				a["auto_repeat_count"] := r["ar_count"]
		}
}

KLR__SumLayouts(db, manifest, where) {
		sql := KLR_ManifestSql("manifest.layouts", where)
		for r in KLR_ProjectionQuery(db, sql, "manifest", "layouts") {
				a := KLR_GetCell(manifest, r["date"], r["app"])
				KLR_BumpMap(a["layouts_seen"], r["layout"], r["count"])
		}
}

KLR__SumKcHold(db, manifest, where) {
		sql := KLR_ManifestSql("manifest.kc_hold", where)
		for r in KLR_ProjectionQuery(db, sql, "manifest", "kc_hold") {
				a := KLR_GetCell(manifest, r["date"], r["app"])
				a["kc_hold"][String(r["keycode"])] := Map(
						"s", r["s"],
						"n", r["c"],
						"m", r["mx"],
						"tap", r["t"],
						"hold", r["h"]
				)
		}
}

; Validate grouped media with the actual shared SQL policy, including the closed
; semantic namespace and exact counter limits. No second AHK policy is invented.
; These TEMP objects belong to this call on the caller-owned private reader DB;
; nothing is returned until every created table acknowledges its own DROP.
KLR__MediaProjectionRows(db, where, ExecFn := unset) {
		global _SharedDir
		Exec := IsSet(ExecFn) ? ExecFn : SQLite_Exec
		Names := ["_ergopti_media_keys_projection", "_ergopti_media_hold_projection"]
		Existing := SQLite_Query(db, "SELECT name FROM sqlite_temp_master WHERE name IN ("
				. SQLite_Q(Names[1]) . "," . SQLite_Q(Names[2]) . ")")
		if Existing.Length != 0
				throw Error("Semantic media validation owner already exists; replacement refused.")
		Checks := SQLite_Query(db, "PRAGMA ignore_check_constraints;")
		if Checks.Length != 1 || Checks[1]["ignore_check_constraints"] != 0
				throw Error("Semantic media validation requires native CHECK enforcement.")
		Schema := FSReadStrict(_SharedDir . "\metrics\data\db\media_schema.sql")
		Schema := StrReplace(Schema, "CREATE TABLE IF NOT EXISTS ngram_media_keys",
				"CREATE TEMP TABLE " . Names[1], , &PressDeclarations)
		Schema := StrReplace(Schema, "CREATE TABLE IF NOT EXISTS agg_app_day_media_hold",
				"CREATE TEMP TABLE " . Names[2], , &HoldDeclarations)
		if PressDeclarations != 1 || HoldDeclarations != 1
				throw Error("The shared semantic media schema declarations are unsupported.")
		FailureMessage := ""
		; A native refusal or a policy refusal of the rows is a refused read; any
		; other failure type is a defect and stays fatal.
		FailureIsRefusal := false
		Rows := Map()
		try {
				if Exec.Call(db, Schema) != true
						throw Error("Semantic media validation schema refused.")
				PressSql := "INSERT INTO temp." . Names[1]
						. " (device_id,date,app,media_id,c) SELECT 'projection',date,app,media_id,SUM(c)"
						. " FROM ngram_media_keys" . where . " GROUP BY date,app,media_id;"
				HoldSql := "INSERT INTO temp." . Names[2]
						. " (device_id,date,app,media_id,sum_ms,count,max_ms,tap_count,hold_count)"
						. " SELECT 'projection',date,app,media_id,SUM(sum_ms),SUM(count),MAX(max_ms),SUM(tap_count),SUM(hold_count)"
						. " FROM agg_app_day_media_hold" . where . " GROUP BY date,app,media_id;"
				if Exec.Call(db, PressSql . HoldSql) != true
						throw Error("Semantic media grouped rows refused by the shared SQL policy.")
				Rows["keys"] := SQLite_Query(db, "SELECT date,app,media_id,c FROM temp." . Names[1])
				Rows["holds"] := SQLite_Query(db, "SELECT date,app,media_id,sum_ms,count,max_ms,tap_count,hold_count FROM temp." . Names[2])
				for Family in Rows {
						for Row in Rows[Family] {
								if Type(Row["date"]) != "String" || !RegExMatch(Row["date"], "^\d{4}-\d{2}-\d{2}$")
										|| Type(Row["app"]) != "String" || Row["app"] = ""
										throw Error("Semantic media projection requires its captured date and application.")
						}
				}
		} catch as Failure {
				FailureMessage := Failure.Message
				FailureIsRefusal := Type(Failure) == "Error"
		}
		CleanupFailed := false
		for Name in Names {
				try {
						if Exec.Call(db, "DROP TABLE IF EXISTS temp." . Name . ";") != true
								CleanupFailed := true
				} catch {
						CleanupFailed := true
				}
		}
		; Retired temporary owners leave nothing behind, so a partial read may go on.
		if FailureIsRefusal && !CleanupFailed
				throw KLRReadRefusal(FailureMessage)
		if FailureMessage != "" || CleanupFailed
				throw Error((FailureMessage != "" ? FailureMessage : "Semantic media projection refused.")
						. (CleanupFailed ? " Native temporary-owner cleanup remains unresolved." : ""))
		return Rows
}

KLR__SumMedia(db, manifest, where) {
		Rows := KLR_PartialStep("manifest", "media", KLR__MediaProjectionRows.Bind(db, where),
				Map("keys", [], "holds", []))
		for Row in Rows["keys"] {
				Cell := KLR_GetCell(manifest, Row["date"], Row["app"])
				Cell["media_keys"][Row["media_id"]] := Row["c"]
		}
		for Row in Rows["holds"] {
				Cell := KLR_GetCell(manifest, Row["date"], Row["app"])
				Cell["media_hold"][Row["media_id"]] := Map("s", Row["sum_ms"], "n", Row["count"],
						"m", Row["max_ms"], "tap", Row["tap_count"], "hold", Row["hold_count"])
		}
}

KLR__SumTitles(db, manifest, where) {
		sql := KLR_ManifestSql("manifest.titles", where)
		for r in KLR_ProjectionQuery(db, sql, "manifest", "titles") {
				a := KLR_GetCell(manifest, r["date"], r["app"])
				a["win_titles"][r["title"]] := Map("c", r["c"], "ms", r["ms"])
		}
}

KLR__SumHourly(db, manifest, where) {
		sql := KLR_ManifestSql("manifest.hourly", where)
		for r in KLR_ProjectionQuery(db, sql, "manifest", "hourly") {
				a := KLR_GetCell(manifest, r["date"], r["app"])
				hour := r["hour"]
				if !a["hourly"].Has(hour)
						a["hourly"][hour] := Map("c", 0, "e", 0, "em", 0, "es", 0,
								"e_buckets", Map())
				item := a["hourly"][hour]
				item["c"] += KLR_NumberOrZero(r["c"])
				item["e"] += KLR_NumberOrZero(r["e"])
				item["em"] += KLR_NumberOrZero(r["em"])
				item["es"] += KLR_NumberOrZero(r["es"])
				KLR_MergeJsonNumberMap(item["e_buckets"],
						r["e_buckets_json"], "hourly error buckets", r["source_rows"])
		}
}

; The time in front in each hour, which the switches alone hold.
; @returns {Map} [day][application][hour] := milliseconds.
KLR_AppHours(db, where) {
		Times := Map()
		for r in KLR_ProjectionQuery(db, KLR_ManifestSql("manifest.app_hours", where), "manifest", "app_hours") {
				if !Times.Has(r["date"])
						Times[r["date"]] := Map()
				if !Times[r["date"]].Has(r["app"])
						Times[r["date"]][r["app"]] := Map()
				Times[r["date"]][r["app"]][r["hour"]] := r["time_ms"]
		}
		return Times
}

KLR__SumAppHours(db, manifest, where) {
		for Day, Apps in KLR_AppHours(db, where)
				for App, Hours in Apps
						for Hour, Ms in Hours {
								Bins := KLR_GetCell(manifest, Day, App)["hourly"]
								if !Bins.Has(Hour)
										Bins[Hour] := Map("c", 0, "e", 0, "em", 0, "es", 0, "e_buckets", Map())
								Bins[Hour]["time_ms"] := Ms
						}
}

KLR__SumHourlyMin5(db, manifest, where) {
		sql := KLR_ManifestSql("manifest.hourly_min5", where)
		for r in KLR_ProjectionQuery(db, sql, "manifest", "hourly_min5") {
				a := KLR_GetCell(manifest, r["date"], r["app"])
				slot := r["slot"]
				if !a["hourly_min5"].Has(slot)
						a["hourly_min5"][slot] := Map("c", 0, "e", 0, "es", 0,
								"e_buckets", Map())
				item := a["hourly_min5"][slot]
				item["c"] += KLR_NumberOrZero(r["c"])
				item["e"] += KLR_NumberOrZero(r["e"])
				item["es"] += KLR_NumberOrZero(r["es"])
				KLR_MergeJsonNumberMap(item["e_buckets"],
						r["e_buckets_json"], "five-minute error buckets", r["source_rows"])
		}
}
