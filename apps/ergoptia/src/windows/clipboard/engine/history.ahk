; clipboard/engine/history.ahk

; ==============================================================================
; MODULE: Clipboard History (Windows)
; DESCRIPTION:
; What the history of copies keeps, for how long, and what the user makes of
; it: the Windows port of _shared/clipboard/engine/history.lua and settings.lua,
; which macOS and Linux run. Pure: the watcher says what was copied and when,
; the store writes what changed. Every number comes from clipboard.json. The
; vectors of the clipboard package (history_vectors.json) prove both.
;
; FEATURES & RATIONALE:
; 1. A copy made again moves first and keeps its pin, name, group and rank; it
;    stays sensitive if it was once.
; 2. A pinned copy never leaves by itself, but turning the history off forgets
;    it too.
; 3. Sizes count code points: an emoji is one character on every system.
; ==============================================================================

#Requires AutoHotkey v2.0

global CLIPBOARD_HISTORY_DAY_MS := 24 * 60 * 60 * 1000
global CLIPBOARD_HISTORY_MINUTE_MS := CLIPBOARD_HISTORY_DAY_MS // (24 * 60)
global CLIPBOARD_HISTORY_MEGABYTE := 1048576
; What a setting says instead of a number.
global CLIPBOARD_HISTORY_NOTHING := -1
global CLIPBOARD_HISTORY_LIKE_OTHERS := -1
global CLIPBOARD_HISTORY_NEVER := 0
global CLIPBOARD_HISTORY_UNBOUNDED := 0
; No code with the spaces around it is longer.
global CLIPBOARD_HISTORY_CODE_LONGEST := 64
; The end of a copy that stays; its opposite is one already past.
global CLIPBOARD_HISTORY_FOREVER := 0x7FFFFFFFFFFFFFFF





; ========================
; ========================
; ======= 1/ Texts =======
; ========================
; ========================

; The white space of Unicode: ASCII's, then every other one.
_ClipboardHistory_Spaces() {
	static Spaces := ""
	if Spaces == "" {
		for Code in [0x09, 0x0A, 0x0B, 0x0C, 0x0D, 0x20, 0x85, 0xA0, 0x1680, 0x2028, 0x2029, 0x202F, 0x205F, 0x3000]
			Spaces .= Chr(Code)
		loop 11
			Spaces .= Chr(0x2000 + A_Index - 1)
	}
	return Spaces
}

/**
 * The text without the Unicode white space at both ends.
 * @param {String} Text
 * @returns {String}
 */
ClipboardHistory_Trim(Text) => Trim(Text, _ClipboardHistory_Spaces())

/**
 * The length of a text in code points.
 * @param {String} Text
 * @returns {Integer}
 */
ClipboardHistory_Length(Text) {
	if !RegExMatch(Text, "[\x{10000}-\x{10FFFF}]")
		return StrLen(Text)
	RegExReplace(Text, "[\x{10000}-\x{10FFFF}]", , &Pairs)
	return StrLen(Text) - Pairs
}

/**
 * The first code points of a text.
 * @param {String} Text
 * @param {Integer} Count
 * @returns {String}
 */
ClipboardHistory_Head(Text, Count) {
	if StrLen(Text) <= Count
		return Text
	if !RegExMatch(SubStr(Text, 1, Count * 2), "[\x{10000}-\x{10FFFF}]")
		return SubStr(Text, 1, Count)
	Units := 0
	loop Count {
		if Units >= StrLen(Text)
			break
		Units += StrLen(Chr(Ord(SubStr(Text, Units + 1, 2))))
	}
	return SubStr(Text, 1, Units)
}

/**
 * Compiles a pattern of clipboard.json into a test of a whole text. The rules
 * are written for Java, whose \uXXXX PCRE names \x{XXXX}.
 * @param {String} Pattern
 * @returns {Func} Text => whether the pattern takes all of it.
 */
ClipboardHistory_WholePattern(Pattern) {
	if !(Pattern is String) || Pattern == ""
		throw ValueError("A clipboard pattern needs a text.")
	Needle := "\A(?:" . RegExReplace(Pattern, "\\u([0-9A-Fa-f]{4})", "\x{$1}") . ")\z"
	; A pattern PCRE refuses throws here, not at the first copy.
	RegExMatch("", Needle)
	return (Text) => RegExMatch(Text, Needle) > 0
}





; ===========================
; ===========================
; ======= 2/ Settings =======
; ===========================
; ===========================

