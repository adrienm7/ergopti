; tray/adapters/menu.ahk

; ==============================================================================
; MODULE: TrayMenu Adapter (AutoHotkey)
; DESCRIPTION:
; AHK v2 implementation of the TrayMenu port contract defined in
; apps/ergoptia/src/_shared/core/ports/TrayMenu.spec.js. Wraps the AHK v2 A_TrayMenu
; and TraySetIcon APIs behind the four canonical functions (TrayMenuSetIcon,
; TrayMenuSetMenu, TrayMenuSetTooltip, TrayMenuDestroy) so domain modules can
; manage the Windows tray icon without coupling to AHK-specific APIs.
;
; NAMING CONVENTION:
; Port method → AHK name mapping:
;   setIcon(opts)      → TrayMenuSetIcon(Opts), Opts a Map with "image"
;   setMenu(items)     → TrayMenuSetMenu(Items)
;   setTooltip(text)   → TrayMenuSetTooltip(Text)
;   destroy()          → TrayMenuDestroy()
;
; MENU ITEM SHAPE:
; Each entry in the Items array passed to TrayMenuSetMenu must be a Map with:
;   { "title", "fn" [, "checked" = false] [, "disabled" = false] [, "separator" = false] }
; ==============================================================================




; ===================================================
; ===================================================
; ======= 1/ Adapter Methods ========================
; ===================================================
; ===================================================

; Draws an image file as the tray icon (port setIcon, TrayMenu.spec.js 2.0.0).
; A missing file is refused with one logged error and the previous icon stays:
; the adapter never draws another image in its place (TRAY-05).
; @param Opts {Map} { image: path_string [, title: label_string] }
;               image  {String} Path to an existing ICO or PNG file.
;               title  {String} Windows only: the tooltip (via TrayMenuSetTooltip).
; @returns {Boolean} Whether the image is drawn (and the title, when given, set).
if !TrayMenuFrameNative("current")
	throw Error("The native menu adapter could not retain its intrinsic cohort")

TrayMenuSetIcon(Opts) {
	if !(Opts is Map) || !Opts.Has("image") || Type(Opts["image"]) != "String" || Opts["image"] == "" {
		try LoggerError("TrayMenu", "setIcon refused: it takes an option map whose image names a file.")
		return false
	}
	Image := Opts["image"]
	if !FileExist(Image) {
		try LoggerError("TrayMenu", "setIcon refused: the tray icon file '{1}' is missing.", Image)
		return false
	}
	try TraySetIcon(Image)
	catch as Err {
		try LoggerError("TrayMenu", "Tray icon '{1}' could not be applied: {2}.", Image, Err.Message)
		return false
	}
	if Opts.Has("title") and Opts["title"] != ""
		return TrayMenuSetTooltip(Opts["title"])
	return true
}

; Replaces all items in the tray context menu.
; Clears the existing menu and rebuilds it from the Items array.
; @param Items {Array} Array of Maps: { title, fn [, checked, disabled, separator] }
TrayMenuSetMenu(Items) {
	; Stale menu-item IDs left in the dispatcher's tracking Maps after a raw
	; Delete() can be recycled by the next Add() and fire the wrong callback --
	; the same AHK 2.0 click-drop class RegisterMenuItem below exists to guard
	; against. Reset the dispatcher's bookkeeping before rebuilding, mirroring
	; _Updater_RebuildMenu (updater/engine/core.ahk).
	try MenuDispatcher_Reset()
	try A_TrayMenu.Delete()
	if !(Items is Array)
		return
	for Item in Items {
		if !(Item is Map)
			continue
		IsSep := Item.Has("separator") and Item["separator"]
		if IsSep {
			; A separator is a zero-argument Add(). AddStandard() instead appends
			; the entire default AHK script-control menu (Exit / Reload / Suspend),
			; which the product UI deliberately hides — never use it here.
			try A_TrayMenu.Add()
			continue
		}
		ItemTitle := Item.Has("title") ? Item["title"] : ""
		ItemFn    := Item.Has("fn")    ? Item["fn"]    : 0
		if ItemTitle = "" or ItemFn = 0
			continue
		; Route actionable items through RegisterMenuItem so they participate in
		; the menu_dispatcher WM_COMMAND retry path. Raw Menu.Add does not, so AHK
		; 2.0's intermittent dispatch drop would silently lose ~1 click in 3.
		; A refused row used to vanish from the menu with nothing in the log.
		try {
			RegisterMenuItem(A_TrayMenu, ItemTitle, ItemFn)
			if Item.Has("checked") and Item["checked"]
				A_TrayMenu.Check(ItemTitle)
			if Item.Has("disabled") and Item["disabled"]
				A_TrayMenu.Disable(ItemTitle)
		} catch as Err {
			try LoggerError("TrayMenu", "Tray menu row '{1}' could not be published: {2}.", ItemTitle, Err.Message)
		}
	}
}

