; tests/fixtures/spotlight_recorded_natives.ahk

; ==============================================================================
; MODULE: Recorded Spotlight Native Boundaries
; DESCRIPTION:
; Doubles of the native calls under the mouse highlight, shared by the in-suite
; tests of its ownership and by the private child that runs the whole highlight:
; each records what it is asked and can refuse one named step.
; ==============================================================================

#Requires AutoHotkey v2.0

; Replaces static methods of Owner by Calls (name -> function without the
; class argument); returns the function that puts the originals back.
_SPSS_Patch(Owner, Calls) {
	Saved := Map()
	for Name, Fn in Calls {
		Saved[Name] := Owner.GetOwnPropDesc(Name)
		Owner.DefineProp(Name, { Call: _SPSS_WithoutClass.Bind(Fn) })
	}
	return _SPSS_Restore.Bind(Owner, Saved)
}
_SPSS_WithoutClass(Fn, Owner, Arguments*) => Fn(Arguments*)
_SPSS_Restore(Owner, Saved) {
	for Name, Description in Saved
		Owner.DefineProp(Name, Description)
}

; A native boundary that records its calls; FailAt names the one that refuses.
class _SPSS_Native {
	__New(FailAt := "", Throws := false) {
		this.FailAt := FailAt, this.Throws := Throws, this.Events := []
	}
	Do(Text, Good, Bad) {
		this.Events.Push(Text)
		if (this.FailAt != Text)
			return Good
		if this.Throws
			throw Error("native failure")
		return Bad
	}
	Text() => ArrayJoin(this.Events, " ")
	LoadModule() => this.Do("load", 61, 0)
	Startup(&Token) {
		Token := this.FailAt == "no token" ? 0 : 62
		return this.Do("startup", 0, 3)
	}
	DestroyWindow(Hwnd) => this.Do("destroy:" . Hwnd, true, false)
	Shutdown(Token) => this.Do("shutdown:" . Token, true, false)
	FreeModule(Module) => this.Do("free:" . Module, true, false)
	Arm() => this.Do("arm", 0, 0)
	Stop() => this.Do("stop", 0, 0)
}

_SPSS_Refusal(Action) {
	try Action()
	catch as Err
		return Err.Message
	return ""
}

; Runs Body with no cleanup left by earlier highlights.
_SPSS_NoDebt(Body) {
	global _SpotlightSessionCleanupDebt, _SpotlightPaintCleanupDebt, _GRBitmapCleanupDebt
	Saved := [_SpotlightSessionCleanupDebt, _SpotlightPaintCleanupDebt, _GRBitmapCleanupDebt]
	_SpotlightSessionCleanupDebt := [], _SpotlightPaintCleanupDebt := [], _GRBitmapCleanupDebt := []
	try Body()
	finally _SpotlightSessionCleanupDebt := Saved[1], _SpotlightPaintCleanupDebt := Saved[2], _GRBitmapCleanupDebt := Saved[3]
}

; A paint boundary that records colours and rectangles.
class _SPSS_Paint {
	__New(FailAt := "") {
		this.FailAt := FailAt, this.Events := []
	}
	Do(Name, Text := "") => (this.Events.Push(Name . Text), this.FailAt == Name ? 7 : 0)
	CreateBrush(Color, &Brush) => (Brush := this.FailAt == "null brush" ? 0 : 51, this.Do("brush", Format(" {1:08X}", Color)))
	DeleteBrush(Brush) => this.Do("delete brush")
	FillEllipse(Graphics, Brush, X, Y, W, H) => this.Do("fill ellipse", _SPSS_Rect(Graphics, Brush, X, Y, W, H))
	FillRectangle(Graphics, Brush, X, Y, W, H) => this.Do("fill", _SPSS_Rect(Graphics, Brush, X, Y, W, H))
	CreatePen(Color, Width, &Pen) => (Pen := this.FailAt == "null pen" ? 0 : 52, this.Do("pen", Format(" {1:08X}/{2}", Color, Width)))
	DeletePen(Pen) => this.Do("delete pen")
	DrawEllipse(Graphics, Pen, X, Y, W, H) => this.Do("draw ellipse", _SPSS_Rect(Graphics, Pen, X, Y, W, H))
	DrawRectangle(Graphics, Pen, X, Y, W, H) => this.Do("draw", _SPSS_Rect(Graphics, Pen, X, Y, W, H))
}
_SPSS_Rect(Graphics, Tool, X, Y, W, H) => Format(" {1}/{2} {3:g},{4:g},{5:g},{6:g}", Graphics, Tool, X, Y, W, H)
