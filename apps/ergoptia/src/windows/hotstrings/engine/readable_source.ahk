; hotstrings/engine/readable_source.ahk

; ==============================================================================
; MODULE: What Can Be Read of a Damaged Hotstring File
; DESCRIPTION:
; A line that TOML refuses, in a hotstring file of the user's own, costs that line
; alone: every reader is given the file with it left blank, and one notice names
; the file and the line. The file itself is never changed. readable_source.lua
; holds the same rule for macOS and Linux.
;
; FEATURES & RATIONALE:
; 1. The parser stops at the first line it refuses. The reading goes on after it,
;    under the header of its section, so a file is read about once however many
;    lines are damaged; a last reading of the whole finds what two parts repeat.
; 2. A line left out is left blank: the others keep the number a text editor shows.
; 3. A file the program ships is read as it is: a fault there is a broken
;    installation, and the user is not sent to correct it.
; ==============================================================================

#Requires AutoHotkey v2.0

class HotstringReadableSource {
	; Path → the lines last told, so that a reload does not repeat them.
	static told := Map()

	/**
	 * Whether a hotstring file is one of the program's own.
	 * @param {String} Path
	 * @returns {Boolean}
	 */
	static IsShipped(Path) {
		global _SharedDir, _ExtensionsDir
		Wanted := FileReadActivityKey(Path)
		; The layouts the program ships carry an extension of their own.
		for Root in [_SharedDir, _ExtensionsDir, LayoutRegistry_BundledDir()] {
			if InStr(Wanted, RTrim(FileReadActivityKey(Root), "\") . "\") == 1
				return true
		}
		return false
	}

	/**
	 * What the readers that register a hotstring file are given. The lines left out of
	 * a file of the user's own are told.
	 * @param {String} Path
	 * @param {String} Content The file's text.
	 * @returns {String}
	 */
	static TextOf(Path, Content) {
		if Content == "" || this.IsShipped(Path)
			return Content
		Readable := this.Read(Content)
		this.Tell(Path, Readable.lines)
		return Readable.text
	}

	/**
	 * Splits a text into what reads and the numbers of the lines that do not.
	 * @param {String} Content
	 * @returns {Object} text and lines: Content itself and no line when all of it
	 *   reads; document, records and physical: the readable text parsed, document 0
	 *   when even that is refused; exact: whether they describe Content itself.
	 */
	static Read(Content) {
		static Memo := []
		for Entry in Memo
			if Entry.source == Content
				return Entry.answer
		Answer := this.Split(Content)
		Memo.Push({ source: Content, answer: Answer })
		if Memo.Length > PersonalFileReadableTextsKept()
			Memo.RemoveAt(1)
		return Answer
	}

	static Split(Content) {
		Content := TOML_VisibleNuls(Content)
		Mark := SubStr(Content, 1, 1) == Chr(0xFEFF) ? Chr(0xFEFF) : ""
		Plain := StrReplace(TOML_LoneReturnsAsLineFeeds(SubStr(Content, StrLen(Mark) + 1)), "`r`n", "`n")
		; The names the editor writes beside a section's settings are no damage.
		Joined := this.QuotedNames(_PersonalTomlJoinNames(Plain, &Origins))
		Parsed := this.Parse(Joined)
		if !Parsed.faults.Length
			return this.Answer(Content, [], Parsed, Joined == Plain)
		Rows := StrSplit(Joined, "`n"), Lines := StrSplit(Plain, "`n"), LeftOut := Map(), Numbers := []
		for Position in this.LeaveOut(Rows)
			Lines[Origins[Position]] := "", LeftOut[Origins[Position]] := true
		for LineNumber in LeftOut
			Numbers.Push(LineNumber)
		return this.Answer(Mark . ArrayJoin(Lines, "`n"), Numbers, this.Parse(ArrayJoin(Rows, "`n")), false)
	}

	/**
	 * The section names the readers take as they are written, « [[Équipe d'été]] »,
	 * put between quotes: TOML refuses them bare, and they are no damage.
	 * @param {String} Text
	 * @returns {String} The same lines; Text itself when no name needs it.
	 */
	static QuotedNames(Text) {
		global HS_TOML_SECTION_HEADER_PATTERN
		Rows := StrSplit(Text, "`n"), Changed := false
		for Position, Row in Rows {
			Header := TOML_StripInlineComment(Trim(Row, " `t"))
			if SubStr(Header, 1, 1) != "[" || !RegExMatch(Header, HS_TOML_SECTION_HEADER_PATTERN, &Name)
				continue
			try TOML_ParseKeyPath(Trim(Name[1]), true)
			catch {
				Quoted := '"' . TOML_EscapeBasicStringContents(Trim(Name[1])) . '"'
				Rows[Position] := SubStr(Header, 1, 2) == "[[" ? "[[" . Quoted . "]]" : "[" . Quoted . "]"
				Changed := true
			}
		}
		return Changed ? ArrayJoin(Rows, "`n") : Text
	}

	static Answer(Text, Numbers, Parsed, Exact) {
		return { text: Text, lines: Numbers, document: Parsed.faults.Length ? 0 : Parsed.document,
			records: Parsed.records, physical: Parsed.physical, exact: Exact }
	}

	/**
	 * Blanks the lines TOML refuses.
	 * @param {Array} Lines Changed in place.
	 * @returns {Array} The positions of the lines blanked.
	 */
	static LeaveOut(Lines) {
		LeftOut := [], Start := 1, Header := ""
		while Start <= Lines.Length {
			Parsed := this.Parse(Header . "`n" . this.Joined(Lines, Start))
			if !Parsed.faults.Length
				break
			for Fault in Parsed.faults {
				; The header of the section is the first line of what was read.
				Position := Start + Fault - 2
				Lines[Position] := "", LeftOut.Push(Position)
			}
			Header := Parsed.header || Header, Start := Position + 1
		}
		; What two parts of the file repeat; each reading leaves a line out, so it ends.
		while (Faults := this.Parse(this.Joined(Lines, 1)).faults).Length {
			for Position in Faults
				Lines[Position] := "", LeftOut.Push(Position)
		}
		return LeftOut
	}

	static Joined(Lines, Start) {
		Text := ""
		loop Lines.Length - Start + 1
			Text .= (A_Index == 1 ? "" : "`n") . Lines[Start + A_Index - 1]
		return Text
	}

	/**
	 * Parses a text and numbers the lines TOML refuses, up to the one that stops the
	 * reader.
	 * @param {String} Text
	 * @returns {Object} document, records and physical as TOML_ParseHotstringDocument
	 *   gives them; faults, line numbers in Text; header, the last section header read.
	 */
	static Parse(Text) {
		Records := [], Physical := [], Faults := [], Line := 1, Header := "", Document := 0
		; A refused text still leaves in Physical the records read before the fault.
		try Document := TOML_ParseHotstringDocument(Text, &Records, &Physical)
		Assigned := 0
		for Row in Physical {
			if Row.Kind == "opaque" || (Row.Kind == "assignment" && !this.HasValue(Records[++Assigned]))
				Faults.Push(Line)
			else if Row.Kind == "header"
				Header := Trim(Row.Text, " `t`r`n")
			StrReplace(Row.Text, "`n", , , &Breaks)
			Line += Breaks
		}
		if !IsObject(Document)
			Faults.Push(Line)
		return { document: Document, records: Records, physical: Physical, faults: Faults, header: Header }
	}

	/**
	 * Whether an assignment has a value TOML knows. The reader keeps any bare text:
	 * « "x" = » cut short, or « "x" = by the way » without its quotes. It also keeps
	 * the character a NUL was made (TOML_VisibleNuls), which nothing should type.
	 */
	static HasValue(Record) {
		if InStr(ArrayJoin(Record.Path, "") . Record.Raw, TOML_VisibleNuls(Chr(0)), true)
			return false
		return !(Record.Value is String)
			|| RegExMatch(Record.Raw, PersonalFileValuePattern()) > 0
	}

	/**
	 * Says once which lines of a file are left out, never what they hold; a file
	 * repaired since then is told again when it is damaged anew.
	 * @param {String} Path
	 * @param {Array} Lines
	 */
	static Tell(Path, Lines) {
		List := ""
		for LineNumber in Lines {
			if A_Index > PersonalFileDamagedLinesTold() {
				List .= ", …"
				break
			}
			List .= (List == "" ? "" : ", ") . LineNumber
		}
		if List == "" {
			if this.told.Has(Path)
				this.told.Delete(Path)
			return
		}
		if this.told.Get(Path, "") == List
			return
		this.told[Path] := List
		LoggerError("PersonalHotstrings", PersonalFileDamagedLinesLog(), List)
		SplitPath Path, &Name
		NotifierSend(StrReplace(StrReplace(t("dialog.hotstrings.lines_left_out"), "{1}", Name), "{2}", List),
			Map("level", "warning"))
	}
}