; Sets the tooltip shown when the user hovers over the tray icon.
; @param Text {String} Tooltip text (Windows clips at ~127 characters).
; @returns {Boolean} Whether the native tooltip assignment succeeded.
TrayMenuSetTooltip(Text) {
	try {
		A_IconTip := Text
		return true
	} catch as Err {
		try LoggerWarn("TrayMenu", "TrayMenuSetTooltip failed: {1}.", Err.Message)
		return false
	}
}

; Returns the exact tooltip currently owned by the native tray icon.
; @returns {String} Current tooltip text, including an empty title.
TrayMenuGetTooltip() {
	return A_IconTip
}

/**
 * Creates an empty native menu, for a submenu built outside the manifest
 * builder (the AI-off port renders its recorded IA and agent submenus).
 * This Windows-only helper is outside the cross-driver TrayMenu port contract.
 * @returns {Menu} A new menu with no rows.
 */
TrayMenuNew() {
	return Menu()
}

/**
 * Adds a command row to a menu made by TrayMenuNew. The dispatcher owns the click:
 * it waits for a configuration write in progress and one AutoHotkey drops still runs.
 * This Windows-only helper is outside the cross-driver TrayMenu port contract.
 * @param {Menu} TargetMenu The menu that receives the row.
 * @param {String} Label The row's label.
 * @param {Func} Action The command.
 */
TrayMenuAddCommand(TargetMenu, Label, Action) {
	RegisterMenuItem(TargetMenu, Label, Action)
}

; Returns how many rows a native menu holds, separators included.
; AHK v2 exposes no row count, so callers that walk a rendered menu read it here.
; @param TargetMenu {Menu} A rendered AHK menu.
; @returns {Integer} The row count.
TrayMenuItemCount(TargetMenu) {
	Count := DllCall("GetMenuItemCount", "ptr", TargetMenu.Handle, "int")
	if (Count < 0) {
		throw OSError(A_LastError, -1, "GetMenuItemCount failed")
	}
	return Count
}

; Reads the exact captured native menu handle used by an owning operation.
; @param Handle {Integer} Captured HMENU, without reacquiring Menu.Handle.
; @returns {Integer} Native row count, or -1 when the handle is unavailable.
TrayMenuHandleItemCount(Handle) {
	return DllCall("GetMenuItemCount", "ptr", Handle, "int")
}

/**
 * Reads the native state flags at a captured menu's zero-based row position.
 * This Windows-only helper is outside the cross-driver TrayMenu port contract.
 * Callers retain the failure sentinel so they can refuse their owning operation.
 * @param {Integer} Handle Captured HMENU, without reacquiring Menu.Handle.
 * @param {Integer} Position Zero-based row position.
 * @returns {Integer} Native state flags, or 0xFFFFFFFF when the row cannot be read.
 */
TrayMenuHandleItemState(Handle, Position) {
	return DllCall("GetMenuState", "ptr", Handle, "uint", Position, "uint", 0x400, "uint")
}

/**
 * Reads the caption at a captured menu's zero-based row position.
 * This Windows-only helper is outside the cross-driver TrayMenu port contract.
 * @param {Integer} Handle Captured HMENU, without reacquiring Menu.Handle.
 * @param {Integer} Position Zero-based row position.
 * @returns {String} The caption, empty for a separator.
 */
TrayMenuHandleItemText(Handle, Position) {
	Length := DllCall("GetMenuStringW", "ptr", Handle, "uint", Position, "ptr", 0, "int", 0, "uint", 0x400, "int")
	if Length <= 0
		return ""
	Caption := Buffer((Length + 1) * 2)
	DllCall("GetMenuStringW", "ptr", Handle, "uint", Position, "ptr", Caption, "int", Length + 1, "uint", 0x400, "int")
	return StrGet(Caption, "UTF-16")
}