/**
 * The settings the rules start from.
 * @param {Map} Rules Decoded clipboard.json.
 * @returns {Map}
 */
ClipboardHistory_UsualSettings(Rules) {
	global CLIPBOARD_HISTORY_MINUTE_MS
	Pictures := Rules["pictures"]
	return Map(
		"days", Rules["usualDays"],
		"longest", Rules["longest"],
		"most", Rules["most"],
		"heaviest", Rules["heaviest"],
		"codeMinutes", Rules["codeMs"] // CLIPBOARD_HISTORY_MINUTE_MS,
		"sensitiveMinutes", Rules["sensitiveMs"] // CLIPBOARD_HISTORY_MINUTE_MS,
		"private", true,
		"pictures", true,
		"pictureCount", Pictures["usualCount"],
		"pictureDays", Pictures["usualDays"],
		"pictureSize", Pictures["heaviest"],
		"pictureTotal", Pictures["heaviestTogether"])
}

/**
 * Reads what the user chose. One row names each setting once: what the rules
 * call it, its key, and what one unit of it weighs.
 * @param {Func} ReadFn Key => its value in the configuration, its default when unset.
 * @returns {Map} { enabled: Boolean, settings: Map, clean: Boolean }.
 */
ClipboardHistory_ReadSettings(ReadFn) {
	global CLIPBOARD_HISTORY_MEGABYTE
	Settings := Map()
	for Row in [["days", ConfigKey.CLIPBOARD_DAYS, 1], ["most", ConfigKey.CLIPBOARD_MOST, 1],
			["longest", ConfigKey.CLIPBOARD_LONGEST, 1], ["heaviest", ConfigKey.CLIPBOARD_HEAVIEST, 1],
			["codeMinutes", ConfigKey.CLIPBOARD_CODE_MINUTES, 1],
			["sensitiveMinutes", ConfigKey.CLIPBOARD_SENSITIVE_MINUTES, 1],
			["private", ConfigKey.CLIPBOARD_PRIVATE_WINDOWS, 1],
			["pictures", ConfigKey.CLIPBOARD_PICTURES_ENABLED, 1],
			["pictureCount", ConfigKey.CLIPBOARD_PICTURES_MOST, 1],
			["pictureDays", ConfigKey.CLIPBOARD_PICTURES_DAYS, 1],
			["pictureSize", ConfigKey.CLIPBOARD_PICTURE_MEGABYTES, CLIPBOARD_HISTORY_MEGABYTE],
			["pictureTotal", ConfigKey.CLIPBOARD_PICTURES_MEGABYTES, CLIPBOARD_HISTORY_MEGABYTE]] {
		Value := ReadFn.Call(Row[2])
		if !(Value is Number)
			throw TypeError("The clipboard setting " . Row[2] . " is not a number.")
		Settings[Row[1]] := Value * Row[3]
	}
	return Map("enabled", ReadFn.Call(ConfigKey.CLIPBOARD_HISTORY_ENABLED) ? true : false,
		"settings", Settings, "clean", ReadFn.Call(ConfigKey.CLIPBOARD_CLEAN_LINKS) ? true : false)
}

; A whole number with its thousands apart, as the menu's choices write it.
_ClipboardHistory_Grouped(Value) => RegExReplace(String(Value), "\d(?=(?:\d{3})+$)", "$0" . Chr(0x202F))

/**
 * The line of the menu that says what the history holds.
 * @param {Map} Usage See ClipboardHistory.Usage.
 * @param {String} Text The translated line, with {1} copies, {2} characters and
 *   {3} megabytes.
 * @returns {String}
 */
ClipboardHistory_UsageText(Usage, Text) {
	global CLIPBOARD_HISTORY_MEGABYTE
	Text := StrReplace(Text, "{1}", _ClipboardHistory_Grouped(Usage["count"]))
	Text := StrReplace(Text, "{2}", _ClipboardHistory_Grouped(Usage["letters"]))
	return StrReplace(Text, "{3}", _ClipboardHistory_Grouped(Ceil(Usage["bytes"] / CLIPBOARD_HISTORY_MEGABYTE)))
}





; ==============================
; ==============================
; ======= 3/ The history =======
; ==============================
; ==============================

/**
 * The copies kept, the last first. A copy is an object: id, at (milliseconds
 * since 1970), text, length (code points), pinned, name, group, rank, sensitive,
 * app, label, and picture, which is 0 or { mime, bytes, digest }.
 */
