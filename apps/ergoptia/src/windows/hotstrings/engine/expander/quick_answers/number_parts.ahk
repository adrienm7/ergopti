; hotstrings/engine/expander/quick_answers/number_parts.ahk

; ==============================================================================
; MODULE: What a Question About Numbers Holds (AutoHotkey port)
; DESCRIPTION:
; The numbers, the codes, the bases and the marks of a question, each with what stands
; before and after it. A port of
; common/hotstrings/engine/matcher/answers/quick_answers/number_parts.lua.
; ==============================================================================

#Requires AutoHotkey v2.0

; What a question holds, each number joined with its percent and its money: Numbers, Codes,
; Bases and Percent, each { At, Before, After, Value, … } with the kinds around it.
class _QuickNumberParts {
	; @param IsPercentFirst {Boolean} Whether the language writes « %20 ».
	__New(Items, IsPercentFirst) {
		this.Parts := [], this.Numbers := [], this.Codes := [], this.Bases := [], this.Percent := 0, this.Marks := Map()
		this.IsUnsure := false
		for Item in Items {
			IsBeforeNumber := A_Index < Items.Length && Items[A_Index + 1].Kind == "number"
			if (Item.Kind == "number")
				this.AddNumber(Item)
			else if !this.TakeAfter(Item, IsPercentFirst && IsBeforeNumber)
				this.Parts.Push({ Kind: Item.Kind, Value: Item.HasOwnProp("Value") ? Item.Value : 0, Code: Item.HasOwnProp("Code") ? Item.Code : 0,
					Typed: "", Sign: Item.HasOwnProp("Sign") ? Item.Sign : "", IsSignFirst: false, IsPercent: false })
		}
		for Part in this.Parts
			this.Sort(Part, A_Index)
	}

	; Adds a number with the sign that stands before it, its money or its percent.
	AddNumber(Item) {
		Number := { Kind: "number", Value: Item.Value, Code: 0, Typed: Item.Typed, Sign: "", IsSignFirst: false, IsPercent: false }
		Before := this.Parts.Length ? this.Parts[this.Parts.Length] : 0
		if (Before && (Before.Kind == "money" || Before.Kind == "percent")) {
			this.Parts.Pop()
			if (Before.Kind == "money")
				Number.Sign := Before.Sign, Number.IsSignFirst := true
			else
				Number.IsPercent := true
		}
		this.Parts.Push(Number)
	}

	; Whether the number before takes the sign that follows it.
	TakeAfter(Item, IsOfNext) {
		Number := this.Parts.Length ? this.Parts[this.Parts.Length] : 0
		if (!Number || Number.Kind != "number")
			return false
		if (Item.Kind == "money" && Number.Sign == "") {
			Number.Sign := Item.Sign
			return true
		}
		if (Item.Kind != "percent" || Number.IsPercent || IsOfNext)
			return false
		return Number.IsPercent := true
	}

	KindAt(At) => At >= 1 && At <= this.Parts.Length ? this.Parts[At].Kind : ""

	Sort(Part, At) {
		Part.At := At, Part.Before := this.KindAt(At - 1), Part.After := this.KindAt(At + 1)
		if Part.IsPercent {
			this.IsUnsure := this.IsUnsure || this.Percent != 0
			this.Percent := Part
		} else if (Part.Kind == "number")
			this.Numbers.Push(Part)
		else if (Part.Kind == "code")
			this.Codes.Push(Part)
		else if (Part.Kind == "base")
			this.Bases.Push(Part)
		else
			this.Marks[Part.Kind] := true
	}

	Has(Kind) => this.Marks.Has(Kind)

	; Whether the question holds so many numbers and codes, and no mark but these.
	HoldsOnly(Numbers, Codes, Kinds*) {
		if (this.Numbers.Length != Numbers || this.Codes.Length != Codes)
			return false
		Left := this.Marks.Count - (this.Has("link") ? 1 : 0)
		for Kind in Kinds
			Left -= this.Has(Kind) ? 1 : 0
		return Left == 0
	}

	; The place of the first mark of a kind, 0 for none, and whether a word says it is asked for.
	MarkAt(Kind, &IsAsked) {
		for Part in this.Parts {
			if (Part.Kind == Kind) {
				Before := this.KindAt(A_Index - 1)
				IsAsked := Before == "link" || Before == "to"
				return A_Index
			}
		}
		return IsAsked := false
	}

	; The values of the two numbers in the order the question gives them a part in.
	; @param Kind {String} The mark before the one that goes second.
	InOrder(Kind, &Second) {
		First := this.Numbers[1], Last := this.Numbers[2]
		IsTurned := First.Before == Kind && Last.Before != Kind
		Second := IsTurned ? First.Value : Last.Value
		return IsTurned ? Last.Value : First.Value
	}
}