; Reads a child from the same captured native parent during owned-tree cleanup.
; @param Handle {Integer} Captured parent HMENU.
; @param Position {Integer} Zero-based row position.
; @returns {Integer} Native submenu handle, or 0 when the row has no submenu.
TrayMenuSubmenuHandle(Handle, Position) {
	return DllCall("GetSubMenu", "ptr", Handle, "int", Position, "ptr")
}

; Reads the command identifier of a row of a captured native menu.
; @param Handle {Integer} Captured HMENU.
; @param Position {Integer} Zero-based row position.
; @returns {Integer} Native item identifier, 0xFFFFFFFF for a submenu or a missing row.
TrayMenuHandleItemId(Handle, Position) {
	return DllCall("GetMenuItemID", "ptr", Handle, "int", Position, "uint")
}

; Reads the caption of a row of a captured native menu.
; @param Handle {Integer} Captured HMENU.
; @param Position {Integer} Zero-based row position.
; @returns {String} Native UTF-16 caption, "" for a separator or a row without text.
TrayMenuHandleItemCaption(Handle, Position) {
	static MF_BYPOSITION := 0x0400
	Required := DllCall("GetMenuStringW", "ptr", Handle, "uint", Position,
		"ptr", 0, "int", 0, "uint", MF_BYPOSITION, "int")
	if Required <= 0
		return ""
	TextBuffer := Buffer((Required + 1) * 2, 0)
	DllCall("GetMenuStringW", "ptr", Handle, "uint", Position,
		"ptr", TextBuffer, "int", Required + 1, "uint", MF_BYPOSITION, "int")
	return StrGet(TextBuffer, "UTF-16")
}

; Tells whether the row at a zero-based position of a native menu is a separator.
; @param TargetMenu {Menu} A rendered AHK menu.
; @param Position {Integer} Zero-based row position.
; @returns {Boolean} True for a separator row.
TrayMenuIsSeparatorAt(TargetMenu, Position) {
	static MF_BYPOSITION := 0x400, MF_SEPARATOR := 0x800, MF_POPUP := 0x10
	State := DllCall("GetMenuState", "ptr", TargetMenu.Handle, "uint", Position, "uint", MF_BYPOSITION, "uint")
	if (State == 0xFFFFFFFF)
		return false
	; For a row that opens a submenu, only the low byte holds flags: the high
	; byte is the submenu's row count, and 0x800 is one of its bits. A submenu
	; of 8 to 15 rows read as a separator, and the normaliser deleted it.
	if (State & MF_POPUP)
		return false
	return (State & MF_SEPARATOR) != 0
}

; Points an existing, already declared row of a native menu at a new submenu.
; AHK's Menu.Add updates a row whose name exists instead of appending one; this
; adapter owns that native rebinding so callers never place rows themselves.
; @param TargetMenu {Menu} A rendered AHK menu that already holds the row.
; @param Label {String} Exact caption of the existing row.
; @param Submenu {Menu} The submenu the row opens from now on.
TrayMenuRebindSubmenu(TargetMenu, Label, Submenu) {
	if !(TargetMenu is Menu) || !(Submenu is Menu) || Type(Label) != "String" || Label == ""
		throw ValueError("Rebinding a submenu requires a native menu, a caption and a submenu")
	Count := TrayMenuItemCount(TargetMenu)
	loop Count {
		if TrayMenuItemCaption(TargetMenu, A_Index - 1) == Label {
			TargetMenu.Add(Label, Submenu)
			if TrayMenuItemCount(TargetMenu) != Count
				throw Error("Rebinding the submenu of '" . Label . "' appended a row")
			return
		}
	}
	throw ValueError("No existing row named '" . Label . "' to rebind")
}

/** Ends native navigation before a failed or reentered popup can be painted. */
TrayMenuCancelNavigation() {
	return DllCall("EndMenu", "int") != 0
}

; Resets the tray icon and menu to AHK defaults.
; Calling this before ExitApp prevents orphaned tray icons.
; TraySetIcon() without a file changes nothing: "*" is what restores the default icon.
TrayMenuDestroy() {
	try {
		A_TrayMenu.Delete()
		TraySetIcon("*")
		A_IconTip := ""
	}
}

; Machine-readable contract map - consumed by the generic adapter compliance test
; (tests/unit/platform/system/test_adapter_compliance.ahk) to verify every required method exists
; and is callable without manually listing functions per-adapter.
global ADAPTER_TRAY_MENU := Map(
    "setIcon",    TrayMenuSetIcon,
    "setMenu",    TrayMenuSetMenu,
    "setTooltip", TrayMenuSetTooltip,
    "destroy",    TrayMenuDestroy,
)