class ClipboardHistory {
	/**
	 * @param {Map} Rules Decoded clipboard.json.
	 * @param {Map} Settings What the user changed, or 0.
	 * @param {Func} ChangeFn Told each copy that was added, changed or removed, or 0.
	 */
	__New(Rules, Settings := 0, ChangeFn := 0) {
		if !(Rules is Map)
			throw TypeError("The clipboard history needs its rules.")
		this.Clips := []
		this.LastId := 0
		this.Settings := ClipboardHistory_UsualSettings(Rules)
		this.ChangeFn := HasMethod(ChangeFn, "Call") ? ChangeFn : (*) => 0
		this.Codes := [ClipboardHistory_WholePattern(Rules["kinds"]["code"]["pattern"])]
		for Part in Rules["parts"] {
			if Part["kind"] == "code"
				this.Codes.Push(ClipboardHistory_WholePattern(Part["pattern"]))
		}
		if Settings is Map
			this.Configure(Settings)
	}

	/**
	 * Changes some settings; a name the rules do not know is a defect.
	 * @param {Map} Changes
	 */
	Configure(Changes) {
		for Name, Value in Changes {
			if !this.Settings.Has(Name) || !(Value is Number)
				throw ValueError("Unknown clipboard setting or value: " . Name)
		}
		for Name, Value in Changes
			this.Settings[Name] := Value
	}

	/**
	 * Whether a copy is a code a site sends, which leaves sooner.
	 * @param {Object} Clip
	 * @returns {Boolean}
	 */
	IsCode(Clip) {
		global CLIPBOARD_HISTORY_CODE_LONGEST
		if Clip.HasOwnProp("code")
			return Clip.code
		Clip.code := false
		if !Clip.picture && Clip.length < CLIPBOARD_HISTORY_CODE_LONGEST {
			Text := ClipboardHistory_Trim(Clip.text)
			for Whole in this.Codes {
				if Whole.Call(Text)
					Clip.code := true
			}
		}
		return Clip.code
	}

	/**
	 * The moment a copy leaves.
	 * @param {Object} Clip
	 * @returns {Integer} In milliseconds, CLIPBOARD_HISTORY_FOREVER for one that stays.
	 */
	EndOf(Clip) {
		global CLIPBOARD_HISTORY_NOTHING, CLIPBOARD_HISTORY_LIKE_OTHERS, CLIPBOARD_HISTORY_UNBOUNDED
		global CLIPBOARD_HISTORY_FOREVER, CLIPBOARD_HISTORY_DAY_MS
		Settings := this.Settings
		if Settings["days"] == CLIPBOARD_HISTORY_NOTHING
			return -CLIPBOARD_HISTORY_FOREVER
		if Clip.pinned
			return CLIPBOARD_HISTORY_FOREVER
		if Clip.sensitive && Settings["sensitiveMinutes"] != CLIPBOARD_HISTORY_LIKE_OTHERS
			return this._After(Clip, Settings["sensitiveMinutes"])
		Ends := Settings["days"] == CLIPBOARD_HISTORY_UNBOUNDED ? CLIPBOARD_HISTORY_FOREVER
			: Clip.at + Settings["days"] * CLIPBOARD_HISTORY_DAY_MS
		if Clip.picture && Settings["pictureDays"] > 0
			Ends := Min(Ends, Clip.at + Settings["pictureDays"] * CLIPBOARD_HISTORY_DAY_MS)
		if Settings["codeMinutes"] != CLIPBOARD_HISTORY_LIKE_OTHERS && this.IsCode(Clip)
			Ends := Min(Ends, this._After(Clip, Settings["codeMinutes"]))
		return Ends
	}

	_After(Clip, Minutes) {
		global CLIPBOARD_HISTORY_NEVER, CLIPBOARD_HISTORY_FOREVER, CLIPBOARD_HISTORY_MINUTE_MS
		return Minutes == CLIPBOARD_HISTORY_NEVER ? -CLIPBOARD_HISTORY_FOREVER
			: Clip.at + Minutes * CLIPBOARD_HISTORY_MINUTE_MS
	}

	/**
	 * The next moment a copy leaves, so that the host waits for it and no longer.
	 * @returns {Integer} CLIPBOARD_HISTORY_FOREVER when none leaves by itself.
	 */
	NextEnd() {
		global CLIPBOARD_HISTORY_FOREVER
		Soonest := CLIPBOARD_HISTORY_FOREVER
		for Clip in this.Clips
			Soonest := Min(Soonest, this.EndOf(Clip))
		return Soonest
	}

