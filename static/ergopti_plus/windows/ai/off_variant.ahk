; ai/off_variant.ahk

; ==============================================================================
; MODULE: AI-Off Include Variant
; DESCRIPTION:
; Chooses which AI graph the next start parses and keeps the snapshot of the IA
; and agent submenus the variant without the AI runtime shows. The entry loads
; ai/graph.ahk unless _generated/ai_off/ai/graph.ahk exists, a forwarder to
; ai/graph_off.ahk (docs/design/windows-ai-parse-split.md).
;
; FEATURES & RATIONALE:
; 1. The variant serves the AI switch off and the agent mode off: the agent
;    watches the typing with the switch off, so it lives in the runtime too.
; 2. The full driver writes the snapshot (rows, separators, nesting, check
;    marks, the prompt and vision lists the gestures read) and only then the
;    forwarder, so a start never selects the variant without its menus. The
;    snapshot names its version, locale and menu manifest: any other start
;    finds it stale, removes the forwarder and reloads into the full graph.
; 3. The forwarder folder is written under a temporary name and moved in one
;    rename: a successor parsing meanwhile sees the whole folder or none.
; 4. The compiled exe keeps the full graph here (the entry's directory include
;    is outside the compiled build): the selection names the exe a reload, the
;    login shortcut and the off exe's switches launch. The off exe runs only
;    beside a full exe of the same version, and its snapshot lives in the
;    LocalAppData cache, never in the user's download folder.
; 5. A compiled driver's hidden main window is titled with its exe's path, and
;    /restart or #SingleInstance close the instance whose title names their
;    own exe (checked on 2.0.26). The off exe carries the full exe's title, so
;    launching the full exe replaces it, and a reload into the other exe takes
;    that exe's title just before the launch.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\..\_generated\identifiers.ahk

; Delay after the boot's published tray, or after a committed AI setting,
; before the full driver records its menus: the deferred IA population and a
; repaint the commit asked for have run by then.
global AI_OFF_VARIANT_REFRESH_DELAY_MS := 1500
; GetMenuState flags the snapshot keeps (winuser.h).
global AI_OFF_MF_GRAYED := 0x3
global AI_OFF_MF_CHECKED := 0x8
global AI_OFF_MF_SEPARATOR := 0x800





; ===============================================
; ===============================================
; ======= 1/ Selection For The Next Start =======
; ===============================================
; ===============================================

; The folder the entry's directory include reads: present means the variant.
AiOffVariant_Dir() {
	return A_ScriptDir . "\_generated\ai_off"
}

; A compiled run's script folder is the user's download folder: the snapshot
; goes to the LocalAppData cache instead.
AiOffVariant_SnapshotPath() {
	return A_IsCompiled ? AppFoldersCacheDir() . "ai_off_menus.txt"
		: A_ScriptDir . "\_generated\ai_off_menus.txt"
}

/**
 * Whether the configuration in memory asks for the variant: the AI switch off
 * and the agent mode off.
 * @returns {Boolean}
 */
AiOffVariant_Wanted() {
	global Features
	Llm := Features["llm"]
	Mode := Llm.Has(ConfigLeaf.AGENT_MODE) ? Llm[ConfigLeaf.AGENT_MODE]
		: ManifestDefaultFor(ConfigKey.LLM_AGENT_MODE)
	return !Llm["enabled"] && Mode == "off"
}

/**
 * The identity a snapshot must carry to serve this start. The AI switch's row
 * is greyed, with its reason in the label, while the driver is paused or the
 * configuration cannot be saved (llm_toggle_ready), so that state is part of
 * it: a snapshot taken paused would otherwise show « Enable AI — Unavailable »
 * as the live switch of a later start that is not paused.
 */
AiOffVariant_SnapshotKey() {
	global BUNDLE_VERSION, _I18nLocale
	return BUNDLE_VERSION . "|" . _I18nLocale . "|" . MenuManifest_SourceStamp()
		. "|" . (A_IsSuspended ? "paused" : "running")
		. "|" . (ConfigFullStateCanPersist() ? "saves" : "read-only")
}

