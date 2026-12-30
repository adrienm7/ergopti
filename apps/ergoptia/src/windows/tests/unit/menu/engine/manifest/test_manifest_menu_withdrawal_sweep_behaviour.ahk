; tests/unit/menu/engine/manifest/test_manifest_menu_withdrawal_sweep_behaviour.ahk

; ==============================================================================
; MODULE: Manifest Menu Withdrawal Sweep Tests
; DESCRIPTION:
; A caption receipt, a declared parent, a numbered command, a parent
; replacement and an extension menu check their declaration and their owners
; again after each step that could move them. Each sweep withdraws one source
; at every look the renderer takes and accepts it unseen only at the very end,
; when nothing is left to read.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Sweeper =======
; ==========================
; ==========================

; Runs Body, applying Change just before its look number At; Looks receives the
; count of looks. A look is any intrinsic own-property or class inspection.
_MMWS_At(At, Change, Body, &Looks) {
	Invoke := Func.Prototype.Call, Seen := {N: 0, Off: false}
	Watch(Self, Params*) {
		if !Seen.Off {
			Seen.N += 1
			if Seen.N == At {
				Seen.Off := true
				Change()
				Seen.Off := false
			}
		}
		return Invoke.Call(Self, Params*)
	}
	Ports := [Object.Prototype.HasOwnProp, ObjGetBase]
	for Port in Ports
		Port.DefineProp("Call", {Call: Watch})
	try return Body()
	finally {
		for Port in Ports
			Port.DeleteProp("Call")
		Looks := Seen.N
	}
}

; What Body answers when Change lands on one look: refused, thrown, admitted.
_MMWS_Letter(At, Change, Undo, Body) {
	try Answer := _MMWS_At(At, Change, Body, &Looks)
	catch
		return "t"
	finally Undo()
	return IsObject(Answer) ? "A" : Answer == 0 && Answer is Integer ? "r" : "?"
}

; Asserts the run of answers over every Step-th look, one letter per stretch of
; equal answers, and that at most Unseen looks at the end miss the change.
_MMWS_Holds(Why, Moves, Body, Shape, Unseen, Step := 1) {
	Change := Moves[1], Undo := Moves[2]
	_MMWS_At(0, () => 0, Body, &Total)
	Letters := "", Tail := 0, At := Total
	while At >= 1 {
		Letter := _MMWS_Letter(At, Change, Undo, Body)
		if Letter != SubStr(Letters, 1, 1)
			Letters := Letter . Letters
		if Letters == "A"
			Tail := Total - At + 1
		At -= Step
	}
	AssertEqual(Shape, Letters, Why)
	AssertTrue(Tail <= Unseen, Why . ": " . Tail . " looks miss the change, " . Unseen . " may")
}

_MMWS_Wrapped(Owner) {
	return [() => _MMXC_Wrap(Owner), () => Owner.DeleteProp("Call")]
}

; Replaces, or removes when Value is unset, one field for the time of a sweep.
_MMWS_Field(Holder, Name, Value := unset) {
	Kept := Holder[Name]
	Take := IsSet(Value) ? () => Holder[Name] := Value : () => Holder.Delete(Name)
	return [Take, () => Holder[Name] := Kept]
}

; The ways the shared root itself can move.
_MMWS_Roots(Root) {
	return Map("tagged", [() => Root.Extra := 1, () => Root.DeleteProp("Extra")],
		"reclassed", [() => Root.Base := MMXCMap.Prototype, () => Root.Base := Map.Prototype],
		"reloaded", [() => _MM_Swap(Root.Clone()), () => _MM_Swap(Root)])
}





; ====================================
; ====================================
; ======= 2/ Personal Captions =======
; ====================================
; ====================================

