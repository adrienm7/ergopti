; tests/fixtures/core/ui/page_look_body.ahk

; ==============================================================================
; MODULE: Look Of The Windows
; DESCRIPTION:
; Measures texts, dresses the windows of the pages in the colors of the system,
; passes each demand of the predictions to their bubble and names the folders of
; the driver, over stand-ins of Windows. Each call is refused or raises in turn.
; Argument: the report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Warn VarUnset, Off
#Include ..\stand_ins\references.ahk
#Include ..\stand_ins\stories.ahk

global Timers := [], Drawn := {Left: 1, Top: 2, Right: 40, Bottom: 20}, _TOOLTIP_FONT_NAME := "Font", _TooltipMeasureFontCache := Map(), UI_LLM_ACTIVE_PREFIX := "> ", UI_LLM_SLOT_PLACEHOLDER := "...", _VendorDir := "V:"
SetTimer(Fn, Period := "") => (Timers.Push(Fn), Story.Ask("timer", 1, Fn.Name . "," . Period))
DllCall(Name, Parts*) {
	DllCallRefuseUnsetReferences(Parts)
	static Usual := Map("GetDC", "screen", "CreateFontW", "font", "GetDeviceCaps", 96, "SelectObject", "old", "DwmSetWindowAttribute", 0, "SetWindowTheme", 0, "GetStockObject", "stock", "GetObjectW", 92)
	Name := RegExReplace(Name, ".*\\"), Given := ""
	; The theme class is given by its address, which changes per run: its text is told instead.
	if Name == "SetWindowTheme" and Parts[4]
		Parts[4] := StrGet(Parts[4])
	for Part in Parts
		Given .= (A_Index > 1 ? "," : "") . (Part is Buffer ? "<" . Part.Size . " " . NumGet(Part, 0, "Int") . ">" : Part)
	Answer := Story.Ask(Name, Usual.Get(Name, 1), Given)
	if Name == "DrawTextW"
		NumPut("Int", Drawn.Left, "Int", Drawn.Top, "Int", Drawn.Right, "Int", Drawn.Bottom, Parts[8])
	return Answer
}
RegRead(Path, Name, Default := "") => Story.Ask("registry", Default, Path . "," . Name)
FileExist(Path) => Story.Ask("exists", "A", Path)
EnvSet(Name, Value) => Story.Ask("environment", 1, Name . "=" . Value)
EnvGet(Name) => Story.Ask("variable", "C:\" . Name . "\", Name)
OnMessage(Number, Fn, Threads := "") => Story.Ask("listen", 1, Number . "," . Fn.Name . "," . Threads)
GuiFromHwnd(Hwnd) => Story.Ask("window of", Page.Known.Get(Hwnd, 0), Hwnd)
Ui_MsgBox(Text, Title, Options) => Story.Ask("box", 1, Text . "," . Title . "," . Options)
class Page {
	static Known := Map()
	__New(Hwnd, Kinds*) => (this.DefineProp("Hwnd", {value: Hwnd}), this.DefineProp("Kinds", {value: Kinds}), Page.Known[Hwnd] := this)
	BackColor {
		set => Story.Ask("back", 1, this.Hwnd . "=" . Value)
	}
	__Enum(Count) {
		Items := []
		for Kind in this.Kinds
			Items.Push(Label(Kind))
		return Items.__Enum(1)
	}
}
class Label {
	__New(Kind) => (this.Type := Kind, this.Hwnd := "h" . Kind)
	SetFont(Style) => Story.Ask("ink", 1, this.Type . "," . Style)
}
class WebView2 {
}
Replace(Function, By) => Function.DefineProp("Call", {call: (Self, Values*) => By(Values*)})
_TooltipGdiSelectSucceeded(Handle) => Handle != 0 && Handle != -1
#Include ..\..\..\..\_generated\app_dirs.ahk
#Include ..\..\..\..\core\ui\ui\tooltip\measure_gdi_ownership.ahk
#Include ..\..\..\..\core\ui\engine\webview\availability.ahk
#Include ..\..\..\..\core\ui\ui\tooltip\tooltip_llm.ahk
#Include ..\..\..\..\core\fs\engine\app_folders.ahk
#Include ..\..\..\..\core\logger\engine\file_read_activity.ahk
Replace(FontFamily_Painted, (Name) => "painted " . Name)

Shown(Value) {
	if Value is Map {
		Text := ""
		for Name, Item in Value
			Text .= (A_Index > 1 ? " " : "") . Name . "=" . Shown(Item)
		return "{" . Text . "}"
	}
	return IsObject(Value) ? Type(Value) : Value == "" ? "-" : Value
}
Fresh() {
	global _TooltipMeasureGdiCleanupDebt := [], _WebView_DressedWindows := Map(), Timers := [], Drawn := {Left: 1, Top: 2, Right: 40, Bottom: 20}
	Page.Known := Map(), State := _FileReadActivityState(), State.owners := Map(), State.paths := Map(), Critical("Off")
}
Run(Label, Work, Said := 0, Every := false, Kinds := [0, "raise"]) {
	Before() => (Fresh(), Shown(Work()) . (_TooltipMeasureGdiCleanupDebt.Length ? " owes " . _TooltipMeasureGdiCleanupDebt.Length : ""))
	Every ? Story.Each(Label, Before, Said, , Kinds) : Story.One(Label, Before, Said)
}

; Texts measured.
Native := _TooltipMeasureGdiNative
Run("screen", () => Native.GetScreenDC(), , true), Run("screen given back", () => Native.ReleaseScreenDC("d"), , true), Run("scale", () => Native.GetVerticalDpi("d"), , true), Run("font", () => Native.CreateFont(-13, "F"), , true), Run("font bold", () => Native.CreateFont(-13, "F", true)), Run("font deleted", () => Native.DeleteObject("f"), , true), Run("font chosen", () => Native.SelectObject("d", "f"), , true)
Sized(Text := "abc") => (Size := Buffer(8, 0), Done := Native.MeasureText("d", Text, Size), Done . " " . NumGet(Size, 0, "Int") . "x" . NumGet(Size, 4, "Int"))
Run("text", Sized, , true), Run("text of nothing", () => Sized("")), Run("receipt", () => _TooltipMeasureNewGdiReceipt())
Held(Given*) => (Receipt := Map(Given*), _TooltipMeasureGdiRelease(Receipt) . " " . Shown(Receipt))
Whole := ["screen_dc", "d", "old_font", "o", "font_selected", true, "uncached_font", "f"]
Run("let go", Held.Bind(Whole*), , true, [0, "raise", -1]), Run("let go of nothing", () => _TooltipMeasureGdiRelease(0)), Run("let go of a bare receipt", Held), Run("let go of a font alone", Held.Bind("uncached_font", "f"), , true), Run("let go of a screen alone", Held.Bind("screen_dc", "d"), , true)
Run("settle", () => _TooltipMeasureSettleGdiReceipt(Map(Whole*)), , true), Run("settle nothing", () => _TooltipMeasureSettleGdiReceipt(0))
Owing(Receipts*) {
	global _TooltipMeasureGdiCleanupDebt := Receipts
	return _TooltipMeasureDrainGdiDebt()
}
Run("debts", () => Owing(Map("screen_dc", "d1"), Map("screen_dc", "d2")), , true), Run("no debt", Owing)
Cached(Kept := Map(), Rest*) => _TooltipMeasureAcquireCachedFont(-13, "F", Kept, , Rest*) . " " . Shown(Kept)
Run("cached font", Cached, , true), Run("cached font bold", () => Cached(, true)), Run("cached font there", () => Cached(Map("-13|regular|F", "kept"))), Run("cached font there bold", () => Cached(Map("-13|bold|F", "kept"), true)), Run("cached font there of another kind", () => Cached(Map("-13|bold|F", "kept"))), Run("cached font without cache", () => Cached(0))

; Windows in the colors of the system.
Dressed(Rest*) => (WebView_DressWindow(Page(5, "Text", "Button", "Edit"), Rest*), _WebView_DressedWindows.Count)
Run("apps are dark", WebView_AppsAreDark, Map("registry1", 0)), Run("apps are light", WebView_AppsAreDark), Run("apps, asked otherwise", () => WebView_AppsAreDark((Rest*) => Story.Ask("mine", 0, Rest[1] . "," . Rest[2] . "," . Rest[3])))
Run("dress", Dressed, , true, [0, "raise", 5, -1]), Run("dress dark", () => Dressed(true)), Run("dress in the dark", Dressed, Map("registry1", 0)), Run("dress an older Windows", () => (Set("WEBVIEW_DARK_CAPTION_BUILD", "99.0"), Text := Dressed(), Set("WEBVIEW_DARK_CAPTION_BUILD", "10.0.19041"), Text)), Run("dress this very Windows", () => (Set("WEBVIEW_DARK_CAPTION_BUILD", A_OSVersion), Text := Dressed(), Set("WEBVIEW_DARK_CAPTION_BUILD", "10.0.19041"), Text))
Set(Name, Value) {
	global
	%Name% := Value
}
Run("watch", () => (WebView_WatchAppearance(), "watched"), , true), Run("watch no more", () => (WebView_StopWatchingAppearance(), "told"), , true)
Again(Rest*) => (Dressed(), WebView_DressWindow(Page(6)), Page.Known.Delete(6), Story.Trace := "", WebView_RefreshAppearance(Rest*) . " " . _WebView_DressedWindows.Count)
Run("dress again", Again), Run("dress again dark", () => Again(true)), Run("dress none again", WebView_RefreshAppearance)
Changed(Text) => (Kept := Buffer(StrPut(Text, "UTF-16")), StrPut(Text, Kept, "UTF-16"), Shown(_WebView_OnSettingChange(0, Kept.Ptr, 0, 0)))
Run("changed", () => Changed("ImmersiveColorSet"), , true), Run("changed otherwise", () => Changed("immersivecolorset")), Run("changed by nothing", () => Shown(_WebView_OnSettingChange(0, 0, 0, 0))), Run("changed, then followed", () => (Dressed(), Story.Trace := "", Shown(_WebView_FollowSystemChange()))), Run("changed, followed badly", () => Shown(_WebView_FollowSystemChange()), Map("environment1", Error("no variable")))

; Whether a page may open.
Run("browser version", WebView_RuntimeVersion, Map("registry1", "0.0.0.0", "registry2", "", "registry3", "88.0"), true), Run("browser of nowhere", WebView_RuntimeVersion)
for Version in ["", "87.0.664.8", "87.0.664.7", "88.0", "9.0"]
	Run("browser " . (Version || "of an unknown version"), ((V) => WebView_RuntimeIsRefused(() => V) . " " . WebView_UnavailableReason(() => V) . " " . WebView_RecoveryText(() => V) . " " . WebView_RequireAvailable("page", () => V)).Bind(Version))
Run("browser of Windows", () => WebView_RuntimeIsRefused() . WebView_UnavailableReason() . WebView_RecoveryText(), Map("registry1", "1.0", "registry2", "1.0", "registry3", "1.0")), Run("browser without its loader", () => WebView_RequireAvailable("page"), Map("exists1", "")), Run("browser refused", () => WebView_RefuseUnavailable("page", "why"), , true), Run("browser without folder", () => (Unknown(), Text := WebView_UnavailableReason(), Set("_VendorDir", "V:"), Text))
Unknown() {
	global _VendorDir := unset
}

; The predictions, each demand passed as it is.
LLM_TooltipSetDisplayOpts(Given*) => Story.Ask("SetDisplayOpts", "of SetDisplayOpts", Listed(Given))
LLM_TooltipSetChainStart(Given*) => Story.Ask("SetChainStart", "of SetChainStart", Listed(Given))
LLM_TooltipMarkChainTimingOnly(Given*) => Story.Ask("MarkChainTimingOnly", "of MarkChainTimingOnly", Listed(Given))
LLM_TooltipShow(Given*) => Story.Ask("Show", "of Show", Listed(Given))
LLM_TooltipRenderGenerationIsCurrent(Given*) => Story.Ask("RenderGenerationIsCurrent", "of RenderGenerationIsCurrent", Listed(Given))
LLM_TooltipShowLoading(Given*) => Story.Ask("ShowLoading", "of ShowLoading", Listed(Given))
LLM_TooltipHide(Given*) => Story.Ask("Hide", "of Hide", Listed(Given))
LLM_TooltipWithdrawExact(Given*) => Story.Ask("WithdrawExact", "of WithdrawExact", Listed(Given))
LLM_TooltipGetText(Given*) => Story.Ask("GetText", "of GetText", Listed(Given))
LLM_TooltipSetActiveIdx(Given*) => Story.Ask("SetActiveIdx", "of SetActiveIdx", Listed(Given))
LLM_TooltipGetSlots(Given*) => Story.Ask("GetSlots", "of GetSlots", Listed(Given))
LLM_TooltipGetActiveIdx(Given*) => Story.Ask("GetActiveIdx", "of GetActiveIdx", Listed(Given))
LLM_TooltipIsVisible(Given*) => Story.Ask("IsVisible", "of IsVisible", Listed(Given))
LLM_TooltipIsLoading(Given*) => Story.Ask("IsLoading", "of IsLoading", Listed(Given))
LLM_TooltipGetPresentedToken(Given*) => Story.Ask("GetPresentedToken", "of GetPresentedToken", Listed(Given))
LLM_TooltipGetAcceptSnapshot(Given*) => Story.Ask("GetAcceptSnapshot", "of GetAcceptSnapshot", Listed(Given))
LLM_TooltipClaimAcceptance(Given*) => Story.Ask("ClaimAcceptance", "of ClaimAcceptance", Listed(Given))
LLM_TooltipFinalizeAcceptance(Given*) => Story.Ask("FinalizeAcceptance", "of FinalizeAcceptance", Listed(Given))
LLM_TooltipInGracePeriod(Given*) => Story.Ask("InGracePeriod", "of InGracePeriod", Listed(Given))
Listed(Items) {
	Text := ""
	for Item in Items
		Text .= (A_Index > 1 ? "," : "") . (IsSet(Item) ? Item : "unset")
	return Text
}
for Name, Call in Map("options", () => LLM_Tooltip_SetDisplayOpts("o"), "chain", () => LLM_Tooltip_SetChainStart(), "chain timing", () => LLM_Tooltip_MarkChainTimingOnly(5), "show", () => LLM_Tooltip_Show("p"), "show in full", () => LLM_Tooltip_Show("p", 2, true, "m"), "current", () => LLM_Tooltip_IsRenderGenerationCurrent(4), "loading", () => LLM_Tooltip_ShowLoading(), "loading of", () => LLM_Tooltip_ShowLoading("m"), "hide", () => LLM_Tooltip_Hide(), "hide taken", () => LLM_Tooltip_Hide(true), "withdraw", () => LLM_Tooltip_WithdrawExact("r"), "withdraw taken", () => LLM_Tooltip_WithdrawExact("r", true), "hide exact", () => LLM_Tooltip_HideExact("r"), "hide exact taken", () => LLM_Tooltip_HideExact("r", true), "text", () => LLM_Tooltip_GetText(), "choose", () => LLM_Tooltip_SetActiveIdx(3), "slots", () => LLM_Tooltip_GetSlots(), "chosen", () => LLM_Tooltip_GetActiveIdx(), "visible", () => LLM_Tooltip_IsVisible(), "is loading", () => LLM_Tooltip_IsLoading(), "token", () => LLM_Tooltip_GetPresentedToken(), "snapshot", () => LLM_Tooltip_GetAcceptSnapshot(), "claim", () => LLM_Tooltip_ClaimAcceptance("r"), "claim exact", () => LLM_Tooltip_ClaimAcceptance("r", "s", 2), "finalize", () => LLM_Tooltip_FinalizeAcceptance("l", 1), "grace", () => LLM_Tooltip_InGracePeriod())
	Run("prediction, " . Name, Call)
Run("prediction words", () => (Text := LLM_TOOLTIP_ACTIVE_PREFIX . "|" . LLM_TOOLTIP_INACTIVE_PREFIX . "|" . LLM_TOOLTIP_TAB_SUFFIX . "|" . LLM_TOOLTIP_PLACEHOLDER, Tooltip_LlmUiSyncFromShared(), Text . " then " . LLM_TOOLTIP_ACTIVE_PREFIX . "|" . LLM_TOOLTIP_PLACEHOLDER))

; The folders of the driver, whose names are not told.
Replace(AppDirsWindowsSupportRelative, () => "SUP"), Replace(AppDirsWindowsConfigRelative, () => "CONF"), Replace(AppDirsWindowsCacheRelative, () => "CACH"), Replace(AppDirsWindowsPathsFileRelative, () => "PATHS"), Replace(AppDirsWindowsManagedOllamaFolderName, () => "MODELS")
for Name, Call in Map("root", AppFoldersRoot, "settings", AppFoldersDefaultConfigDir, "paths", AppFoldersPathsFile, "cache", AppFoldersCacheDir, "models", AppFoldersManagedOllamaRoot)
	Run("folder, " . Name, Call)
Run("folder on no variable", () => AppFoldersBase("V"), Map("variable1", "")), Run("folder with more ends", () => AppFoldersBase("V"), Map("variable1", "C:\d/\/")), Run("folder without end", () => AppFoldersBase("V"), Map("variable1", "C:\d"))

; Files being read.
Reading(Path := "C:/D/f") => FileReadActivityEnter(Path)
Busy(Given*) => FileReadActivityBusy(Given*)
Counts() => " owners " . _FileReadActivityState().owners.Count . " paths " . _FileReadActivityState().paths.Count
Run("read", () => (One := Reading(), Text := Busy("c:\d\F") . Busy("c:\d\g") . Busy(), Text . FileReadActivityLeave(One) . Busy("c:\d\f") . Busy() . Counts())), Run("read twice", () => (One := Reading(), Two := Reading("c:\d\f"), FileReadActivityLeave(One), Text := Busy("c:\d\f") . Counts(), FileReadActivityLeave(Two), Text . " then " . Busy("c:\d\f") . Counts())), Run("read nothing", () => Reading("")), Run("read a number", () => (One := Reading(5), Busy("5"))), Run("read, left twice", () => (One := Reading(), FileReadActivityLeave(One) . FileReadActivityLeave(One))), Run("read, left by nobody", () => FileReadActivityLeave(0) . FileReadActivityLeave({}))
Run("bind", () => (One := Reading(), FileReadActivityBind(One, 7), _FileReadActivityState().owners[ObjPtr(One)].handle)), Run("bind twice", () => (One := Reading(), FileReadActivityBind(One, 7), FileReadActivityBind(One, 8))), Run("bind nothing", () => (One := Reading(), FileReadActivityBind(One, -1))), Run("bind for nobody", () => FileReadActivityBind(0, 5)), Run("bind once left", () => (One := Reading(), FileReadActivityLeave(One), FileReadActivityBind(One, 5)))
Run("bind for another at its address", () => (One := Reading(), _FileReadActivityState().owners[ObjPtr(One)].token := {}, FileReadActivityLeave(One) . Try1(() => FileReadActivityBind(One, 5)))), Run("row", () => (One := Reading(), Row := _FileReadActivityState().owners[ObjPtr(One)], Row.key . " " . Row.path . " " . Row.handle))
Try1(Work) {
	try return Work()
	catch as Err
		return Err.Message
}
ExitApp(0)
