; menu/engine/dispatcher.ahk

; ==============================================================================
; MODULE: Menu Dispatcher Bypass
; DESCRIPTION:
; Works around the pre-existing AHK 2.0 issue where tray-menu callbacks are
; silently dropped on a random ~30-50% of clicks. Full diagnosis lives in
; the project memory file ``project_ahk_menu_dispatcher_drop.md``: WM_COMMAND
; arrives at AHK's hidden window but AHK's internal WM_COMMAND -> callback
; dispatcher fails to fire the registered callback, with no error or warning.
; Adding ``Critical`` and deferring with ``SetTimer(-1)`` failed to fix it in earlier
; attempts; ``A_MaxThreads``, tried too, is no variable of AutoHotkey v2.
;
; FEATURES & RATIONALE:
; 1. Parallel dispatch table: every menu callback registered through
;    ``RegisterMenuItem(MenuObj, ItemName, Callback)`` is recorded in a
;    global Map keyed by the Win32 menu-item ID (read back from
;    ``MenuObj.Handle`` via ``GetMenuItemID`` right after ``Menu.Add``).
; 2. Dispatch retry on WM_COMMAND: an ``OnMessage(0x0111)`` handler
;    schedules a delayed check after every menu click; if AHK's own
;    dispatcher hasn't fired the callback within 150 ms, we call it
;    ourselves from a fresh ``SetTimer`` thread (which has its own pseudo-
;    thread slot and is therefore not subject to whatever queue saturation
;    is causing AHK's drop).
; 3. No double-fire: the wrapped callback bumps a per-ItemId "last fire"
;    timestamp on entry. The delayed check compares the pre-click value
;    captured in the OnMessage handler against the post-delay one — if
;    they differ, AHK did dispatch and the retry is a no-op.
; 4. Opt-in: only callbacks registered via ``RegisterMenuItem`` get the
;    bypass treatment. Ad-hoc ``Menu.Add(...)`` calls keep AHK's native
;    (sometimes-flaky) dispatch — fine for items that aren't user-facing
;    toggles or that the user can re-click without consequence.
;
; ID DISCOVERY: AHK 2.0 exposes the Win32 HMENU on ``Menu.Handle``. We do
; a two-step add — first a placeholder to let AHK allocate the item ID,
; read the ID via ``GetMenuItemID``, then a second ``Menu.Add`` with the
; same item name to replace the placeholder's callback with the tracked
; wrapper. Repeating ``Menu.Add`` with the same name modifies the
; existing item (per AHK 2.0 docs) rather than creating a duplicate, so
; the ID stays stable across the two calls.
;
; DEPENDENCIES: ``#MaxThreads`` should already be bumped well above the
; default 10 in Ergoptia.ahk so the retry SetTimer can actually find a
; free slot to run on (otherwise the bypass itself would get dropped).
;
; ─────────────────────────────────────────────────────────────────────────────
; WHEN TO USE WHICH
; ─────────────────────────────────────────────────────────────────────────────
;
; Use ``RegisterMenuItem(Menu, Label, Callback)`` for EVERY menu item that
; carries a real user-actionable callback. The dispatcher drop bug is silent
; and intermittent, so even items that "feel safe to lose a click on" should
; go through the wrapper — the cost is one Map entry per item, the upside is
; "no clicks ever vanish."
;
; Keep raw ``Menu.Add(...)`` for the three cases where the drop has no
; observable effect:
;
;   1. **Separator** — ``Menu.Add()`` with no args. No callback at all.
;   2. **Container submenu** — ``Menu.Add("Title", SubMenu)`` where SubMenu
;      is a Menu object. Clicking just opens the child; nothing to dispatch.
;   3. **Display-only header** — ``Menu.Add(Label, (*) => 0)`` or
;      ``(*) => NoAction()``. Decorative label, usually immediately followed
;      by ``Menu.Disable(Label)`` so the user can't click it anyway.
;
; Quick decision: "does this Add carry a user-visible action behind it?"
; Yes → ``RegisterMenuItem``. No → raw ``Menu.Add`` is fine.
;
; The day AHK 2.0 fixes its dispatcher drop, ``RegisterMenuItem`` can be
; aliased to a thin pass-through to ``Menu.Add`` and the whole bypass
; (callbacks Map + OnMessage handler + SetTimer retry) can be deleted
; without changing a single call site.
; ==============================================================================

#Include command_origin.ahk
#Include startup_commands.ahk
#Include reload_replay.ahk
#Include row_entries.ahk
#Include item_ref.ahk





; ========================
; ========================
; ======= 1/ State =======
; ========================
; ========================

; Maps Win32 menu-item ID (LOWORD of WM_COMMAND wParam) to the ORIGINAL
; user callback. Populated by RegisterMenuItem at menu-build time, read by
; the OnMessage retry handler when it needs to bypass AHK's drop.
global _MenuDispatchCallbacks := Map()

; Maps menu-item ID to the timestamp of its most recent dispatch (whether
; via AHK's native path or our bypass). Used by _DispatchIfMissed to
; detect whether AHK's own dispatcher beat the retry timer.
global _MenuDispatchLastFire := Map()

; Every rebuild advances the dispatcher epoch.  A fallback timer is bound to
; the epoch and registration token it observed, never to a recyclable native
; command ID alone.
global _MenuDispatcherEpoch := 0
global _MenuDispatchTokens := Map()
global _MenuDispatchTokenCounter := 0
global _MenuDispatchClickSequences := Map()
; The click sequence the bypass dispatch already ran, per ItemId. AutoHotkey
; can still deliver that same click natively afterwards (its dispatcher was
; late, not dropping it); that delivery must not run the command a second time.
; A Pause clicked while paused resumed through the bypass, then paused again
; 426 ms later when the native delivery arrived (the maintainer, 2026-11-17).
global _MenuDispatchBypassedClicks := Map()

; Every HMENU an item has been registered into. MenuDispatcher_PruneMenu folds
; these handles into its live set because liveness is OWNERSHIP, not tray
; reachability: this driver builds its submenus DETACHED on purpose
; (InitSubMenus / initMenu register into fresh Menu() objects and only attach
; them at TrayMenuStage_Publish), so between the first registration and
; publication every new item is invisible to a walk that starts at A_TrayMenu.
; LLM_Menu_Build prunes from a SetTimer thread that preempts the deliberately
; non-Critical tray build on every boot, and it used to delete hundreds of live
; registrations inside that window; _TrackedDispatch's token fence then refuses
; the click and _OnMenuCommandWmCommand returns before arming the retry, so the
; item is permanently dead with nothing logged at any level.
global _MenuDispatchOwnerHandles := Map()
global MENU_DISPATCH_OWNER_PROPERTY := "__ErgoptiMenuDispatcherOwner"

; Hard ceiling on retry delay (ms) — long enough for any reasonable AHK
; dispatch latency, short enough that the user doesn't perceive the
; recovered click as laggy. 60ms is sufficient: AHK always dispatches
; within the first few ms when it does so; anything above ~20ms means a
; drop has already occurred. The original 150ms was overly conservative.
global _MENU_RETRY_DELAY_MS := 60

; A command clicked while a configuration write is in progress waits for that
; write: the delay between two looks and how many are made, ten seconds in
; all, as for a reload asked during a write (core/lifecycle/engine/reload/deferral.ahk).
global MENU_COMMAND_DEFERRAL_RETRY_MS := 100
global MENU_COMMAND_DEFERRAL_MAX_ATTEMPTS := 100

; Check rows register the predicate that draws their checkmark, keyed by native
; item ID and fenced by registration token. A click records the state it asks
; for (the opposite of the checkmark it was made on), so a command that runs
; late (behind a write, after startup, in a reload successor) does not flip a
; state an earlier click already set (menu-toggle-replay-double-flip).
global _MenuDispatchCheckedFns := Map()
global MENU_DISPATCH_MF_CHECKED := 0x8





; ===============================
; ===============================
; ======= 2/ Registration =======
; ===============================
; ===============================

; Clear both dispatch Maps. MUST be called at the very start of any tray
; rebuild (RebuildTrayMenu / BuildTrayMenuDeferred) BEFORE A_TrayMenu.Delete()
; and the InitSubMenus()/initMenu() re-registration pass. AHK allocates menu
; command IDs from an internal pool and REUSES freed IDs after Menu.Delete().
; If the stale entries survive a rebuild, a reused ID can map to a DIFFERENT
; item's callback: _DispatchIfMissed's double-fire guard compares an
; ExpectedLastFire snapshotted at click time (often 0 for a first click)
; against _MenuDispatchLastFire[ItemId], which RegisterMenuItem resets to 0 for
; the reused ID — so the 0 == 0 guard passes and the WRONG callback fires.
; Resetting here guarantees a reused ID always maps to the current item or is
; absent (so _DispatchIfMissed's Has() guard no-ops). Also prevents the
; unbounded growth of both Maps when a rebuild shrinks the menu and never
; re-registers the dropped IDs.
MenuDispatcher_Reset() {
		global _MenuDispatchCallbacks, _MenuDispatchLastFire, _MenuDispatcherEpoch, _MenuDispatchTokens, _MenuDispatchClickSequences, _MenuDispatchOwnerHandles
		global _MenuDispatchBypassedClicks
		global _MenuDispatchCheckedFns
		_MenuDispatcherEpoch += 1
		_MenuDispatchCallbacks := Map()
		_MenuDispatchLastFire  := Map()
		_MenuDispatchTokens    := Map()
		_MenuDispatchCheckedFns := Map()
		MenuReloadReplay_ClearIdentities()
		MenuItemRef_ClearGreyed()
		MenuRowEntry_Clear()
		_MenuDispatchClickSequences := Map()
		_MenuDispatchBypassedClicks := Map()
		; Nothing is tracked any more, so the ownership set must go with it —
		; otherwise handles from the retired generation keep being walked forever.
		_MenuDispatchOwnerHandles := Map()
}

; Advance the retry epoch before replacing the tray tree, without clearing the
; registrations belonging to detached submenus that are about to be published.
; A full Reset() is only safe before *any* new menu item has been registered;
; staged rebuilds intentionally register their child menus while the old tray
; remains live.  Clearing those Maps here would make every staged callback a
; silent native-dispatch-only item after publication.
MenuDispatcher_BeginReplacement() {
		global _MenuDispatcherEpoch, _MenuDispatchClickSequences, _MenuDispatchBypassedClicks
		_MenuDispatcherEpoch += 1
		_MenuDispatchClickSequences := Map()
		_MenuDispatchBypassedClicks := Map()
}

; Per-menu prune for rebuilders that delete + repopulate a SINGLE menu in place
; (e.g. LLM_Menu_Build), as opposed to a full tray rebuild that can call
; MenuDispatcher_Reset(). Call this right AFTER MenuObj.Delete(): the deleted
; items' IDs are gone from the live HMENU, so any _MenuDispatchCallbacks /
; _MenuDispatchLastFire / retry-sequence entry NOT in the current GetMenuItemID set for THIS
; menu is dead and is dropped. A global reset cannot be used here because the
; other live menus (main tray, language submenu) keep their registered items
; and must retain their dispatch entries. Without this prune the two Maps grow
; without bound across the very frequent LLM-menu rebuilds (each rebuild adds
; fresh IDs and the previous pass's IDs are never re-added once the item count
; shrinks). Reuses freed IDs are still re-added by RegisterMenuItem during the
; same rebuild, so live items keep their tracking.
;
; An ID counts as live when it is present in ANY menu the driver has registered
; into — this menu, the tray, or a submenu still detached from it — not merely in
; the ones the tray can reach right now. Tray reachability alone is wrong here
; because the driver builds its submenus detached and publishes them at the end,
; and this prune runs from a timer thread that lands inside that window.
MenuDispatcher_PruneMenu(MenuObj) {
		global _MenuDispatchCallbacks, _MenuDispatchLastFire, _MenuDispatchTokens, _MenuDispatchClickSequences, _MenuDispatchOwnerHandles
		global _MenuDispatchCheckedFns, _MenuDispatchBypassedClicks

		; Collect the IDs currently live in this menu's HMENU.
		LiveIds := Map()
		try {
				HMENU := MenuObj.Handle
				if (HMENU) {
						Count := DllCall("GetMenuItemCount", "ptr", HMENU, "int")
						Loop Count {
								Id := DllCall("GetMenuItemID", "ptr", HMENU, "int", A_Index - 1, "uint")
								if (Id and Id != 0xFFFFFFFF) {
										LiveIds[Id] := true
								}
						}
				}
		} catch {
				; Menu.Handle may be unavailable — without a reliable live set we cannot
				; tell live IDs from dead ones, so skip the prune rather than risk
				; dropping a still-registered item's tracking.
				return
		}

		; Fold in EVERY ID live anywhere in the tray, collected in a SINGLE recursive
		; walk. An ID owned by ANOTHER menu has no entry in this menu's LiveIds, so
		; without this it would look dead and be wrongly pruned. The previous code
		; asked _MenuDispatchIdIsLiveAnywhere(Id) PER tracked ID — each a full
		; recursive descent of the whole tray — making the prune O(tracked x tray):
		; with hundreds of tracked items it cost ~0.6 s warm and up to ~6 s at boot
		; (the dominant term in LLM_Menu_Build latency). One walk + O(1) lookups is
		; O(tray + tracked) (menu-prune-quadratic-tray-walk).
		TrayWalked := false
		try {
				TrayHandle := A_TrayMenu.Handle
				if (TrayHandle) {
						_MenuDispatchCollectLiveIds(TrayHandle, LiveIds, Map())
						TrayWalked := true
				}
		} catch {
				; Tray handle unavailable — fall through to the guard below.
		}
		; Without a reliable whole-tray live set we cannot tell an ID owned by another
		; live menu from a freed one, so skip the prune rather than drop a live entry.
		if (!TrayWalked)
				return

		; Fold in every menu an item has been registered INTO, not only the ones the
		; tray can currently reach. The tray walk above answers "is this id on screen
		; right now", but the driver registers its submenus DETACHED and publishes
		; them later, so during a rebuild every freshly registered id looks dead to
		; it. LLM_Menu_Build's prune runs from a SetTimer thread that lands inside
		; that window on every boot, and the ids it deleted there belonged to items
		; that were very much alive — the click then vanishes with no log at all
		; (menu-prune-kills-detached-registrations). Walking the owning menus instead
		; makes liveness ownership-based, which is the property the prune actually
		; needs. A handle whose Menu object has been released fails
		; GetMenuItemCount, so its ids stay correctly dead and the set self-heals.
		try {
				OwnerSeen := Map()
				DeadHandles := []
				for OwnerHandle in _MenuDispatchOwnerHandles {
						if (DllCall("GetMenuItemCount", "ptr", OwnerHandle, "int") < 0) {
								DeadHandles.Push(OwnerHandle)
								continue
						}
						_MenuDispatchCollectLiveIds(OwnerHandle, LiveIds, OwnerSeen)
				}
				for OwnerHandle in DeadHandles {
						_MenuDispatchOwnerHandles.Delete(OwnerHandle)
				}
		} catch {
				; Without the complete ownership set we cannot tell a detached-but-live
				; id from a freed one, so skip the prune rather than delete a live entry
				; — the same policy as the two bail-outs above.
				return
		}

		; Drop every tracked ID no longer live in this menu OR anywhere in the tray.
		; Collect dead IDs first to avoid mutating the Map during enumeration.
		DeadIds := []
		for Id in _MenuDispatchCallbacks {
				if !LiveIds.Has(Id) {
						DeadIds.Push(Id)
				}
		}
		for Id in DeadIds {
				_MenuDispatchCallbacks.Delete(Id)
				MenuReloadReplay_ForgetIdentity(Id)
				if _MenuDispatchCheckedFns.Has(Id)
						_MenuDispatchCheckedFns.Delete(Id)
				if _MenuDispatchLastFire.Has(Id) {
						_MenuDispatchLastFire.Delete(Id)
				}
				if _MenuDispatchTokens.Has(Id) {
						_MenuDispatchTokens.Delete(Id)
				}
				if _MenuDispatchClickSequences.Has(Id) {
						_MenuDispatchClickSequences.Delete(Id)
				}
				if _MenuDispatchBypassedClicks.Has(Id)
						_MenuDispatchBypassedClicks.Delete(Id)
		}
		if (DeadIds.Length > 0) {
				try LoggerDebug("MenuDispatcher",
						"Pruned {1} dead menu-item ID(s) after a single-menu rebuild.", DeadIds.Length)
		}
}

; Collects every live menu-item ID reachable from HMENU into LiveSet, descending
; into every popup submenu recursively (depth-unlimited — items live at depth 2-3,
; e.g. Shortcuts → modifier_combos → items, must be collected or PruneMenu would
; wrongly drop their tracking; F07 deep-liveness). Seen guards against cyclic
; HMENU references. One pass replaces the old per-ID _MenuDispatchIdIsLiveAnywhere
; search that made the prune O(tracked x tray) (menu-prune-quadratic-tray-walk).
_MenuDispatchCollectLiveIds(HMENU, LiveSet, Seen) {
		if (Seen.Has(HMENU))
				return
		Seen[HMENU] := true
		try {
				Count := DllCall("GetMenuItemCount", "ptr", HMENU, "int")
				Loop Count {
						Pos := A_Index - 1
						Id := DllCall("GetMenuItemID", "ptr", HMENU, "int", Pos, "uint")
						if (Id and Id != 0xFFFFFFFF)
								LiveSet[Id] := true
						Sub := DllCall("GetSubMenu", "ptr", HMENU, "int", Pos, "ptr")
						if (Sub)
								_MenuDispatchCollectLiveIds(Sub, LiveSet, Seen)
				}
		} catch {
				; Probe failure mid-walk — stop descending this branch. Same exposure as the
				; prior per-ID probe: an unreachable live ID may then be treated as dead.
		}
}

; Record the HMENU an item has just been registered into, so
; MenuDispatcher_PruneMenu can recognise it as live even while its menu is still
; detached from the tray. Called by every registrar; keeping it in one helper is
; what makes the ownership set complete, and an incomplete set is exactly how
; the prune came to delete live registrations in the first place.
_MenuDispatchTrackOwner(MenuObj) {
		global _MenuDispatchOwnerHandles, MENU_DISPATCH_OWNER_PROPERTY
		HMENU := MenuObj.Handle
		if !HMENU
				throw Error("A registered menu requires a native handle.")
		; The ledger must not keep old menus alive. The shared opaque receipt has
		; no Menu or callback reference, and a recycled handle cannot inherit it.
		if Object.Prototype.HasOwnProp.Call(MenuObj, MENU_DISPATCH_OWNER_PROPERTY) {
				Receipt := _MenuDispatchOwnerReceipt(MenuObj)
				if !(Receipt is Object)
						throw Error("The registered menu lifetime receipt is invalid.")
		} else {
				Receipt := {}
				Object.Prototype.DefineProp.Call(MenuObj, MENU_DISPATCH_OWNER_PROPERTY, {Value: Receipt})
		}
		_MenuDispatchOwnerHandles[HMENU] := Receipt
}

/** Reads only the native object's own data receipt, without invoking a getter. */
_MenuDispatchOwnerReceipt(MenuObj) {
		global MENU_DISPATCH_OWNER_PROPERTY
		if !Object.Prototype.HasOwnProp.Call(MenuObj, MENU_DISPATCH_OWNER_PROPERTY)
				return false
		Descriptor := Object.Prototype.GetOwnPropDesc.Call(MenuObj, MENU_DISPATCH_OWNER_PROPERTY)
		return Object.Prototype.HasOwnProp.Call(Descriptor, "Value") ? Descriptor.Value : false
}

/** Resolves a live registered Menu only when its lifetime receipt still matches. */
_MenuDispatchResolveOwner(Handle, Receipt) {
		if !(Receipt is Object) || DllCall("GetMenuItemCount", "ptr", Handle, "int") < 0
				return false
		NativeOwner := MenuFromHandle(Handle)
		return NativeOwner is Menu && _MenuDispatchOwnerReceipt(NativeOwner) == Receipt ? NativeOwner : false
}

/**
 * Releases registered menus only after the driver's last shutdown refusal gate.
 * All admitted objects stay strongly held until deletion and ordinary pruning
 * finish. Flat deletion detaches borrowed children without deleting their rows.
 * @param {Menu} RootMenu Explicitly owned root; the production default is the tray.
 */
MenuDispatcher_Shutdown(RootMenu := unset) {
		global _MenuDispatchOwnerHandles
		; The WM_COMMAND hook goes first: an exit decided inside the open tray menu
		; still receives the click that closed it while the variables are freed
		; (MenuPopulation_Shutdown).
		OnMessage(0x0111, _OnMenuCommandWmCommand, 0)
		PreviousCritical := Critical("On")
		try {
				Root := IsSet(RootMenu) ? RootMenu : A_TrayMenu
				if !(Root is Menu)
						throw TypeError("Terminal menu retirement requires its owned root.")
				Registry := _MenuDispatchOwnerHandles
				Owners := [[Root, Root.Handle, _MenuDispatchOwnerReceipt(Root)]], Stale := []
				for Handle, Receipt in Registry {
						NativeOwner := _MenuDispatchResolveOwner(Handle, Receipt)
						if NativeOwner && NativeOwner != Root
								Owners.Push([NativeOwner, Handle, Receipt])
						else if !NativeOwner
								Stale.Push([Handle, Receipt])
				}
				; Retire stale bookkeeping without touching an unauthenticated menu.
				for Entry in Stale
						if Registry.Has(Entry[1]) && Registry[Entry[1]] == Entry[2]
								Registry.Delete(Entry[1])
				Failure := 0
				for Entry in Owners {
						try {
								NativeOwner := Entry[1], Handle := Entry[2], Receipt := Entry[3]
								if NativeOwner != Root && _MenuDispatchOwnerReceipt(NativeOwner) != Receipt
										throw Error("A registered menu changed ownership during terminal retirement.")
								Menu.Prototype.Delete.Call(NativeOwner)
								if DllCall("GetMenuItemCount", "ptr", Handle, "int") != 0
										throw Error("A registered menu retained native rows during terminal retirement.")
								if Registry.Has(Handle) && Registry[Handle] == Receipt
										&& _MenuDispatchOwnerReceipt(NativeOwner) == Receipt
										Registry.Delete(Handle)
						} catch as Err {
								if !Failure
										Failure := Err
						}
				}
				try {
						if _MenuDispatchOwnerHandles != Registry
								throw Error("The dispatch registry changed during terminal menu retirement.")
						MenuDispatcher_PruneMenu(Root)
				} catch as Err {
						if !Failure
								Failure := Err
				}
				if Failure
						throw Failure
		} finally Critical(PreviousCritical)
}

; Add a menu item that participates in the dispatch bypass. Behaves like
; ``MenuObj.Add(ItemName, Callback)`` but additionally records the
; callback so the OnMessage handler can re-dispatch if AHK drops the
; click. Returns 1 on successful tracking, 0 if the item was added but
; its ID could not be discovered (in which case AHK's native dispatch is
; the only path: _TrackedDispatch runs such a row without its fences).
RegisterMenuItem(MenuObj, ItemName, Callback, ReplayIdentity := "", CheckedFn := 0) {
		if !(ReplayIdentity is String)
				throw TypeError("A menu replay identity must be a String.")
		_MenuDispatchRequireCheckedFn(CheckedFn)
		global _MenuDispatchCallbacks, _MenuDispatchLastFire, _MenuDispatcherEpoch, _MenuDispatchTokens, _MenuDispatchTokenCounter

		; To avoid the double-Add penalty (placeholder then replace), we use a
		; mutable object to capture the ItemId AFTER the Add call, while the
		; closure is already registered.
		TrackedObj := { ItemId: 0, Callback: Callback, Epoch: _MenuDispatcherEpoch, Token: 0 }
		Wrapper    := (Args*) => _TrackedDispatch(TrackedObj, Args*)

		; A new label appends exactly one native item. Record the count on both sides
		; so the common path resolves its ID in O(1); only a duplicate-label update
		; keeps the count unchanged and needs the defensive unique-name scan.
		CountBefore := _MenuItemCount(MenuObj)
		try {
				MenuObj.Add(ItemName, Wrapper)
		} catch as Err {
				; No caller checks this return — the item simply never appears. Without
				; a log the only symptom is a missing tray entry with no trace at all.
				try LoggerError("MenuDispatcher", "Menu.Add failed for '{1}': {2}", ItemName, Err.Message)
				return 0
		}
		CountAfter := _MenuItemCount(MenuObj)
		ItemId := (CountBefore >= 0 and CountAfter = CountBefore + 1)
				? _MenuItemIdAtPosition(MenuObj, CountAfter - 1)
				: 0
		; AHK Menu.Add with an already-present label modifies in place and does not
		; grow the menu; binding CountAfter-1 would then target another row. Another
		; row may bear the same caption: the first one is the row AutoHotkey updated.
		if (!ItemId)
				ItemId := _MenuItemIdUpdatedByName(MenuObj, ItemName)
		if (!ItemId) {
				try LoggerWarn("MenuDispatcher", "No menu row found for '{1}' - AutoHotkey alone delivers its clicks (no bypass).", ItemName)
				return 0
		}

		; Update the mutable object so the already-registered closure knows its ID
		TrackedObj.ItemId := ItemId
		_MenuDispatchTokenCounter += 1
		TrackedObj.Token := _MenuDispatchTokenCounter
		_MenuDispatchCallbacks[ItemId] := Callback
		_MenuDispatchLastFire[ItemId]  := 0
		_MenuDispatchTokens[ItemId]    := TrackedObj.Token
		MenuReloadReplay_RegisterIdentity(ItemId, TrackedObj.Token, ReplayIdentity)
		_MenuDispatchRegisterCheckedFn(ItemId, TrackedObj.Token, CheckedFn)
		_MenuDispatchTrackOwner(MenuObj)
		return 1
}

_MenuDispatchRequireCheckedFn(CheckedFn) {
		if (CheckedFn is Integer) && CheckedFn == 0
				return
		if !HasMethod(CheckedFn, "Call")
				throw TypeError("A menu checkmark predicate must be callable or 0.")
}

_MenuDispatchRegisterCheckedFn(ItemId, Token, CheckedFn) {
		global _MenuDispatchCheckedFns
		if _MenuDispatchCheckedFns.Has(ItemId)
				_MenuDispatchCheckedFns.Delete(ItemId)
		if HasMethod(CheckedFn, "Call")
				_MenuDispatchCheckedFns[ItemId] := {Token: Token, Fn: CheckedFn}
}

; The checkmark predicate of the live registration, or 0 for a plain row.
_MenuDispatchCheckedFnOf(ItemId, Token) {
		global _MenuDispatchCheckedFns, _MenuDispatchTokens
		if !_MenuDispatchCheckedFns.Has(ItemId) || !_MenuDispatchTokens.Has(ItemId)
				|| _MenuDispatchTokens[ItemId] != Token
				return 0
		Entry := _MenuDispatchCheckedFns[ItemId]
		return Entry.Token == Token ? Entry.Fn : 0
}

/**
 * The registration a click hands to MenuCommandRun. A check row also records
 * the state the click asks for: the opposite of the checkmark the user saw on
 * the native row, or of the live predicate when the click arrives without its
 * menu (the bypass dispatch of a dropped click).
 * @param {Integer} ItemId Native item ID.
 * @param {Integer} Token Registration token.
 * @param {Array} Args The arguments AutoHotkey gave the row (Name, Position, Menu).
 * @returns {Object} {ItemId, Token} plus Desired (0 or 1) for a check row.
 */
_MenuDispatchClickRegistration(ItemId, Token, Args) {
		Registration := {ItemId: ItemId, Token: Token}
		CheckedFn := _MenuDispatchCheckedFnOf(ItemId, Token)
		if !CheckedFn
				return Registration
		Shown := -1
		if Args.Length >= 3 && (Args[3] is Menu) && (Args[2] is Integer) && Args[2] > 0 {
				Flags := 0xFFFFFFFF
				try Flags := TrayMenuHandleItemState(Args[3].Handle, Args[2] - 1)
				if Flags != 0xFFFFFFFF
						Shown := (Flags & MENU_DISPATCH_MF_CHECKED) ? 1 : 0
		}
		if (Shown < 0) {
				try Shown := CheckedFn.Call() ? 1 : 0
				catch as Err {
						try LoggerError("MenuDispatcher", "The checkmark of menu item {1} could not be read: {2}; its click runs as a plain toggle.",
								ItemId, Err.Message)
						return Registration
				}
		}
		Registration.Desired := Shown ? 0 : 1
		return Registration
}

; Whether a late check-row command would only re-apply the state its click
; asked for. Running it would toggle that state back: two clicks, one of them
; delayed, cancelled each other and the row « did nothing ».
_MenuCommandAlreadyApplied(Registration) {
		if !IsObject(Registration) || !Registration.HasOwnProp("Desired")
				return false
		CheckedFn := _MenuDispatchCheckedFnOf(Registration.ItemId, Registration.Token)
		if !CheckedFn
				return false
		try Current := CheckedFn.Call() ? 1 : 0
		catch as Err {
				try LoggerError("MenuDispatcher", "The checkmark of menu item {1} could not be read before its command: {2}; the command runs.",
						Registration.ItemId, Err.Message)
				return false
		}
		if Current != Registration.Desired
				return false
		try LoggerInfo("MenuDispatcher", "Menu command skipped: its row is already {1}, the state its click asked for.",
				Current ? "checked" : "unchecked")
		return true
}

_TrackedDispatch(TrackedObj, Args*) {
		global _MenuDispatchLastFire, _MenuDispatchTokens
		; A row whose id was never found has no registration to compare with, and no
		; retry: this delivery is the only one its click gets.
		if !TrackedObj.ItemId {
				MenuCommandRun(TrackedObj.Callback, Args)
				return
		}
		; Fenced on ItemId + TOKEN. The registration-time epoch used to be part of
		; this test and had to come out, because it contradicted the intent
		; TrayMenuStage_Publish states in its own comment: "retain dispatcher entries
		; for detached child menus that were registered during staging".
		;
		; A_TrayMenu.Delete() clears only the TOP level. Child Menu objects survive a
		; publish with their native IDs and their token entries intact — deliberately,
		; which is why BeginReplacement does not clear the token maps. But every
		; submenu item is registered BEFORE the epoch bump (RebuildTrayMenu calls
		; InitSubMenus, then initMenu reaches Publish), and initMenu is also called
		; ALONE from the updater's tray refresh and from lifecycle. So those items sat
		; at the previous epoch and this guard rejected their native dispatch.
		;
		; They still fired — the 60 ms retry rescued them — so the symptom was not a
		; dead menu but a corrupted signal: every submenu click paid that delay and
		; logged "AHK drop detected", which is the one diagnostic this module exists
		; to produce. A real AHK drop became indistinguishable from an epoch-fenced
		; no-op.
		;
		; Token identity carries the staleness guarantee on its own: a replacement
		; registration on the same native ItemId writes a NEW token, so a stale
		; TrackedObj can never match. The epoch remains meaningful in
		; _DispatchIfMissed, where it is captured at CLICK time rather than at
		; registration time and correctly voids a retry that spans a rebuild.
		if (_MenuDispatchTokens.Has(TrackedObj.ItemId)
				and _MenuDispatchTokens[TrackedObj.ItemId] = TrackedObj.Token) {
				if MenuDispatchClickAlreadyBypassed(TrackedObj.ItemId) {
						try LoggerInfo("MenuDispatcher",
								"Late native delivery of ItemId={1}: its bypass dispatch already ran the click, nothing done.", TrackedObj.ItemId)
						return
				}
				_MenuDispatchLastFire[TrackedObj.ItemId] := A_TickCount
				MenuCommandRun(TrackedObj.Callback, Args, 0, 0, 0,
						_MenuDispatchClickRegistration(TrackedObj.ItemId, TrackedObj.Token, Args))
		}
}

; Runs a menu command now, or once the configuration write it interrupted has
; ended. AutoHotkey runs no timer while a menu is open, so a save that came due
; meanwhile starts the moment the menu closes, and the clicked row's command
; then interrupts it: the writer keeps its lease until this thread returns, and
; a command that needs one could only be refused (« another configuration
; transaction is already in progress », with an error window and the setting
; lost). The command therefore returns at once and a one-shot timer runs it
; when the write has ended. The wait is bounded: a lease that is never released
; lets the command run and report its own refusal.
; @param Callback {Func} The row's command.
; @param Args {Array} The arguments AutoHotkey gave the row.
; @param Attempt {Integer} Looks made so far; 0 for the click itself.
; @param BusyFn {Func} Test seam: whether a configuration write is in progress.
; @param ArmFn {Func} Test seam for the one-shot timer, TimerArmOneShotMs by default.
; @param Registration {Object|Integer} Optional native item identity retained through startup and write deferral.
; @param HeldKey {Integer} The reload hand-off key of a command waiting for a reload successor, 0 otherwise.
; @returns {Any} What the command returned, "" when deferred or handed to a reload successor, false when its registration retired.
/** Freezes the accepted item/token without retaining a native Menu object. */
_MenuCommandRegistrationSnapshot(Registration) {
		if (Registration is Integer) && Registration == 0
				return 0
		if !(Registration is Object) || !Registration.HasOwnProp("ItemId")
				|| !Registration.HasOwnProp("Token")
				throw TypeError("A menu command registration requires an item and token.")
		AcceptedItem := Registration.ItemId
		AcceptedToken := Registration.Token
		if !(AcceptedItem is Integer) || AcceptedItem <= 0
				|| !(AcceptedToken is Integer) || AcceptedToken <= 0
				throw TypeError("A menu command registration requires positive integer identity.")
		Snapshot := {ItemId: AcceptedItem, Token: AcceptedToken}
		if Registration.HasOwnProp("Desired") {
				Desired := Registration.Desired
				if !(Desired is Integer) || (Desired != 0 && Desired != 1)
						throw TypeError("A menu click's requested check state must be 0 or 1.")
				Snapshot.Desired := Desired
		}
		return Snapshot
}

/**
 * Whether a menu command must wait before it runs: a configuration write or
 * read is in progress, or a terminal transition (a scoped configuration
 * commit, a reload preflight) is still on its way to a successor launch or a
 * release. AutoHotkey lets the tray open over such a transition, and the
 * click then runs on top of the thread that owns it, so the command could
 * only be refused (« another configuration transaction is already in
 * progress », seen on 2026-10-22 when the private-browsing filter was clicked
 * during a scoped commit). Once the successor launched, MenuReloadReplay_Hold
 * hands the command over instead; a barrier retained after a failed rollback
 * lasts until exit, so waiting for it would only delay the refusal.
 * @returns {Boolean}
 */
MenuCommandConfigBusy() {
		if ConfigMutationBusy()
				return true
		return _ConfigWriteTerminalIsActive() && !ReloadTerminalHandoffActive()
				&& !(ConfigTransitionRetainedBarrier() is Object)
}

/** Checks the actual dispatcher token table; legacy commands explicitly pass zero. */
_MenuCommandRegistrationCurrent(Registration) {
		global _MenuDispatchTokens
		if (Registration is Integer) && Registration == 0
				return true
		if !(Registration is Object)
				return false
		PreviousCritical := Critical("On")
		try return _MenuDispatchTokens.Has(Registration.ItemId)
				&& (_MenuDispatchTokens[Registration.ItemId] is Integer)
				&& _MenuDispatchTokens[Registration.ItemId] == Registration.Token
		finally Critical(PreviousCritical)
}

MenuCommandRun(Callback, Args, Attempt := 0, BusyFn := 0, ArmFn := 0, Registration := 0, HeldKey := 0) {
		global MENU_COMMAND_DEFERRAL_RETRY_MS, MENU_COMMAND_DEFERRAL_MAX_ATTEMPTS
		if !HasMethod(Callback, "Call")
				throw TypeError("A menu command must be callable.")
		Registration := _MenuCommandRegistrationSnapshot(Registration)
		; A command held for a pending reload is identified by its row, not its
		; registration, so a tray rebuild meanwhile does not drop it.
		RefusedPath := 0
		Held := HeldKey ? MenuReloadReplay_Hold(HeldKey, Registration, &RefusedPath) : 0
		; A detached rebuild may keep the old Menu alive through Args. Its token
		; still exists, but only the retained path can identify the current action.
		if RefusedPath is Array
				return MenuReloadReplay_Run(RefusedPath)
		if !Held && !_MenuCommandRegistrationCurrent(Registration) {
				try LoggerWarn("MenuDispatcher", "Menu command refused because its native registration was retired.")
				return false
		}
		; A Reload click made while a reload is in flight joins it: the successor
		; is already loading from what is on disk, so the click is logged and
		; dropped, never held and replayed as a second reload (Linux and macOS
		; follow the same rule).
		if !Held && Callback is MenuStartupReloadCommand && ReloadTerminalHandoffActive() {
			try LoggerInfo("MenuDispatcher", "Menu click on the Reload row joined the reload in flight; no second reload.")
			return ""
		}
		if !Held && MenuStartupCommands_Defer(Callback, Args, Registration)
			return ""
		; From the successor's launch to this instance's exit the terminal barrier
		; owns every configuration path: the command waits for the successor,
		; which replays it (menu/engine/reload_replay.ahk), instead of being refused.
		if !Held
			Held := MenuReloadReplay_Hold(0, Registration)
		if (Held < 0)
				return ""
		if (Held > 0) {
				Arm := HasMethod(ArmFn, "Call") ? ArmFn : TimerArmOneShotMs
				try {
						Arm.Call(_MenuCommandRetry.Bind(Callback, Args, Attempt, BusyFn, ArmFn, Registration, Held), MENU_COMMAND_DEFERRAL_RETRY_MS)
						return ""
				} catch as Err {
						MenuReloadReplay_Release(Held)
						try LoggerError("MenuDispatcher", "The menu command waiting for the reload successor could not be scheduled: {1}; it runs now.", Err.Message)
				}
		}
		Busy := HasMethod(BusyFn, "Call") ? BusyFn.Call() : MenuCommandConfigBusy()
		if (Busy and Attempt < MENU_COMMAND_DEFERRAL_MAX_ATTEMPTS) {
				if (Attempt == 0)
						try LoggerInfo("MenuDispatcher", "Menu command deferred: a configuration write is in progress; it runs when that write ends.")
				Arm := HasMethod(ArmFn, "Call") ? ArmFn : TimerArmOneShotMs
				try {
						Arm.Call(_MenuCommandRetry.Bind(Callback, Args, Attempt + 1, BusyFn, ArmFn, Registration), MENU_COMMAND_DEFERRAL_RETRY_MS)
						return ""
				} catch as Err {
						; No timer, no later run: the command must not be lost.
						try LoggerError("MenuDispatcher", "The deferred menu command could not be scheduled: {1}; it runs now.", Err.Message)
				}
		} else if Busy {
				try LoggerWarn("MenuDispatcher", "The configuration write did not end in {1} ms: the menu command runs and reports its own refusal.",
						Attempt * MENU_COMMAND_DEFERRAL_RETRY_MS)
		} else if (Attempt > 0) {
				try LoggerInfo("MenuDispatcher", "Deferred menu command runs after {1} ms.", Attempt * MENU_COMMAND_DEFERRAL_RETRY_MS)
		}
		; Readiness, scheduling and diagnostics may yield to a root replacement.
		if !_MenuCommandRegistrationCurrent(Registration) {
				try LoggerWarn("MenuDispatcher", "Menu command refused because its native registration retired before delivery.")
				return false
		}
		if _MenuCommandAlreadyApplied(Registration)
				return ""
		return Callback.Call(Args*)
}

; The one-shot timer's callback of a deferred menu command.
_MenuCommandRetry(Callback, Args, Attempt, BusyFn, ArmFn, Registration := 0, HeldKey := 0, *) {
		MenuCommandRun(Callback, Args, Attempt, BusyFn, ArmFn, Registration, HeldKey)
}

; Variant for items added via ``Menu.Insert(BeforeItem, ItemName, Callback)``.
; AHK's Insert places the new item BEFORE the position named in BeforeItem
; (the "1&" / "2&" notation = 1-based position with literal trailing &) and
; shifts everything else down.
;
; BeforeItem accepts AHK's standard syntax: "Nname" / "&n" / "Nn&" — see
; AHK 2.0 Menu.Insert docs.
RegisterMenuItemInsert(MenuObj, BeforeItem, ItemName, Callback, ReplayIdentity := "") {
		if !(ReplayIdentity is String)
				throw TypeError("A menu replay identity must be a String.")
		global _MenuDispatchCallbacks, _MenuDispatchLastFire, _MenuDispatcherEpoch, _MenuDispatchTokens, _MenuDispatchTokenCounter

		; Keep the same registration identity as RegisterMenuItem. _TrackedDispatch
		; atomically fences wrappers from obsolete menu generations; omitting either
		; field here made a click on an inserted item dereference a missing property.
		TrackedObj := { ItemId: 0, Callback: Callback, Epoch: _MenuDispatcherEpoch, Token: 0 }
		Wrapper    := (Args*) => _TrackedDispatch(TrackedObj, Args*)

		try {
				MenuObj.Insert(BeforeItem, ItemName, Wrapper)
		} catch as Err {
				try LoggerError("MenuDispatcher", "Menu.Insert failed for '{1}' before '{2}': {3}", ItemName, BeforeItem, Err.Message)
				return 0
		}

		; Resolve the inserted item's ID by POSITION first. Insert places the new
		; item BEFORE the 1-based position named in BeforeItem ("N&"), so the new
		; item itself lands AT that position (index N-1). Position is unambiguous;
		; the text-match fallback below binds the wrong ID when two items in the
		; same HMENU share a label.
		InsertPos := _ParseInsertPosition(BeforeItem)
		ItemId := 0
		if (InsertPos > 0) {
				ItemId := _MenuItemIdAtPosition(MenuObj, InsertPos - 1)
		}
		; Fall back to a UNIQUE text match only when the position cannot be derived
		; (BeforeItem given as a name, not "N&"). A non-unique label degrades to
		; native dispatch (returns 0) rather than binding the wrong ID.
		if (!ItemId) {
				ItemId := _FindUniqueMenuItemIdByName(MenuObj, ItemName)
		}
		if (!ItemId) {
				; Degrades to native dispatch, which AHK drops 30-50% of the time — the
				; exact failure this module exists to prevent. Its sibling
				; RegisterMenuItem warns here; this path said nothing.
				try LoggerWarn("MenuDispatcher", "Could not resolve an item id for '{1}' — falling back to native dispatch, which AHK drops intermittently.", ItemName)
				return 0
		}

		; Update the mutable object so the already-registered closure knows its ID
		TrackedObj.ItemId := ItemId
		_MenuDispatchTokenCounter += 1
		TrackedObj.Token := _MenuDispatchTokenCounter
		_MenuDispatchCallbacks[ItemId] := Callback
		_MenuDispatchLastFire[ItemId]  := 0
		_MenuDispatchTokens[ItemId]    := TrackedObj.Token
		MenuReloadReplay_RegisterIdentity(ItemId, TrackedObj.Token, ReplayIdentity)
		_MenuDispatchTrackOwner(MenuObj)
		return 1
}

; Parse the leading 1-based position out of AHK's "N&" Insert notation
; (e.g. "1&" -> 1, "2&" -> 2). Returns 0 for the name form ("SomeLabel") or
; any string that does not start with a positive integer followed by "&", so
; the caller falls back to a (unique) text match.
_ParseInsertPosition(BeforeItem) {
		if (Type(BeforeItem) != "String") {
				return 0
		}
		if !RegExMatch(BeforeItem, "^(\d+)&$", &M) {
				return 0
		}
		Pos := Integer(M[1])
		return (Pos >= 1) ? Pos : 0
}

; Read the Win32 ItemId of the entry at a 0-based position via GetMenuItemID.
; Position-based discovery is unambiguous, unlike text matching — two items
; sharing a label cannot collide. Returns 0 when the menu has no handle, the
; index is out of range, or the id is the GetMenuItemID failure sentinel.
_MenuItemIdAtPosition(MenuObj, Index) {
		try {
				HMENU := MenuObj.Handle
				if (!HMENU) {
						return 0
				}
				Count := DllCall("GetMenuItemCount", "ptr", HMENU, "int")
				if (Index < 0 or Index >= Count) {
						return 0
				}
				Id := DllCall("GetMenuItemID", "ptr", HMENU, "int", Index, "uint")
				if (Id and Id != 0xFFFFFFFF) {
						return Id
				}
		} catch {
				; Menu.Handle may be unavailable — degrade to native dispatch.
		}
		return 0
}

; Returns the current item count, or -1 when the native handle cannot be read.
; Kept separate from _MenuItemIdAtPosition so RegisterMenuItem can detect an
; append without enumerating every sibling label.
_MenuItemCount(MenuObj) {
		try {
				HMENU := MenuObj.Handle
				return DllCall("GetMenuItemCount", "ptr", HMENU, "int")
		}
		return -1
}

; The Win32 ItemId of the row a Menu.Add of ItemName just updated, or 0.
; AutoHotkey updates the first row whose name lstrcmpi calls equal, which is the
; "Locale" comparison: « alpha » and « Alpha » name one row.
_MenuItemIdUpdatedByName(MenuObj, ItemName) {
		Loop _MenuItemCount(MenuObj) {
				if !StrCompare(TrayMenuHandleItemCaption(MenuObj.Handle, A_Index - 1), ItemName, "Locale")
						return _MenuItemIdAtPosition(MenuObj, A_Index - 1)
		}
		return 0
}

; Walk a Menu's items and return the Win32 ItemId of the entry whose visible
; text matches ItemName, but ONLY when that text is UNIQUE in the menu. If two
; or more items share the label the match is ambiguous, so this returns 0 —
; the caller then degrades to AHK's native dispatch rather than binding the
; wrong (typically the first-occurrence) ID. Returns 0 when nothing matches or
; Menu.Handle is unavailable. Length-tolerant: GetMenuString tells us how many
; chars to allocate via its return value when nBuffer is 0.
_FindUniqueMenuItemIdByName(MenuObj, ItemName) {
		try {
				HMENU := MenuObj.Handle
				if (!HMENU) {
						return 0
				}
				FoundId := 0
				Matches := 0
				Count := DllCall("GetMenuItemCount", "ptr", HMENU, "int")
				Loop Count {
						Pos := A_Index - 1
						; Probe the required buffer size — first call with nBuffer=0
						; returns the char count (no terminator).
						Required := DllCall("GetMenuStringW", "ptr", HMENU, "uint", Pos,
								"ptr", 0, "int", 0, "uint", 0x0400, "int")
						if (Required <= 0) {
								continue
						}
						Buf := Buffer((Required + 1) * 2, 0)
						DllCall("GetMenuStringW", "ptr", HMENU, "uint", Pos,
								"ptr", Buf, "int", Required + 1, "uint", 0x0400)
						Text := StrGet(Buf, "UTF-16")
						if (Text == ItemName) {
								Id := DllCall("GetMenuItemID", "ptr", HMENU, "int", Pos, "uint")
								if (Id and Id != 0xFFFFFFFF) {
										Matches++
										FoundId := Id
								}
						}
				}
				if (Matches == 1) {
						return FoundId
				}
				if (Matches > 1) {
						try LoggerWarn("MenuDispatcher",
								"Ambiguous insert label (matched {1} items) — degrading to native dispatch.", Matches)
				}
		} catch {
				; Same fallback policy as RegisterMenuItem — bypass coverage
				; silently degrades to AHK's native dispatch.
		}
		return 0
}





; ==========================================
; ==========================================
; ======= 3/ OnMessage retry handler =======
; ==========================================
; ==========================================

; Catches WM_COMMAND for every tray menu click. Snapshots the per-ItemId
; "last fire" timestamp and schedules a delayed check; if AHK's native
; dispatcher beats us to firing the callback, the check sees an updated
; timestamp and is a no-op. Otherwise we dispatch ourselves from the
; SetTimer thread (which gets its own pseudo-thread slot, bypassing
; whatever saturation drops the WM_COMMAND callback).
_OnMenuCommandWmCommand(wParam, lParam, msg, hwnd) {
		global _MenuDispatchCallbacks, _MenuDispatchLastFire, _MENU_RETRY_DELAY_MS, _MenuDispatcherEpoch, _MenuDispatchTokens, _MenuDispatchClickSequences

		ItemId := wParam & 0xFFFF
		; BN_CLICKED also has notification code zero. Only lParam distinguishes
		; that control notification from a real menu selection.
		if !MenuCommandOrigin_IsMenuSelection(wParam, lParam) {
				return
		}
		if !_MenuDispatchCallbacks.Has(ItemId) {
				return
		}
		if !_MenuDispatchTokens.Has(ItemId) {
				return
		}
		LastFire := _MenuDispatchLastFire.Has(ItemId) ? _MenuDispatchLastFire[ItemId] : 0
		ClickSequence := _MenuDispatchClickSequences.Has(ItemId) ? _MenuDispatchClickSequences[ItemId] + 1 : 1
		_MenuDispatchClickSequences[ItemId] := ClickSequence
		; Single-shot timer: negative ms = "fire once, auto-remove".
		SetTimer(_DispatchIfMissed.Bind(ItemId, LastFire, _MenuDispatcherEpoch, _MenuDispatchTokens[ItemId], ClickSequence), -_MENU_RETRY_DELAY_MS)
}

; Fires after _MENU_RETRY_DELAY_MS. If LastFire hasn't moved since the
; click, AHK's dispatcher dropped the call and we run the callback
; ourselves. The bypass dispatch also updates LastFire so a follow-on
; OnMessage retry for the same item won't double-fire.
;
; The epoch, token and per-item click sequence together fence stale retries:
; a recycled native ID, a rebuilt menu, or a newer click can never make an
; older timer dispatch the current callback.
/**
 * Whether the bypass dispatch already ran the click AutoHotkey is delivering
 * now: the bypass recorded the item's current click sequence. A newer click on
 * the same item has a new sequence and runs.
 * @param {Integer} ItemId Native item ID.
 * @returns {Boolean}
 */
MenuDispatchClickAlreadyBypassed(ItemId) {
		global _MenuDispatchBypassedClicks, _MenuDispatchClickSequences
		return _MenuDispatchBypassedClicks.Has(ItemId) && _MenuDispatchClickSequences.Has(ItemId)
			&& _MenuDispatchBypassedClicks[ItemId] == _MenuDispatchClickSequences[ItemId]
}

_DispatchIfMissed(ItemId, ExpectedLastFire, ExpectedEpoch := 0, ExpectedToken := 0, ExpectedClickSequence := 0) {
		global _MenuDispatchCallbacks, _MenuDispatchLastFire, _MenuDispatcherEpoch, _MenuDispatchTokens, _MenuDispatchClickSequences
		global _MenuDispatchBypassedClicks
		; Critical is held only for the brief atomic gate — reading/updating state and
		; extracting the callback reference. Releasing it before Callback.Call() is
		; mandatory: holding Critical across an arbitrary menu action risks starving the
		; keyboard hook thread past the LowLevelHooksTimeout (~300 ms), causing Windows
		; to silently drop physical keystrokes.
		Critical "On"
		; A rebuild can recycle ItemId before this timer fires.  Require the exact
		; registration identity captured at WM_COMMAND time so an old retry can
		; neither invoke the newly registered callback nor duplicate a native fire.
		if (ExpectedEpoch and ExpectedEpoch != _MenuDispatcherEpoch) {
				Critical "Off"
				return
		}
		if (ExpectedToken and (!_MenuDispatchTokens.Has(ItemId) or _MenuDispatchTokens[ItemId] != ExpectedToken)) {
				Critical "Off"
				return
		}
		if (ExpectedClickSequence and (!_MenuDispatchClickSequences.Has(ItemId) or _MenuDispatchClickSequences[ItemId] != ExpectedClickSequence)) {
				Critical "Off"
				return
		}
		CurrentLastFire := _MenuDispatchLastFire.Has(ItemId) ? _MenuDispatchLastFire[ItemId] : 0
		if (CurrentLastFire != ExpectedLastFire) {
				Critical "Off"
				return  ; AHK fired the callback — bypass not needed for this click.
		}
		if !_MenuDispatchCallbacks.Has(ItemId) {
				Critical "Off"
				return
		}
		Callback := _MenuDispatchCallbacks[ItemId]
		Registration := _MenuDispatchTokens.Has(ItemId)
			? _MenuDispatchClickRegistration(ItemId, _MenuDispatchTokens[ItemId], ["", 0, 0]) : 0
		_MenuDispatchLastFire[ItemId] := A_TickCount
		_MenuDispatchBypassedClicks[ItemId] := ExpectedClickSequence
		Critical "Off"   ; Release before the callback so the keyboard hook is never starved.
		try LoggerInfo("MenuDispatcher",
				"AHK drop detected for ItemId={1} — firing bypass_dispatch.", ItemId)
		try {
				MenuCommandRun(Callback, ["", 0, 0], 0, 0, 0, Registration)
		} catch as Err {
				try LoggerError("MenuDispatcher",
						"Bypass dispatch for ItemId={1} threw: {2}.", ItemId, Err.Message)
				throw Err
		}
}





; =======================
; =======================
; ======= 4/ Init =======
; =======================
; =======================

; Install the OnMessage hook for WM_COMMAND (0x0111). Called once at
; module include time below.
_MenuDispatcherInit() {
		OnMessage(0x0111, _OnMenuCommandWmCommand)
		try LoggerInfo("MenuDispatcher",
				"WM_COMMAND retry hook installed (retry delay: {1} ms).",
				_MENU_RETRY_DELAY_MS)
}
_MenuDispatcherInit()
