; tests/unit/metrics/engine/reader/test_words.ahk

; ==============================================================================
; MODULE: Words Of The Completions Tests
; DESCRIPTION:
; What the dictionary reads of the statistics: how often each word was typed, one
; day at a time, from the image the projection worker keeps.
; ==============================================================================

#Requires AutoHotkey v2.0

TestKeystatsWords_ReadsTheImage() {
	Dir := A_Temp . "\ergopti_words_" . DriverPid . "\"
	DirCreate(Dir . "cache")
	try {
		AssertEqual("", KLR_WordDays(Dir, 30), "no image, no answer")
		Db := SQLite_Open(KLR_CachePath(Dir))
		Today := FormatTime(A_Now, "yyyy-MM-dd"), Old := FormatTime(DateAdd(A_Now, -90, "Days"), "yyyy-MM-dd")
		SQLite_Exec(Db, "CREATE TABLE ngram_words (device_id TEXT, date TEXT, app TEXT, token TEXT, c INTEGER);"
			. "INSERT INTO ngram_words VALUES ('a','" . Today . "','x','Zorblax',2),('b','" . Today . "','y','Zorblax',3),"
			. "('a','" . Today . "','x','été',9),('a','" . Old . "','x','avant',1);")
		SQLite_Close(Db)
		Days := KLR_WordDays(Dir, 30)
		AssertEqual(Today, Days.Length == 1 ? Days[1] : Days.Length, "the days of the window")
		Words := KLR_DayWords(Dir, Today)
		AssertEqual(1, Words.Length, "a word too short to be completed is left out")
		AssertEqual("Zorblax 5", Words[1].Token . " " . Words[1].Count, "every device and application")
	} finally DirDelete(Dir, true)
}
Test("keystats: the words the completions read", TestKeystatsWords_ReadsTheImage)
