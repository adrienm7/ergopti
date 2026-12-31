; metrics/engine/private_memory.ahk

; ==============================================================================
; MODULE: Private Window Memory (Windows)
; DESCRIPTION:
; Remembers the windows known to be private whatever their title says now. Chrome, and
; the browsers built on it, title a page of a private window as in any other window.
;
; FEATURES & RATIONALE:
; 1. Two signs, each enough. The blank private tab such a window opens on says it in its
;    title. The name the window gives to screen readers says it for every page; the
;    worker that asks whether the field is a password brings it with the same answer,
;    so nothing is asked of a browser on the way of a key.
; 2. A private window never becomes an ordinary one, so a sign seen once holds until the
;    window closes.
; 3. The titles seen there are remembered too: a window that was left is judged by its
;    title alone (MF_ShouldFilterFor).
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\..\..\_generated\private_windows.ahk
#Include %A_LineFile%\..\..\adapters\left_files.ahk

; Titles remembered at most. Those of the window being left are the last ones in.
global PRIVATE_MEMORY_MAX_TITLES := 256

class PrivateMemory {
	static windows := Map()
	static titles := Map()
}

/** Whether the class of a window is that of Chrome and of the browsers built on it. */
PrivateMemory_IsChromium(ClassName) => InStr(ClassName, "Chrome_WidgetWin_") = 1

/** Whether a window is known to be private. One lookup: asked for each recorded key. */
PrivateMemory_Has(Hwnd) => PrivateMemory.windows.Has(Hwnd)

/** Whether a title was seen in a private window of an application. */
PrivateMemory_HasTitle(App, Title) => PrivateMemory.titles.Has(_PrivateMemory_Key(App, Title))

/**
 * Takes in the window in front each time it is read: a blank private tab marks it, and
 * the title of one already known is remembered.
 * @param {Object} Window { hwnd, class, process_name, title }.
 */
PrivateMemory_See(Window) {
	if PrivateMemory_IsChromium(Window.class) && PrivateMemory_IsNewTab(Window.title)
		_PrivateMemory_Add(Window.hwnd)
	if PrivateMemory_Has(Window.hwnd)
		_PrivateMemory_AddTitle(Window.process_name, Window.title)
}

/**
 * Takes in the name a window gives to screen readers.
 * @param {Object} Window As PrivateMemory_See's.
 * @param {String} Name "" when the window gave none.
 */
PrivateMemory_Hear(Window, Name) {
	if PrivateMemory_IsMarkedName(Window.title, Name) {
		_PrivateMemory_Add(Window.hwnd)
		_PrivateMemory_AddTitle(Window.process_name, Window.title)
	}
}

/** Whether a title is that of a blank private tab: it begins with one of the list. */
PrivateMemory_IsNewTab(Title) {
	Plain := StrReplace(_PrivateMemory_Plain(Title), '"')
	for Start in PrivateWindowNewTabs() {
		if InStr(Plain, Start, true) = 1
			return true
	}
	return false
}

/**
 * Whether a name marks its window. The browser writes its mark after the title, so only
 * what follows counts: an ordinary window may show a page about private windows.
 * @param {String} Title The title of the window.
 * @param {String} Name The name it gives to screen readers.
 * @returns {Boolean}
 */
PrivateMemory_IsMarkedName(Title, Name) {
	Title := _PrivateMemory_Plain(Title), Name := _PrivateMemory_Plain(Name)
	return Title != "" && InStr(Name, Title, true) = 1 && MF_IsPrivateTitle(SubStr(Name, StrLen(Title) + 1))
}

/** Forgets every window (tests). */
PrivateMemory_Reset() {
	PrivateMemory.windows := Map(), PrivateMemory.titles := Map()
}

; The marks of a right-to-left text are not the same in the title and in the name.
_PrivateMemory_Plain(Text) => RegExReplace(Text, "[\x{200E}\x{200F}\x{202A}-\x{202E}]")

; Windows gives the number of a closed window to another one some day.
_PrivateMemory_Add(Hwnd) {
	if PrivateMemory_Has(Hwnd)
		return
	Open := Map(Hwnd, true)
	for Known in PrivateMemory.windows {
		if !KL_LeftFiles_WriterIsGone(Known)
			Open[Known] := true
	}
	PrivateMemory.windows := Open
	try LoggerInfo("MetricsFilters", "A private window was recognized; nothing is recorded there.")
}

_PrivateMemory_AddTitle(App, Title) {
	global PRIVATE_MEMORY_MAX_TITLES
	if PrivateMemory.titles.Count >= PRIVATE_MEMORY_MAX_TITLES
		PrivateMemory.titles := Map()
	PrivateMemory.titles[_PrivateMemory_Key(App, Title)] := true
}

_PrivateMemory_Key(App, Title) => StrLower(App) . "`n" . Title
