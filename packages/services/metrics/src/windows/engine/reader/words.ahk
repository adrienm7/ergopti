; metrics/engine/reader/words.ahk

; ==============================================================================
; MODULE: Keystats Reader, Words Of The Completions
; DESCRIPTION:
; Reads how often each word was typed, one day at a time, for the completions of
; the dictionary (dictionary/engine/statistics_words.ahk).
;
; FEATURES & RATIONALE:
; 1. Reads the image the projection worker keeps in the cache folder and never
;    builds one: rebuilding the ledger would hold the driver. Without an image
;    there is no answer yet.
; 2. Opens it read only for one short query, then closes it: a handle that stays
;    open would stop the worker from replacing the image.
; ==============================================================================

#Requires AutoHotkey v2.0

/**
 * The days of the last `Count` that hold words, the newest first.
 * @param {String} MetricsDir The metrics folder.
 * @param {Integer} Count
 * @returns {Array|String} "YYYY-MM-DD" days, or "" when nothing answers.
 */
KLR_WordDays(MetricsDir, Count) {
	Since := FormatTime(DateAdd(A_Now, -Count, "Days"), "yyyy-MM-dd")
	Rows := _KLR_WordRows(MetricsDir, KeystatsQuery("words.days", Map("since", Since)))
	if !IsObject(Rows)
		return ""
	Days := []
	for Row in Rows
		Days.Push(Row["date"])
	return Days
}

/**
 * How often each word was typed in one day.
 * @param {String} MetricsDir The metrics folder.
 * @param {String} Day "YYYY-MM-DD".
 * @returns {Array|String} {Token, Count} objects, or "" when nothing answers.
 */
KLR_DayWords(MetricsDir, Day) {
	Rows := _KLR_WordRows(MetricsDir, KeystatsQuery("words.of_day", Map("date", Day)))
	if !IsObject(Rows)
		return ""
	Words := []
	for Row in Rows
		Words.Push({ Token: Row["token"], Count: Integer(Row["c"]) })
	return Words
}

; The rows of one query over the image, or "" without a readable one.
_KLR_WordRows(MetricsDir, Sql) {
	Path := KLR_CachePath(MetricsDir)
	if !FSExists(Path)
		return ""
	Db := SQLite_Open(Path, SQLiteConst.OPEN_RO)
	if !Db
		return ""
	try
		return SQLite_Query(Db, Sql)
	finally
		SQLite_Close(Db)
}