/**
 * Reads the exact caption at an existing native menu position.
 * @param {Menu} TargetMenu Actual native destination.
 * @param {Integer} Position Zero-based existing row position.
 * @returns {String} Native UTF-16 caption, including an empty separator label.
 */
TrayMenuItemCaption(TargetMenu, Position) {
	if !(TargetMenu is Menu) || Type(Position) != "Integer" || Position < 0
		|| Position >= TrayMenuItemCount(TargetMenu)
		throw ValueError("Native menu caption requires an existing row position")
	Handle := TargetMenu.Handle
	Length := DllCall("GetMenuStringW", "ptr", Handle, "uint", Position,
		"ptr", 0, "int", 0, "uint", 0x400, "int")
	TextBuffer := Buffer((Length + 1) * 2, 0)
	Read := DllCall("GetMenuStringW", "ptr", Handle, "uint", Position,
		"ptr", TextBuffer, "int", Length + 1, "uint", 0x400, "int")
	if Read != Length
		throw Error("Native menu caption changed while reading")
	return StrGet(TextBuffer, "UTF-16")
}

/**
 * Owns the finite native menu receipt and retirement operations.
 * The include bootstrap retains intrinsics before an external DATA provider runs.
 * Capture requires the current native class; retirement uses the already-held class.
 * @param {String} Operation One of current, capture, ids, count, or release.
 * @param {Menu|Boolean} Target Actual native menu for capture or owned retirement.
 * @param {Integer} Handle Previously captured native HMENU for retirement.
 * @returns {Boolean|Array|Integer} Native evidence or the completed operation result.
 */