	/**
	 * Takes out the copies a test chooses.
	 * @param {Func} Chosen Clip => Boolean.
	 * @returns {Array} The removed ones, the last copied first.
	 */
	Take(Chosen) {
		Kept := [], Removed := []
		for Clip in this.Clips
			(Chosen.Call(Clip) ? Removed : Kept).Push(Clip)
		this.Clips := Kept
		for Clip in Removed
			this.ChangeFn.Call(Clip)
		return Removed
	}

	/**
	 * Forgets the copies whose time has come.
	 * @param {Integer} Now In milliseconds.
	 * @returns {Array} The removed ones.
	 */
	Tidy(Now) => this.Take((Clip) => Now >= this.EndOf(Clip))

	/**
	 * Forgets the oldest copies once there are too many or they weigh too much;
	 * a pinned one is neither counted nor removed.
	 * @returns {Array} The removed ones.
	 */
	Bound() {
		global CLIPBOARD_HISTORY_UNBOUNDED
		Settings := this.Settings, NoLimit := CLIPBOARD_HISTORY_UNBOUNDED
		Count := 0, Letters := 0, Pictures := 0, Bytes := 0
		TooMany(Clip) {
			if Clip.pinned
				return false
			Count += 1, Letters += Clip.length
			if Clip.picture {
				Pictures += 1, Bytes += Clip.picture.bytes
				if Settings["pictureCount"] != NoLimit && Pictures > Settings["pictureCount"]
					return true
				if Settings["pictureTotal"] != NoLimit && Bytes > Settings["pictureTotal"]
					return true
			}
			return (Settings["most"] != NoLimit && Count > Settings["most"]) || Letters > Settings["heaviest"]
		}
		return this.Take(TooMany)
	}

	/**
	 * The space the history takes.
	 * @returns {Map} { count, letters, pictures, bytes }.
	 */
	Usage() {
		Letters := 0, Pictures := 0, Bytes := 0
		for Clip in this.Clips {
			Letters += Clip.length
			if Clip.picture
				Pictures += 1, Bytes += Clip.picture.bytes
		}
		return Map("count", this.Clips.Length, "letters", Letters, "pictures", Pictures, "bytes", Bytes)
	}

	/**
	 * Whether what is copied in a place may be kept.
	 * @param {Map} Place { app?, label?, locked?, password?, private?, sensitive? }.
	 * @param {VarRef} Sensitive Receives whether it has something to hide.
	 * @returns {Boolean}
	 */
	Takes(Place, &Sensitive := false) {
		global CLIPBOARD_HISTORY_NOTHING, CLIPBOARD_HISTORY_NEVER
		Sensitive := false
		if Place.Get("locked", false) || this.Settings["days"] == CLIPBOARD_HISTORY_NOTHING
			return false
		if Place.Get("private", false) && !this.Settings["private"]
			return false
		Sensitive := (Place.Get("sensitive", false) || Place.Get("password", false) || Place.Get("private", false)) ? true : false
		return !Sensitive || this.Settings["sensitiveMinutes"] != CLIPBOARD_HISTORY_NEVER
	}

	; A new copy, with where it was made. Its id is larger than any the disk
	; still holds: a copy may be made before the file is read.
	_Begin(Place, At, Sensitive, Text, Picture) {
		this.LastId := Max(this.LastId + 1, At)
		return { id: this.LastId, at: At, text: Text, length: ClipboardHistory_Length(Text), pinned: false, name: "",
			group: "", rank: 0, sensitive: Sensitive, app: Place.Get("app", ""), label: Place.Get("label", ""),
			picture: Picture }
	}

	; Puts a new copy first, in the place of the same one when there was one.
	_Put(Clip) {
		for Index, Before in this.Clips {
			if !ClipboardHistory.Same(Before, Clip)
				continue
			this.Clips.RemoveAt(Index)
			Clip.pinned := Before.pinned, Clip.name := Before.name, Clip.group := Before.group, Clip.rank := Before.rank
			Clip.sensitive := Clip.sensitive || Before.sensitive
			this.ChangeFn.Call(Before)
			break
		}
		this.Clips.InsertAt(1, Clip)
		this.ChangeFn.Call(Clip)
		this.Bound()
		return Clip
	}