/** Removes the forwarder: the next start parses the full graph. */
AiOffVariant_Clear() {
	if DirExist(AiOffVariant_Dir()) {
		DirDelete(AiOffVariant_Dir(), true)
		LoggerInfo("AiOffVariant", "The next start loads the full AI runtime graph.")
	}
}

; Writes the forwarder folder under a temporary name, then moves it in place.
_AiOffVariant_Select() {
	Final := AiOffVariant_Dir()
	if FileExist(Final . "\ai\graph.ahk")
		return
	Staging := Final . ".tmp"
	if DirExist(Staging)
		DirDelete(Staging, true)
	DirCreate(Staging . "\ai")
	if !FSWrite(Staging . "\ai\graph.ahk", "; Written by ai/off_variant.ahk: the next start parses the AI-off port.`n"
			. "#Include %A_ScriptDir%\ai\graph_off.ahk`n")
		throw OSError("the AI-off forwarder could not be written to " . Staging)
	DirMove(Staging, Final, "R")
	LoggerInfo("AiOffVariant", "The next start loads the AI-off variant.")
}

AiOffVariant_ScheduleRefresh() {
	TimerArmOneShotMs(_AiOffVariant_RefreshTimer, AI_OFF_VARIANT_REFRESH_DELAY_MS)
}

; A failed selection leaves the next start on whichever graph is selected; the
; variant itself checks the configuration again at its own boot.
_AiOffVariant_RefreshTimer(*) {
	try AiOffVariant_Refresh()
	catch as Err
		LoggerError("AiOffVariant", "Selecting the next start's AI graph failed: {1}.", Err.Message)
}

/**
 * Settles the variant for the next start. The full driver records its menus
 * and selects the variant when the configuration asks for it, or removes it;
 * the variant reloads into the full graph when the configuration or a stale
 * snapshot no longer allows it.
 * @returns {Boolean} True when the selection holds without a reload.
 */
AiOffVariant_Refresh(*) {
	Wanted := AiOffVariant_Wanted()
	if AiGraph_IsOff() {
		if Wanted && (AiOffVariant_ReadSnapshot() is Map)
			return true
		if !A_IsCompiled
			AiOffVariant_Clear()
		LoggerInfo("AiOffVariant", "The AI-off variant no longer serves this configuration; reloading into the full graph.")
		ReloadPreservingSuspend()
		return false
	}
	if A_IsCompiled {
		; The launch reads the selection; the login shortcut follows it now.
		Settled := !Wanted || AiOffVariant_WriteSnapshot()
		if IsSet(StartAtLoginFollowSelection)
			StartAtLoginFollowSelection()
		return Settled
	}
	if !Wanted {
		AiOffVariant_Clear()
		return true
	}
	if !AiOffVariant_WriteSnapshot() {
		AiOffVariant_Clear()
		return false
	}
	_AiOffVariant_Select()
	return true
}





; =======================================
; =======================================
; ======= 2/ Compiled Executables =======
; =======================================
; =======================================

/**
 * The full driver of this run: the running script or exe, or for the off exe
 * the full exe its snapshot recorded (a download may have renamed it), else
 * the canonical one beside it.
 * @returns {String} Absolute path.
 */
AiOffVariant_FullExePath() {
	if !A_IsCompiled || !AiGraph_IsOff()
		return A_ScriptFullPath
	Recorded := _AiOffVariant_RecordedFullExe()
	return Recorded != "" ? Recorded : A_ScriptDir . "\" . Identifiers.App.EXE
}

/**
 * The off exe that serves a full exe: its canonical name, in the same folder.
 * @param {String} FullExe Absolute path of the full exe.
 * @returns {String}
 */
AiOffVariant_OffExePath(FullExe) {
	SplitPath(FullExe, , &Directory)
	return Directory . "\" . Identifiers.App.EXE_AI_OFF
}