TrayMenuFrameNative(Operation, Target := false, Handle := 0) {
	static NativeClass := Menu, NativeDll := DllCall
	static HandleGetter := Object.Prototype.GetOwnPropDesc.Call(Menu.Prototype, "Handle").Get
	static DeleteMethod := Object.Prototype.GetOwnPropDesc.Call(Menu.Prototype, "Delete").Call
	static NameGetter := Object.Prototype.GetOwnPropDesc.Call(Func.Prototype, "Name").Get
	static BuiltInGetter := Object.Prototype.GetOwnPropDesc.Call(Func.Prototype, "IsBuiltIn").Get
	HeldLive() {
		if NativeDll != DllCall
			return false
		for Callable in [NativeDll, HandleGetter, DeleteMethod, NameGetter, BuiltInGetter] {
			if !(Callable is Func) || ObjGetBase(Callable) != Func.Prototype
				return false
			for Name in ObjOwnProps(Callable)
				return false
		}
		for Pair in [["Name", NameGetter], ["IsBuiltIn", BuiltInGetter]] {
			Name := Pair[1], Getter := Pair[2]
			if !Object.Prototype.HasOwnProp.Call(Func.Prototype, Name)
				return false
			Descriptor := Object.Prototype.GetOwnPropDesc.Call(Func.Prototype, Name)
			if !Object.Prototype.HasOwnProp.Call(Descriptor, "Get") || Descriptor.Get != Getter
				return false
			for Field in ObjOwnProps(Descriptor)
				if Field != "Get"
					return false
		}
		return true
	}
	if !HeldLive() {
		if Operation == "current" || Operation == "capture"
			return false
		throw Error("Owned native menu operation lost its retained intrinsics")
	}
	if Operation == "current" {
		if NativeClass != Menu || !Object.Prototype.HasOwnProp.Call(NativeClass.Prototype, "Handle")
			|| !Object.Prototype.HasOwnProp.Call(NativeClass.Prototype, "Delete")
			return false
		HandleDescriptor := Object.Prototype.GetOwnPropDesc.Call(NativeClass.Prototype, "Handle")
		DeleteDescriptor := Object.Prototype.GetOwnPropDesc.Call(NativeClass.Prototype, "Delete")
		if !Object.Prototype.HasOwnProp.Call(HandleDescriptor, "Get") || HandleDescriptor.Get != HandleGetter
			|| !Object.Prototype.HasOwnProp.Call(DeleteDescriptor, "Call") || DeleteDescriptor.Call != DeleteMethod
			return false
		for Field in ObjOwnProps(HandleDescriptor)
			if Field != "Get"
				return false
		for Field in ObjOwnProps(DeleteDescriptor)
			if Field != "Call"
				return false
		BuiltIn := BuiltInGetter.Call(NativeDll)
		if !HeldLive() || !BuiltIn
			return false
		NativeDllName := NameGetter.Call(NativeDll)
		return HeldLive() && NativeDllName == "DllCall" && NativeClass == Menu
	}
	if Operation == "capture" {
		if NativeClass != Menu || !(Target is NativeClass) || ObjGetBase(Target) != NativeClass.Prototype
			|| Object.Prototype.HasOwnProp.Call(Target, "Handle")
			return false
		Handle := HandleGetter.Call(Target)
		if !HeldLive() || !NativeDll.Call("IsMenu", "ptr", Handle, "int")
			return false
		Count := NativeDll.Call("GetMenuItemCount", "ptr", Handle, "int")
		if Count < 0
			return false
		Rows := []
		loop Count {
			if !HeldLive()
				return false
			Position := A_Index - 1
			State := NativeDll.Call("GetMenuState", "ptr", Handle, "uint", Position, "uint", 0x400, "uint")
			if State == 0xFFFFFFFF
				return false
			Length := NativeDll.Call("GetMenuStringW", "ptr", Handle, "uint", Position,
				"ptr", 0, "int", 0, "uint", 0x400, "int")
			TextBuffer := Buffer((Length + 1) * 2, 0)
			Read := NativeDll.Call("GetMenuStringW", "ptr", Handle, "uint", Position,
				"ptr", TextBuffer, "int", Length + 1, "uint", 0x400, "int")
			if Read != Length
				return false
			Id := NativeDll.Call("GetMenuItemID", "ptr", Handle, "int", Position, "uint")
			Child := NativeDll.Call("GetSubMenu", "ptr", Handle, "int", Position, "ptr")
			Rows.Push([StrGet(TextBuffer, "UTF-16"), Id, State, Child])
		}
		if !HeldLive() || Object.Prototype.HasOwnProp.Call(Target, "Handle")
			|| HandleGetter.Call(Target) != Handle
			return false
		return HeldLive() && NativeDll.Call("GetMenuItemCount", "ptr", Handle, "int") == Count ? [Handle, Rows] : false
	}
	if Type(Handle) != "Integer" || Handle <= 0
		throw ValueError("Owned native menu operation requires its captured handle")
	if Operation == "count"
		return NativeDll.Call("GetMenuItemCount", "ptr", Handle, "int")
	if !(Target is NativeClass) || ObjGetBase(Target) != NativeClass.Prototype
		|| HandleGetter.Call(Target) != Handle || !HeldLive()
		throw Error("Owned native menu retirement lost its captured handle")
	if Operation == "ids" {
		Ids := [], Count := NativeDll.Call("GetMenuItemCount", "ptr", Handle, "int")
		if Count >= 0 {
			loop Count {
				if !HeldLive()
					throw Error("Owned native menu enumeration lost its retained intrinsics")
				Ids.Push(NativeDll.Call("GetMenuItemID", "ptr", Handle, "int", A_Index - 1, "uint"))
			}
		}
		if !HeldLive()
			throw Error("Owned native menu enumeration lost its retained intrinsics")
		return Ids
	}
	if Operation == "release" {
		DeleteMethod.Call(Target)
		return true
	}
	throw ValueError("Unknown owned native menu operation")
}

_TrayBootstrapNoOp(*) {
	return 0
}

/** Publishes the compiled startup row through one native replacement transaction. */
_InstallSafeBootstrapTray(Label := unset, MenuObj := 0) {
	Status := _TrayBootstrapProjectedRows("inert", Map())[1]
	if !IsSet(Label)
		Label := Status.Label
	if !(Label is String) or Label == ""
		throw ValueError("tray bootstrap label must be a non-empty string")
	if !IsObject(MenuObj)
		MenuObj := A_TrayMenu
	PreviousCritical := Critical("On")
	try {
		; Own retirement and replacement in one uninterruptible AHK transaction.
		; A caller-side Delete followed by this helper left a real click/timer seam
		; in which Windows could display an empty root.
		MenuObj.Delete()
		MenuObj.Add(Label, _TrayBootstrapNoOp)
		MenuObj.Disable(Label)
		return true
	} finally Critical(PreviousCritical)
}