_MMWS_Policies(Root, Child) {
	for Kind, Reader in Map("file", MenuRenderer_PersonalFileCaptionPolicy,
		"folder", MenuRenderer_PersonalFolderCaptionPolicy) {
		Key := "hotstring_personal_" . Kind . "_caption", Roots := _MMWS_Roots(Root)
		_MMWS_Holds(Kind . " tagged", Roots["tagged"], Reader, "rA", 1)
		_MMWS_Holds(Kind . " reclassed", Roots["reclassed"], Reader, "rA", 1)
		_MMWS_Holds(Kind . " undeclared", _MMWS_Field(Root, Key), Reader, "rA", 1)
		_MMWS_Holds(Kind . " guard", _MMWS_Wrapped(_MR_DeclaredParentCallable), Reader, "rA", 9)
	}
}
Test("withdrawal sweep: a personal caption receipt is taken from one unmoved declaration",
	() => _MMPP_With(_MMWS_Policies))

; Both personal parents share every check but their own owner and formats.
_MMWS_Parents(Root, Child) {
	Cases := Map(
		"file", [MenuRenderer_PersonalFileParentRow, MenuRenderer_PersonalFileCaptionPolicy(),
			["a", "2", Child], "format"],
		"folder", [MenuRenderer_PersonalFolderParentRow, MenuRenderer_PersonalFolderCaptionPolicy(),
			[1, "d", "3", Child], "nonpositive_format"])
	for Kind, Entry in Cases {
		Parent := Entry[1], Receipt := Entry[2], Values := Entry[3], Policy := Receipt["policy"]
		Key := "hotstring_personal_" . Kind . "_caption"
		Draw := () => Parent(Receipt, Values*)
		for Name, Moves in _MMWS_Roots(Root)
			_MMWS_Holds(Kind . " " . Name, Moves, Draw, "rA", 2)
		_MMWS_Holds(Kind . " undeclared", _MMWS_Field(Root, Key), Draw, "rA", 1)
		_MMWS_Holds(Kind . " redeclared", _MMWS_Field(Root, Key, Policy.Clone()), Draw, "rA", 1)
		_MMWS_Holds(Kind . " reformatted", _MMWS_Field(Policy, Entry[4], "%s."), Draw, "r", 0)
		Unseen := 7
		for Owner in [_MR_DeclaredParentCallable, Parent, _MR_CaptionValues, _MR_GetManifestRoot,
			_MM_GetManifestRoot, _MR_ReasonedGroupCurrent]
			_MMWS_Holds(Kind . " owner " . Owner.Name, _MMWS_Wrapped(Owner), Draw, "rA", Unseen--)
		for Port in ["parent", "formatter", "loader", "current"]
			_MMWS_Holds(Kind . " foreign " . Port, _MMWS_Field(Receipt, Port, (*) => 1), Draw, "rA", 7)
		_MMWS_Holds(Kind . " foreign root_reader", _MMWS_Field(Receipt, "root_reader", (*) => 1), Draw, "rA", 2)
	}
}
Test("withdrawal sweep: a personal parent is refused whenever its source moves while it is drawn",
	() => _MMPP_With(_MMWS_Parents))





; ===========================================
; ===========================================
; ======= 3/ Declared Parents, Counts =======
; ===========================================
; ===========================================

_MMWS_Receiver(Root) {
	Item := Map("type", "group", "id", "g", "i18n", "k.title", "checked_when", ["on"], "disabled_when", ["on"])
	Rows := [Item], Root["m"] := Rows, Child := Menu(), Read := () => 1, Getters := Map("on", Read)
	Receive := MenuRenderer_GroupReceiver("m", "g")
	Draw() => Receive.Call(Child, Getters)
	_MMWS_Holds("owner before the receiver", _MMWS_Wrapped(MenuRenderer_GroupRow),
		() => MenuRenderer_GroupReceiver("m", "g"), "r", 0)
	_MMWS_Holds("owner", _MMWS_Wrapped(MenuRenderer_GroupRow), Draw, "rA", 6)
	_MMWS_Holds("reader", _MMWS_Wrapped(Read), Draw, "r", 0)
	_MMWS_Holds("reader replaced", _MMWS_Field(Getters, "on", () => 0), Draw, "ArA", 1)
	_MMWS_Holds("reader removed", _MMWS_Field(Getters, "on"), Draw, "ArA", 1)
	_MMWS_Holds("reloaded", _MMWS_Roots(Root)["reloaded"], Draw, "rA", 6)
	_MMWS_Holds("redeclared", _MMWS_Field(Root, "m", Rows.Clone()), Draw, "rA", 6)
	_MMWS_Holds("renamed", _MMWS_Field(Item, "i18n", "k.a"), Draw, "rA", 2)
	_MMWS_Holds("tagged rows", [() => Rows.Extra := 1, () => Rows.DeleteProp("Extra")], Draw, "rA", 5)
}
Test("withdrawal sweep: a declared parent is refused whenever its source moves while it is read",
	() => _MMFX_With(Map(), _MMFX_Strings(), _MMWS_Receiver))

