; metrics/engine/privacy/text_migration_sql.ahk

; ==============================================================================
; MODULE: Ledger Statement Parser (AutoHotkey)
; DESCRIPTION:
; Cuts data.sql into its statements and reads the typed rows out of them, for the
; rewrite of the ledger (text_migration.ahk) and the check of its result
; (text_migration_check.ahk). Every function is pure: text in, positions out.
; ==============================================================================

; Returns the position of the `;` that ends the first statement in `s`, or 0
; when `s` does not contain a complete one yet.
; Quoting is tracked because the typed text this ledger carries can contain a
; semicolon, a double-dash, or an escaped quote - splitting on a bare `;` would
; cut a statement in half and corrupt the row.
_KL_Mig_StatementEnd(s) {
		i := 1
		while RegExMatch(s, "['/;\-]", &Found, i) {
				i := Found.Pos[0]
				c := Found[0]
				if (c = ";")
						return i
				if (c = "'") {
						i := _KL_Mig_LiteralEnd(s, i)
						if !i
								return 0
						continue
				}
				; A -- comment runs to end of line. It is copied through like everything
				; else, but its content must not be parsed: a comment holding an odd
				; number of quotes would otherwise flip the literal state for the rest of
				; the file.
				if (c = "-" && SubStr(s, i + 1, 1) = "-") {
						nl := InStr(s, "`n", , i)
						if (!nl)
								return 0
						i := nl + 1
						continue
				}
				if (c = "/" && SubStr(s, i + 1, 1) = "*") {
						closed := InStr(s, "*/", , i + 2)
						if !closed
								return 0
						i := closed + 2
						continue
				}
				i += 1
		}
		return 0
}

; Position after the string literal that opens at `start`, or 0 when it is cut.
; '' inside a literal is an escaped quote, not its end.
_KL_Mig_LiteralEnd(s, start) {
		quote := InStr(s, "'", true, start + 1)
		while (quote && SubStr(s, quote + 1, 1) = "'")
				quote := InStr(s, "'", true, quote + 2)
		return quote ? quote + 1 : 0
}

; Locate SQL tokens without allowing comment text to impersonate an INSERT.
; Possessive repetition prevents a long whitespace tail from backtracking.
_KL_Mig_StatementStart(s) {
		RegExMatch(s, "s)\A(?:[\x00\x09-\x0D\x20]++|--[^\n]*+(?:\n|\z)"
				. "|/\*(?:[^*]++|\*(?!/))*+(?:\*/|\z))*+", &Prefix)
		return Prefix.Len[0] + 1
}

; EOF may preserve comments and padding, but never an unconverted SQL fragment.
_KL_Mig_TailIsTrivia(s) {
		return _KL_Mig_StatementStart(s) > StrLen(s)
}

; Returns the position of the `)` closing the `(` at `openPos`, or 0.
_KL_Mig_MatchingParen(s, openPos) {
		i := openPos + 1
		depth := 1
		while RegExMatch(s, "['()]", &Found, i) {
				i := Found.Pos[0]
				if (Found[0] = "'") {
						i := _KL_Mig_LiteralEnd(s, i)
						if !i
								return 0
						continue
				}
				depth += Found[0] = "(" ? 1 : -1
				if (depth = 0)
						return i
				i += 1
		}
		return 0
}

; Splits a VALUES tuple body into its fields, keeping each one's exact text.
; Commas inside a quoted literal are part of the typed text, not separators.
_KL_Mig_SplitTuple(inner) {
		fields := []
		start := 1
		i := 1
		depth := 0
		while RegExMatch(inner, "['(),]", &Found, i) {
				i := Found.Pos[0]
				if (Found[0] = "'") {
						i := _KL_Mig_LiteralEnd(inner, i)
						if !i
								break
						continue
				}
				if (Found[0] = "(")
						depth += 1
				else if (Found[0] = ")")
						depth -= 1
				else if (depth = 0) {
						fields.Push(SubStr(inner, start, i - start))
						start := i + 1
				}
				i += 1
		}
		fields.Push(SubStr(inner, start))
		return fields
}