/**
 * The exe the next compiled start runs.
 * @param {String} FullExe The full exe.
 * @param {Boolean} Wanted The AI switch and the agent mode are both off.
 * @param {Boolean} SnapshotServes A snapshot for this start exists.
 * @param {Func} VersionFn (Path) => the file version of its version resource.
 * @returns {String} The off exe when it is wanted, served by a snapshot and of
 *     the full exe's version; the full exe otherwise.
 */
AiOffVariant_ChooseExe(FullExe, Wanted, SnapshotServes, VersionFn := FileGetVersion) {
	Off := AiOffVariant_OffExePath(FullExe)
	if !Wanted || !SnapshotServes || !FSExists(Off)
		return FullExe
	return VersionFn.Call(Off) == VersionFn.Call(FullExe) ? Off : FullExe
}

/**
 * The script or exe a successor of this driver runs: the reload, the login
 * shortcut and the off exe's switches all launch it.
 * @returns {String} Absolute path.
 */
AiOffVariant_LaunchExe() {
	if !A_IsCompiled
		return A_ScriptFullPath
	FullExe := AiOffVariant_FullExePath()
	try return AiOffVariant_ChooseExe(FullExe, AiOffVariant_Wanted(), AiOffVariant_ReadSnapshot() is Map)
	catch as Err {
		; The full exe serves every configuration: only the parse saving is lost.
		LoggerError("AiOffVariant", "The AI-off exe could not be judged; the next start runs the full exe: {1}.", Err.Message)
		return FullExe
	}
}

/**
 * Titles this driver's hidden main window after Exe, so that Exe started with
 * /restart closes this instance. Nothing to do for a source run, whose
 * successor runs the same script.
 * @param {String} Exe Absolute path of the exe about to start.
 */
AiOffVariant_AdoptLaunchTitle(Exe) {
	if A_IsCompiled
		WinSetTitle(Exe, A_ScriptHwnd)
}

/**
 * Gives the off exe the full exe's title at boot, so that starting the full
 * exe replaces it as it replaces a running full exe.
 */
AiOffVariant_AdoptBootTitle() {
	if A_IsCompiled && AiGraph_IsOff()
		AiOffVariant_RestoreTitle()
}

/** Gives this driver back the full exe's title, after a refused reload or at boot. */
AiOffVariant_RestoreTitle() {
	if A_IsCompiled
		AiOffVariant_AdoptLaunchTitle(AiOffVariant_FullExePath())
}

; The full exe the snapshot recorded, whatever start it serves.
_AiOffVariant_RecordedFullExe() {
	Path := AiOffVariant_SnapshotPath()
	if !FSExists(Path)
		return ""
	for Line in StrSplit(FSReadStrict(Path), "`n", "`r")
		if InStr(Line, "full_exe|") == 1
			return SubStr(Line, 10)
	return ""
}





; ================================
; ================================
; ======= 3/ Menu Snapshot =======
; ================================
; ================================

/**
 * Records the published IA and agent submenus and the action lists the
 * gestures read, for the variant to show.
 * @returns {Boolean} False when the IA submenu is missing from the tray.
 */
AiOffVariant_WriteSnapshot() {
	global _LLM_Menu
	Ia := _AiOffVariant_TrayChild(t("menu.llm.title"))
	if !Ia {
		LoggerWarn("AiOffVariant", "The tray has no IA submenu; no snapshot was written.")
		return false
	}
	; The agent row is a submenu only where the manifest enables it.
	Agent := _AiOffVariant_TrayChild(t("menu.agent.title"))
	Text := "key|" . AiOffVariant_SnapshotKey() . "`n"
		. "n_predictions|" . _LLM_Menu["n_predictions"] . "`n"
		. (A_IsCompiled ? "full_exe|" . A_ScriptFullPath . "`n" : "")
	for Choice in LLM_Menu_PromptChoices()
		Text .= "prompt|" . Choice["value"] . "|" . Choice["label"] . "`n"
	for Choice in LLM_Vision_BackendChoices()
		Text .= "vision|" . Choice["value"] . "|" . Choice["defaultModel"] . "|" . Choice["label"] . "`n"
	Text .= _AiOffVariant_Dump("llm", Ia, 0) . (Agent ? _AiOffVariant_Dump("agent", Agent, 0) : "")
	Path := AiOffVariant_SnapshotPath()
	SplitPath(Path, , &Directory)
	FSEnsureDirectoryStrict(Directory)
	if !FSWrite(Path . ".tmp", Text) || !FSAtomicMoveReplace(Path . ".tmp", Path)
		throw OSError("the AI-off menu snapshot could not be written to " . Path)
	return true
}