_MMWS_Count(Root) {
	Item := _MMPC_Counted(_MMPC_Policy()), Total := () => 2, Present := () => 1
	Getters := Map("total", Total, "present", Present)
	Read() {
		Answer := _MR_ReadTranslatedCountCaption(Item, Getters, &Caption)
		return Answer == 1 ? Item : Answer
	}
	_MMWS_Holds("total rewrapped", _MMWS_Wrapped(Total), Read, "rA", 1)
	_MMWS_Holds("present rewrapped", _MMWS_Wrapped(Present), Read, "r", 0)
	_MMWS_Holds("total replaced", _MMWS_Field(Getters, "total", () => 2), Read, "ArA", 2)
	_MMWS_Holds("present replaced", _MMWS_Field(Getters, "present", () => 1), Read, "ArA", 2)
}
Test("withdrawal sweep: a counted caption is refused whenever one of its readers moves",
	() => _MMFX_With(Map(), _MMFX_Strings(), _MMWS_Count))





; ===================================
; ===================================
; ======= 4/ Numbered Command =======
; ===================================
; ===================================

; The declaration, the ports and the rows a numbered command was admitted with.
_MMWS_NumberedMoves(Root, Item, Commands, Getters) {
	Moves := _MMWS_Roots(Root), Rows := Root["m"]
	Moves["redeclared"] := _MMWS_Field(Root, "m", Rows.Clone())
	Moves["undeclared"] := _MMWS_Field(Root, "m")
	Moves["replaced row"] := _MMWS_Field(Rows, 1, Item.Clone())
	Moves["renamed"] := _MMWS_Field(Item, "i18n", "k.slot")
	Moves["other command"] := _MMWS_Field(Commands, "c", (*) => 1)
	Moves["other reader"] := _MMWS_Field(Getters, "n", () => "5")
	return Moves
}

_MMWS_Numbered(Root) {
	Item := Map("type", "command", "id", "c", "i18n", "k.numbered", "caption_format", "numbered", "caption_getter", "n")
	Read := () => "4", Commands := Map("c", (*) => 0), Getters := Map("n", Read), Root["m"] := [Item]
	Cohort := _MR_NumberedCommandCohort(Item, "m", Commands, Getters)
	Admit() => _MR_NumberedCommandCohort(Item, "m", Commands, Getters)
	Current() => _MR_NumberedCommandCurrent(Cohort) == 1 ? Cohort : _MR_NumberedCommandCurrent(Cohort)
	State() => _MR_ReadNumberedCommandState(Cohort, Read) == "4" ? Cohort : "another number"
	Unseen := Map("tagged", 6, "reclassed", 6, "other command", 3, "renamed", 4, "other reader", 1)
	; What moves before the snapshot is simply the declaration admitted.
	Early := Map("reloaded", "Ar", "redeclared", "Ar", "other command", "ArA", "renamed", "ArA", "other reader", "ArA")
	for Name, Moves in _MMWS_NumberedMoves(Root, Item, Commands, Getters) {
		Left := Unseen.Get(Name, 0), Shape := Left ? "rA" : "r"
		_MMWS_Holds("cohort " . Name, Moves, Admit, Early.Get(Name, Shape), Left)
		_MMWS_Holds("current " . Name, Moves, Current, Shape, Left)
		_MMWS_Holds("state " . Name, Moves, State, Left ? "tA" : "t", Left)
	}
}
Test("withdrawal sweep: a numbered command is refused whenever its declaration or ports move",
	() => _MMFX_With(Map(), _MMFX_Strings(), _MMWS_Numbered))