; 1-based index of `name` in a column-name list, or 0.
_KL_Mig_IndexOf(columns, name) {
		for index, column in columns {
				if (Trim(column) = name)
						return index
		}
		return 0
}

; Decodes only the quoted segments and control-byte joins emitted by SQLite_Q.
; Data resembling SQL stays inside its segment; arbitrary expressions are refused.
_KL_Mig_Unquote(literal) {
		if !(literal is String) || RegExMatch(literal, "[\x00\r]")
				throw ValueError("Migration requires a canonical SQLite text literal.")
		; Derive the two joins from their one production encoder. Each expression
		; is two empty quoted segments around the exact control-byte join.
		static nulExpression := SQLite_Q(Chr(0)), crExpression := SQLite_Q(Chr(13))
		static nulJoin := SubStr(nulExpression, 3, StrLen(nulExpression) - 4)
		static crJoin := SubStr(crExpression, 3, StrLen(crExpression) - 4)
		position := 1, length := StrLen(literal), value := ""
		loop {
				if (SubStr(literal, position, 1) != "'")
						throw ValueError("Migration requires a quoted SQLite text segment.")
				start := position + 1
				finish := InStr(literal, "'", true, start)
				; A doubled quote belongs to this segment, not to a control join.
				while finish && SubStr(literal, finish + 1, 1) = "'"
						finish := InStr(literal, "'", true, finish + 2)
				if !finish
						throw ValueError("Migration cannot decode an unfinished SQLite text segment.")
				value .= StrReplace(SubStr(literal, start, finish - start), "''", "'")
				position := finish + 1
				if position > length
						return value
				if (SubStr(literal, position, StrLen(nulJoin)) == nulJoin) {
						value .= Chr(0)
						position += StrLen(nulJoin)
				} else if (SubStr(literal, position, StrLen(crJoin)) == crJoin) {
						value .= Chr(13)
						position += StrLen(crJoin)
				} else {
						throw ValueError("Migration cannot decode an unsupported SQLite text expression.")
				}
		}
}

; Reads the row of a statement that inserts into a table this pass converts.
; @param Convertible Boolean False to read the row of any other table of events too.
; @return Object|Integer {table, columns, fields, valuesOpen, valuesClose}, 0 for
;   any other statement, or -1 for a row this parser does not understand.
_KL_Mig_ParseRow(sql, Convertible := true) {
		markerPos := _KL_Mig_StatementStart(sql)
		if !RegExMatch(SubStr(sql, markerPos, 64), "\A\Q" . KL_MIG_INSERT_PREFIX . "\E(events_\w+) ", &Head)
				|| (Convertible && !KL_MIG_TABLES.Has(Head[1]))
				return 0

		columnsOpen := InStr(sql, "(", , markerPos)
		if (!columnsOpen)
				return -1
		columnsClose := _KL_Mig_MatchingParen(sql, columnsOpen)
		if (!columnsClose)
				return -1
		columns := StrSplit(SubStr(sql, columnsOpen + 1, columnsClose - columnsOpen - 1), ",", " `t`r`n")

		valuesPos := InStr(sql, "VALUES", , columnsClose)
		if (!valuesPos)
				return -1
		valuesOpen := InStr(sql, "(", , valuesPos)
		if (!valuesOpen)
				return -1
		valuesClose := _KL_Mig_MatchingParen(sql, valuesOpen)
		if (!valuesClose)
				return -1

		fields := _KL_Mig_SplitTuple(SubStr(sql, valuesOpen + 1, valuesClose - valuesOpen - 1))
		; A tuple that does not line up with the column list is a statement this
		; parser does not understand. Rewriting it blind could put an envelope in the
		; wrong column, so the pass stops instead.
		if (fields.Length != columns.Length)
				return -1
		return {table: Head[1], columns: columns, fields: fields, valuesOpen: valuesOpen, valuesClose: valuesClose}
}