; The tray submenu whose row has this title (the IA title may carry a dot),
; searched depth first from the root as the menu nests it.
_AiOffVariant_TrayChild(Title, Handle := 0) {
	Handle := Handle ? Handle : A_TrayMenu.Handle
	loop TrayMenuHandleItemCount(Handle) {
		Sub := TrayMenuSubmenuHandle(Handle, A_Index - 1)
		if !Sub
			continue
		Label := TrayMenuHandleItemText(Handle, A_Index - 1)
		if Label == Title || InStr(Label, Title . " ") == 1 || InStr(Label, Title . "`t") == 1
			return Sub
		if Found := _AiOffVariant_TrayChild(Title, Sub)
			return Found
	}
	return 0
}

; One "menu|section|depth|state|label" line per row, children after their parent.
; A child built at its first open is populated first, as opening it would.
_AiOffVariant_Dump(Section, Handle, Depth) {
	MenuPopulation_OnInitPopup(Handle)
	Lines := ""
	loop TrayMenuHandleItemCount(Handle) {
		Position := A_Index - 1
		Sub := TrayMenuSubmenuHandle(Handle, Position)
		; A submenu's high byte counts its rows, so only its low flags are kept.
		State := TrayMenuHandleItemState(Handle, Position) & (Sub ? 0xFF : 0xFFFF)
		Lines .= "menu|" . Section . "|" . Depth . "|" . State . "|"
			. TrayMenuHandleItemText(Handle, Position) . "`n"
		if Sub
			Lines .= _AiOffVariant_Dump(Section, Sub, Depth + 1)
	}
	return Lines
}

/**
 * Reads the snapshot when it serves this start.
 * @returns {Map|false} "n_predictions", "prompt" and "vision" (lists of Maps),
 *     "llm" and "agent" (rows with depth, state, label); false when absent or
 *     written for another version, locale or menu manifest.
 */
AiOffVariant_ReadSnapshot() {
	Path := AiOffVariant_SnapshotPath()
	if !FileExist(Path)
		return false
	Snapshot := Map("prompt", [], "vision", [], "llm", [], "agent", [])
	for Line in StrSplit(FSReadStrict(Path), "`n", "`r") {
		if Line == ""
			continue
		Fields := StrSplit(Line, "|")
		switch Fields[1] {
			case "key":
				if SubStr(Line, 5) != AiOffVariant_SnapshotKey()
					return false
			case "n_predictions":
				Snapshot["n_predictions"] := Integer(Fields[2])
			case "full_exe":
				Snapshot["full_exe"] := _AiOffVariant_Rest(Fields, 2)
			case "prompt":
				Snapshot["prompt"].Push(Map("value", Fields[2], "label", _AiOffVariant_Rest(Fields, 3)))
			case "vision":
				Snapshot["vision"].Push(Map("value", Fields[2], "defaultModel", Fields[3],
					"label", _AiOffVariant_Rest(Fields, 4)))
			case "menu":
				Snapshot[Fields[2]].Push({ depth: Integer(Fields[3]), state: Integer(Fields[4]),
					label: _AiOffVariant_Rest(Fields, 5) })
			default:
				throw Error("Unknown line in the AI-off menu snapshot: " . Fields[1])
		}
	}
	if !Snapshot.Has("n_predictions") || !Snapshot["llm"].Length
		throw Error("The AI-off menu snapshot is incomplete: " . Path)
	return Snapshot
}