_MMWS_NumberedOwners(Root) {
	Item := Map("type", "command", "id", "c", "i18n", "k.numbered", "caption_format", "numbered", "caption_getter", "n")
	Read := () => "4", Commands := Map("c", (*) => 0), Getters := Map("n", Read), Root["m"] := [Item]
	Cohort := _MR_NumberedCommandCohort(Item, "m", Commands, Getters)
	Admit() => _MR_NumberedCommandCohort(Item, "m", Commands, Getters)
	State() => _MR_ReadNumberedCommandState(Cohort, Read) == "4" ? Cohort : "another number"
	Unseen := 24
	for Owner in [_MR_GetManifestRoot, _MR_GetMenuDef, _MR_FindItemById, _MR_ReasonedGroupSnapshot,
		_MR_ReasonedGroupCurrent, _MR_FrameReceiptCallablesCurrent, _MR_DeclaredParentCallable,
		_MR_CommandRowData, _MR_ReadNumberedCaption, _MR_RenderRows, _MR_NumberedCommandCurrent,
		_MR_ReadNumberedCommandState, _MR_RenderCommand, _MR_NumberedCommandCohort,
		_MM_GetManifestRoot, _MR_Get, _MR_IsForAhk, _MR_IsForPlatform] {
		_MMWS_Holds("cohort without " . Owner.Name, _MMWS_Wrapped(Owner), Admit, "rA", Unseen)
		_MMWS_Holds("state without " . Owner.Name, _MMWS_Wrapped(Owner), State, "tA", Unseen--)
	}
}
Test("withdrawal sweep: a numbered command is refused whenever one of its owners is rewrapped",
	() => _MMFX_With(Map(), _MMFX_Strings(), _MMWS_NumberedOwners))

_MMWS_NumberedDraw(Root) {
	Item := Map("type", "command", "id", "c", "i18n", "k.numbered", "caption_format", "numbered", "caption_getter", "n")
	Commands := Map("c", (*) => 0), Getters := Map("n", () => "4"), Root["m"] := [Item]
	Target := Menu()
	Draw() {
		Answer := _MR_RenderCommand(Target, Item, "m", Commands, Getters)
		Drawn := TrayMenuItemCount(Target)
		Target.Delete(), MenuDispatcher_PruneMenu(Target)
		return !(Answer is Integer) || Answer != Drawn ? "mixed" : Drawn ? Target : 0
	}
	; The two looks beyond the last check belong to the drawing itself.
	Unseen := Map("tagged", 9, "reclassed", 9, "other command", 6, "renamed", 7, "other reader", 4)
	Early := ["reloaded", "redeclared", "other command", "renamed", "other reader"]
	for Name, Moves in _MMWS_NumberedMoves(Root, Item, Commands, Getters) {
		Shape := "rA"
		for Admitted in Early
			Shape := Admitted == Name ? "ArA" : Shape
		_MMWS_Holds("drawn " . Name, Moves, Draw, Shape, Unseen.Get(Name, 3))
	}
	for Owner in [_MR_NumberedCommandCohort, _MR_NumberedCommandCurrent]
		_MMWS_Holds("drawn without " . Owner.Name, _MMWS_Wrapped(Owner), Draw, "rA", 17)
}
Test("withdrawal sweep: nothing is drawn of a numbered command whose source moved",
	() => _MMFX_With(Map(), _MMFX_Strings(), _MMWS_NumberedDraw))

_MMWS_NoTarget() {
	Replace(Target, Previous) {
		Answer := _MMWS_At(0, () => 0, () => MenuRenderer_GroupReplacement(Target, "m", "g", Previous), &Looks)
		return Answer . " after " . Looks
	}
	AssertEqual("0 after 0", Replace({}, Menu()))
	AssertEqual("0 after 0", Replace(Menu(), {}))
}
Test("withdrawal sweep: a replacement without two menus is refused before any owner is checked", _MMWS_NoTarget)