	/**
	 * Whether two copies are the same thing copied.
	 * @param {Object} A
	 * @param {Object} B
	 * @returns {Boolean}
	 */
	static Same(A, B) {
		if A.picture || B.picture
			return A.picture && B.picture && A.picture.digest == B.picture.digest
		return A.length == B.length && StrCompare(A.text, B.text, true) == 0
	}

	/**
	 * Records a text.
	 * @param {String} Text
	 * @param {Map} Place See Takes.
	 * @param {Integer} At In milliseconds.
	 * @returns {Object|Integer} The copy, 0 when it is not kept.
	 */
	Copy(Text, Place, At) {
		if !this.Takes(Place, &Sensitive) || ClipboardHistory_Trim(Text) == ""
				|| ClipboardHistory_Length(Text) > this.Settings["longest"]
			return 0
		return this._Put(this._Begin(Place, At, Sensitive, Text, 0))
	}

	/**
	 * Records a picture; its bytes stay with the host.
	 * @param {Object} Picture { mime, bytes: its size, digest: what tells the same picture }.
	 * @param {Map} Place See Takes.
	 * @param {Integer} At In milliseconds.
	 * @returns {Object|Integer} The copy, 0 when it is not kept.
	 */
	CopyPicture(Picture, Place, At) {
		global CLIPBOARD_HISTORY_UNBOUNDED
		Settings := this.Settings
		if !this.Takes(Place, &Sensitive) || !Settings["pictures"]
			return 0
		if Settings["pictureSize"] != CLIPBOARD_HISTORY_UNBOUNDED && Picture.bytes > Settings["pictureSize"]
			return 0
		return this._Put(this._Begin(Place, At, Sensitive, "",
			{ mime: Picture.mime, bytes: Picture.bytes, digest: Picture.digest }))
	}

	/**
	 * The copy an id names.
	 * @param {Integer} Id
	 * @returns {Object|Integer} 0 when it is gone.
	 */
	Find(Id) {
		if !(Id is Integer)
			return 0
		for Clip in this.Clips {
			if Clip.id == Id
				return Clip
		}
		return 0
	}

	/**
	 * Pins a copy, names it, groups it or ranks it; a name or a group pins it.
	 * @param {Integer} Id
	 * @param {Map} Changes { pinned?, name?, group?, rank? }.
	 * @returns {Object|Integer} The copy, 0 when it is gone.
	 */
	Patch(Id, Changes) {
		Clip := this.Find(Id)
		if !Clip
			return 0
		if Changes.Has("pinned")
			Clip.pinned := Changes["pinned"] ? true : false
		if Changes.Has("rank")
			Clip.rank := Changes["rank"]
		if Changes.Has("name")
			Clip.name := ClipboardHistory_Trim(Changes["name"])
		if Changes.Has("group")
			Clip.group := ClipboardHistory_Trim(Changes["group"])
		if (Changes.Has("name") || Changes.Has("group")) && (Clip.name != "" || Clip.group != "")
			Clip.pinned := true
		this.ChangeFn.Call(Clip)
		return Clip
	}

	/**
	 * Removes copies.
	 * @param {Array} Ids
	 * @returns {Array} What Restore puts back.
	 */
	Remove(Ids) {
		Asked := Map()
		for Id in Ids
			Asked[Id] := true
		return this.Take((Clip) => Asked.Has(Clip.id))
	}

	/**
	 * Removes everything but the pinned copies.
	 * @returns {Array} What Restore puts back.
	 */
	Clear() => this.Take((Clip) => !Clip.pinned)

	/**
	 * Puts copies back at their place in time: what was removed, or what the
	 * disk held. Copies of one moment keep the order they had.
	 * @param {Array} Clips
	 */
	Restore(Clips) {
		if !Clips.Length
			return
		All := this.Clips.Clone()
		for Clip in Clips {
			this.LastId := Max(this.LastId, Clip.id)
			All.Push(Clip)
			this.ChangeFn.Call(Clip)
		}
		; Sort orders lines of text: the time, the last first, then the place.
		Lines := ""
		for Index, Clip in All
			Lines .= (Index == 1 ? "" : "`n") . Format("{:020}{:010}", CLIPBOARD_HISTORY_FOREVER - Clip.at, Index)
		Sorted := []
		loop parse Sort(Lines), "`n"
			Sorted.Push(All[Integer(SubStr(A_LoopField, 21))])
		this.Clips := Sorted
	}
}