; A label may hold the separator: it is the rest of the line.
_AiOffVariant_Rest(Fields, From) {
	Text := ""
	loop Fields.Length - From + 1
		Text .= (A_Index == 1 ? "" : "|") . Fields[From + A_Index - 1]
	return Text
}





; =====================================
; =====================================
; ======= 4/ Greyed Menu Render =======
; =====================================
; =====================================

/**
 * Builds a submenu from snapshot rows: the same labels, separators, nesting
 * and check marks, every row greyed but those LiveFn answers with a callback.
 * @param {Array} Rows The section's rows in order.
 * @param {Func} LiveFn (Path) => callback or 0; Path lists the labels from
 *     the section's top row down to the row.
 * @returns {Menu}
 */
AiOffVariant_RenderMenu(Rows, LiveFn) {
	Index := 1
	return _AiOffVariant_Build(Rows, &Index, 0, [], LiveFn)
}

_AiOffVariant_Build(Rows, &Index, Depth, Path, LiveFn) {
	global AI_OFF_MF_GRAYED, AI_OFF_MF_CHECKED, AI_OFF_MF_SEPARATOR
	Target := TrayMenuNew()
	Position := 0
	while Index <= Rows.Length && Rows[Index].depth == Depth {
		Row := Rows[Index]
		Index += 1
		Position += 1
		HasChildren := Index <= Rows.Length && Rows[Index].depth > Depth
		if !HasChildren && (Row.state & AI_OFF_MF_SEPARATOR) {
			Target.Add()
			continue
		}
		RowPath := Path.Clone()
		RowPath.Push(Row.label)
		Live := false
		if HasChildren {
			Child := _AiOffVariant_Build(Rows, &Index, Depth + 1, RowPath, LiveFn)
			Target.Add(Row.label, Child)
			Live := _AiOffVariant_HasLiveRow(Child)
		} else {
			Action := LiveFn.Call(RowPath)
			Live := HasMethod(Action, "Call")
			Target.Add(Row.label, Live ? Action : _AiOffVariant_Inert)
		}
		if Row.state & AI_OFF_MF_CHECKED
			Target.Check(Position . "&")
		if !Live
			Target.Disable(Position . "&")
	}
	return Target
}

; A parent stays open when one of its rows is live (the agent mode choices).
_AiOffVariant_HasLiveRow(Child) {
	global AI_OFF_MF_GRAYED, AI_OFF_MF_SEPARATOR
	loop TrayMenuHandleItemCount(Child.Handle) {
		State := TrayMenuHandleItemState(Child.Handle, A_Index - 1)
		if !(State & (AI_OFF_MF_GRAYED | AI_OFF_MF_SEPARATOR))
			return true
	}
	return false
}

; A greyed row never runs; the callback only satisfies Menu.Add.
_AiOffVariant_Inert(*) {
	throw Error("A greyed AI-off menu row was invoked.")
}

/**
 * Saves one AI or agent switch the variant offers, then reloads into the full
 * graph that serves it.
 * @param {String} Key The [llm] key: "enabled" or "agent_mode".
 * @param {Any} Value The stored value.
 * @returns {Boolean} True when the reload was launched.
 */
AiOffVariant_CommitAndReload(Key, Value, *) {
	global ConfigurationFile
	; A pause stops typing; the switch-on waits for resume as in the full menu.
	if A_IsSuspended {
		LoggerInfo("AiOffVariant", "The {1} switch waits for resume.", Key)
		return false
	}
	if !ConfigCommitUpdates(ConfigurationFile, [{ Section: "llm", Key: Key, Value: Value }],
			"the AI-off variant's '" . Key . "' switch", 0, 0, _AiOffVariant_Publish.Bind(Key, Value))
		return false
	AiOffVariant_Clear()
	LoggerInfo("AiOffVariant", "llm.{1} saved; reloading into the full AI runtime graph.", Key)
	return ReloadPreservingSuspend()
}

; Keeps the in-memory feature tree in step, so a full save before the reload
; cannot write the previous value back.
_AiOffVariant_Publish(Key, Value) {
	global Features
	Features["llm"][Key] := Key == "enabled" ? true : Value
}
