; ai/ui/menu/api_entries.ahk

; ==============================================================================
; MODULE: LLM Tray — Remote API entries
; DESCRIPTION:
; Manages the user-defined list of remote API endpoints (OpenAI, Anthropic,
; Google Gemini, OpenAI-compatible). The model selector page lists them and
; runs their selection, test, edit and removal (ai/ui/model_browser/init.ahk);
; the tray builds no list of them since 2026-10-27. Includes the
; create/edit dialog flow, the JSON persistence layer (api_entries.json
; alongside config.toml), DPAPI token encryption, and complete schema
; validation before publication.
;
; FEATURES & RATIONALE:
; 1. Separate JSON file: the array-of-maps schema would be mangled by the
;    project's flat-TOML writer; api_entries.json sidesteps the round-trip.
; 2. Full JSON parse: the shared recursive parser preserves braces and escaped
;    strings while rejecting malformed, non-array, partial, or trailing input.
; 3. DPAPI token encryption: tokens land in api_entries.json prefixed with
;    ``dpapi:`` so the loader can detect encrypted blobs; legacy plaintext
;    entries get encrypted on the first save after this build lands.
; 4. Token validation round-trip: after every save, hit the provider's
;    /models endpoint and surface success/failure via TrayTip so the user
;    finds out NOW (not mid-typing).
; 5. Automatic names: every entry reads <provider>/<model>, told apart by host
;    then order when two share it (_shared/ai/engine/api/entry_names.lua, which
;    this file ports). The user no longer types a name (2026-09-30).
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\_generated\config_keys.ahk





; ==================================
; ==================================
; ======= 1/ API Entry Names =======
; ==================================
; ==================================

; The host an entry sends to, with its port, lowercase: "https://api.x.ai/v1"
; gives "api.x.ai". Port of api_entry_names.lua's M.host.
; @param {String} Url The resolved base URL.
; @returns {String} The host, "" when the URL names none.
_LLM_ApiEntryHost(Url) {
	if !(Url is String)
		return ""
	Rest := Trim(Url, " `t`r`n")
	Rest := RegExReplace(Rest, "^[A-Za-z][A-Za-z0-9+.-]*://")
	Rest := RegExReplace(Rest, "^[^/?#@]*@")
	RegExMatch(Rest, "^[^/?#]*", &Found)
	return StrLower(Found[0])
}

; The automatic names of resolved entries, in their order: <provider>/<model>,
; with the host and then the order added where two entries share one. Port of
; api_entry_names.lua's M.names, pinned by api_entry_names_vectors.json.
; @param {Array} Resolved Maps of "provider", "model" and "base_url", resolved
;     as the entries' requests are sent.
; @returns {Array} One name per entry.
_LLM_ApiEntryNames(Resolved) {
	Bases := [], Uses := Map()
	for Entry in Resolved {
		Base := Entry["provider"] . "/" . Entry["model"]
		Bases.Push(Base)
		Uses[Base] := Uses.Get(Base, 0) + 1
	}
	Names := [], Seen := Map()
	for Index, Entry in Resolved {
		Name := Bases[Index]
		if (Uses[Name] > 1) {
			Host := _LLM_ApiEntryHost(Entry["base_url"])
			Key := Name . "`n" . Host
			Seen[Key] := Seen.Get(Key, 0) + 1
			Qualifier := Host
			if (Seen[Key] > 1)
				Qualifier .= ((Qualifier != "") ? ", " : "") . Seen[Key]
			if (Qualifier != "")
				Name .= " (" . Qualifier . ")"
		}
		Names.Push(Name)
	}
	return Names
}

; One entry as its requests are sent: the provider's model and base URL stand
; in for empty fields. The stored Name is never read.
; @param {Map} Entry API entry record.
; @returns {Map} "provider", "model" and "base_url".
_LLM_Menu_ResolveApiEntry(Entry) {
	global LLM_API_PROVIDERS
	ProviderId := _LLM_MenuApiEntryGet(Entry, "Provider", "")
	Descriptor := ((LLM_API_PROVIDERS is Map) && LLM_API_PROVIDERS.Has(ProviderId)
		&& (LLM_API_PROVIDERS[ProviderId] is Map)) ? LLM_API_PROVIDERS[ProviderId] : Map()
	Model := _LLM_MenuApiEntryGet(Entry, "Model", "")
	if (Model == "")
		Model := Descriptor.Get("DefaultModel", "")
	BaseUrl := _LLM_MenuApiEntryGet(Entry, "BaseUrl", "")
	if (BaseUrl == "")
		BaseUrl := Descriptor.Get("BaseUrl", "")
	return Map("provider", ProviderId, "model", Model, "base_url", BaseUrl)
}

; The automatic name of every entry, in the list's order.
; @param {Array} Entries API entry records.
; @returns {Array} One name per entry.
_LLM_Menu_ApiEntryNameList(Entries) {
	Resolved := []
	if (Entries is Array) {
		for Entry in Entries
			Resolved.Push(_LLM_Menu_ResolveApiEntry(Entry))
	}
	return _LLM_ApiEntryNames(Resolved)
}

_LLM_MenuApiEntryGet(Entry, Key, Default := "") {
	if (Entry is Map) {
		return Entry.Has(Key) ? Entry[Key] : Default
	}
	try {
		return Entry.%Key%
	} catch {
		return Default
	}
}

_LLM_Menu_SelectApiEntry(Entry) {
	EntryId := _LLM_MenuApiEntryGet(Entry, "Id", "")
	if !(EntryId is String) || EntryId == ""
		return false
	return LLM_Menu_CommitMutation("the active LLM API entry",
		(Candidate) => _LLM_Menu_SelectApiEntryCandidate(Candidate, EntryId),
		_LLM_Menu_ApplyApiEntriesCommitted)
}

_LLM_Menu_SelectApiEntryCandidate(Candidate, EntryId) {
	if !(Candidate is Map) || !Candidate.Has("api_entries")
			|| !(Candidate["api_entries"] is Array)
			|| !_LLM_Menu_ApiEntryIdsAreUnique(Candidate["api_entries"])
		return false
	if (_LLM_Menu_ApiEntryIdCount(Candidate["api_entries"], EntryId) != 1)
		return false
	Candidate["api_entry_id"] := EntryId
	return true
}


_LLM_Menu_ApiEntryIdCount(Entries, EntryId) {
	if !(Entries is Array) || !(EntryId is String) || EntryId == ""
		return 0
	Matches := 0
	for Entry in Entries {
		if _LLM_MenuApiEntryGet(Entry, "Id", "") == EntryId
			Matches += 1
	}
	return Matches
}


_LLM_Menu_ApiEntryIdsAreUnique(Entries) {
	if !(Entries is Array)
		return false
	Seen := Map()
	for Entry in Entries {
		EntryId := _LLM_MenuApiEntryGet(Entry, "Id", "")
		if !(EntryId is String) || Trim(EntryId) == "" || Seen.Has(EntryId)
			return false
		Seen[EntryId] := true
	}
	return true
}





; ==========================================
; ==========================================
; ======= 2/ Create/Edit Dialog Flow =======
; ==========================================
; ==========================================

; Asks whether to probe a just-created entry end to end. Existing locale
; strings only (no new keys): the action label as question, Yes/No buttons.
; Headless-safe: the stubbed MsgBox declines.
; @returns {Boolean} True when the user confirmed.
_LLM_Menu_AskTestNewApiEntry() {
	try return Ui_MsgBox(t("menu.llm.api_test_entry"),
		t("menu.llm.api_window_title"), "YesNo Icon?") == "Yes"
	catch
		return false
}

; Open the create/edit dialog for an API entry. When ``EditId`` is empty, the
; dialog creates a new entry; otherwise it loads the matching record and
; updates it in place. The dialog stays InputBox-driven (one field per call)
; so it works on the AHK v2 baseline with no custom Gui — same UX as the
; existing single-field prompts the menu already uses. It asks no name: the
; entry is named after its provider and model.
; @param {Map} providers Provider id -> descriptor, as the catalogue publishes.
; @param {Array} order The ids in the catalogue's provider_order; 0 lists the
;     Map's own order.
_LLM_Menu_BuildApiProviderChoices(providers, order := 0) {
	choices := ""
	ids := []
	if (order is Array) {
		for providerId in order {
			if !providers.Has(providerId)
				throw Error("API provider order names a provider the catalogue lacks: " . providerId)
			ids.Push(providerId)
		}
	} else {
		for providerId in providers
			ids.Push(providerId)
	}
	for providerId in ids {
		descriptor := providers[providerId]
		if !(descriptor is Map) or !descriptor.Has("Label") or Type(descriptor["Label"]) != "String"
			throw Error("API provider catalogue published an invalid menu descriptor: " . providerId)
		choices .= providerId . " (" . descriptor["Label"] . "), "
	}
	return RTrim(choices, ", ")
}


_LLM_Menu_PromptApiEntry(EditId, Port := 0) {
	InheritedCritical := A_IsCritical
	if InheritedCritical {
		Critical("Off")
		try return _LLM_Menu_PromptApiEntry(EditId, Port)
		finally Critical(InheritedCritical)
	}
	global _LLM_Menu, LLM_API_PROVIDERS, LLM_API_PROVIDER_ORDER, LLM_LOCAL_API_SERVERS
	; Every modal can pump a later menu/source publication. Keep the originating
	; private files and RAM through the existing retained two-target transaction.
	if !((Port is Integer) && Port == 0) && !(Port is Map)
		throw TypeError("API entry prompts require an optional native port Map.")
	Options := Port is Map ? Port : Map()
	InputFn := Options.Get("input", Ui_InputBox)
	if !HasMethod(InputFn, "Call")
		throw TypeError("The API entry input port is not callable.")
	SourceOptions := Options.Get("source_options", Map())
	if !(SourceOptions is Map)
		throw TypeError("API entry source options must be a native Map.")
	Owner := LLM_Menu_ApiPrivateSourceOwner(SourceOptions)
	NotifyFn := Options.Get("notify", SourceOptions.Get("notify", 0))
	Receipt := Owner.Capture()
	if !(Receipt is LLM_Menu_ApiPrivateSourceReceipt)
		return ConfigReportPersistenceFailure("the LLM API-entry form", NotifyFn,
			"the originating private configuration is unavailable")
	existing := ""
	if (EditId != "") {
		for e in _LLM_Menu["api_entries"] {
			if (_LLM_MenuApiEntryGet(e, "Id", "") == EditId) {
				existing := e
				break
			}
		}
	}

	; Step 1 — provider id.
	provider_choices := _LLM_Menu_BuildApiProviderChoices(LLM_API_PROVIDERS, LLM_API_PROVIDER_ORDER)
	def_provider := existing != "" ? _LLM_MenuApiEntryGet(existing, "Provider", "openai") : "openai"
	ib := InputFn.Call(
		Format(t("menu.llm.api_prompt_provider"), provider_choices),
		t("menu.llm.api_window_title"), "w520 h150", def_provider)
	if (ib.Result != "OK")
		return false
	if !Owner.Current(Receipt)
		return ConfigReportPersistenceFailure("the LLM API-entry form", NotifyFn,
			"the originating private configuration changed during a prompt")
	if LLM_API_PROVIDERS.Count == 0 {
		try LoggerError("LLM.menu",
			"Cannot add an API entry: the provider catalogue is empty (api_providers.json failed to load).")
		try Ui_MsgBox(t("menu.llm.api_providers_unavailable"), t("menu.llm.api_window_title"), "Iconx")
		return false
	}
	if !_LLM_Menu_TryProviderPrompt(ib.Result, ib.Value,
			LLM_API_PROVIDERS, &provider_id, NotifyFn)
		return false
	provider := LLM_API_PROVIDERS[provider_id]

	; Step 2 — base URL (prefilled with the provider default). A new entry of a
	; per-account provider asks one value per placeholder of its address instead.
	Template := ApiUrlTemplateFields(provider["BaseUrl"])
	if (existing == "" && Template["fields"].Length > 0) {
		Values := Map()
		for Name in Template["fields"] {
			ib := InputFn.Call(t("menu.llm.api_prompt_field." . Name), t("menu.llm.api_window_title"),
				"w520 h130", "")
			if (ib.Result != "OK")
				return false
			if !Owner.Current(Receipt)
				return ConfigReportPersistenceFailure("the LLM API-entry form", NotifyFn,
					"the originating private configuration changed during a prompt")
			Values[Name] := Trim(ib.Value)
			if !ApiUrlTemplateValidValue(Values[Name]) {
				LoggerError("LLM.menu", "API entry address refused: the '{1}' value cannot fill it.", Name)
				Body := t("menu.llm.api_prompt_field_invalid"), Title := t("common.error_title")
				if HasMethod(NotifyFn, "Call")
					NotifyFn.Call(Body, Title)
				else
					Ui_MsgBox(Body, Title, "Icon!")
				return false
			}
		}
		new_url := ApiUrlTemplateExpand(provider["BaseUrl"], Values)["url"]
		LoggerInfo("LLM.menu", "API entry address filled for provider '{1}' ({2} account field(s)).",
			provider_id, Template["fields"].Length)
	} else if (existing == "" && provider.Get("OptionalAddress", "") is Map) {
		; The catalogue's address works; one optional value replaces it.
		Optional := provider["OptionalAddress"]
		ib := InputFn.Call(t("menu.llm.api_prompt_field." . Optional["field"]), t("menu.llm.api_window_title"),
			"w520 h130", "")
		if (ib.Result != "OK")
			return false
		if !Owner.Current(Receipt)
			return ConfigReportPersistenceFailure("the LLM API-entry form", NotifyFn,
				"the originating private configuration changed during a prompt")
		Filled := ApiUrlTemplateOptionalUrl(Optional, Trim(ib.Value))
		if !(Filled is String) {
			LoggerError("LLM.menu", "API entry address refused: the '{1}' value cannot fill it.", Optional["field"])
			Body := t("menu.llm.api_prompt_field_invalid." . Optional["field"]), Title := t("common.error_title")
			if HasMethod(NotifyFn, "Call")
				NotifyFn.Call(Body, Title)
			else
				Ui_MsgBox(Body, Title, "Icon!")
			return false
		}
		new_url := Filled == "" ? provider["BaseUrl"] : Filled
		LoggerInfo("LLM.menu", "API entry address for provider '{1}': {2}.", provider_id,
			Filled == "" ? "the catalogue's" : "the optional field's")
	} else {
		def_url := existing != "" ? _LLM_MenuApiEntryGet(existing, "BaseUrl", "") : provider["BaseUrl"]
		ib := InputFn.Call(t("menu.llm.api_prompt_url"), t("menu.llm.api_window_title"),
			"w520 h130", def_url)
		if (ib.Result != "OK")
			return false
		if !Owner.Current(Receipt)
			return ConfigReportPersistenceFailure("the LLM API-entry form", NotifyFn,
				"the originating private configuration changed during a prompt")
		new_url := Trim(ib.Value)
	}

	; Step 3 — token. InputBox does not natively mask, so we use the Hide
	; flag (HIDE) so the cleartext doesn't sit on screen / clipboard.
	def_token := existing != "" ? _LLM_MenuApiEntryGet(existing, "Token", "") : ""
	KeyPrompt := LocalServerAuthEntryTokenAllowed(provider_id, "", new_url, LLM_LOCAL_API_SERVERS)
		? Format(t("dialog.local_servers.key_prompt"), provider["Label"]) : t("menu.llm.api_prompt_token")
	ib := InputFn.Call(KeyPrompt, t("menu.llm.api_window_title"),
		"w520 h130 Password", def_token)
	if (ib.Result != "OK")
		return false
	if !Owner.Current(Receipt)
		return ConfigReportPersistenceFailure("the LLM API-entry form", NotifyFn,
			"the originating private configuration changed during a prompt")
	new_token := ib.Value   ; do NOT Trim — leading/trailing chars are part of the secret
	; Vertex AI's key is a credentials file, pasted with its line breaks
	if provider.Get("Auth", "") is Map
		new_token := LLM_TokenExchange_NormalizeKey(new_token)

	; Step 4 — model.
	def_model := existing != "" ? _LLM_MenuApiEntryGet(existing, "Model", "") : provider["DefaultModel"]
	ib := InputFn.Call(t("menu.llm.api_prompt_model"), t("menu.llm.api_window_title"),
		"w420 h130", def_model)
	if !_LLM_Menu_TryRequiredPrompt(ib.Result, ib.Value, &new_model, NotifyFn)
		return false

	if !Owner.Current(Receipt)
		return ConfigReportPersistenceFailure("the LLM API-entry form", NotifyFn,
			"the originating private configuration changed during a prompt")

	; Persist. Name holds the automatic name only because builds before
	; 2026-10 refuse an entry without one; no build reads it any more.
	new_entry := Map(
		"Id",       existing != "" ? _LLM_MenuApiEntryGet(existing, "Id", _LLM_Menu_NewApiId()) : _LLM_Menu_NewApiId(),
		"Name",     provider_id . "/" . new_model,
		"Provider", provider_id,
		"BaseUrl",  new_url,
		"Token",    new_token,
		"Model",    new_model
	)
	Committed := LLM_Menu_CommitApiEntriesMutation(
		(existing != "") ? "the LLM API-entry edit"
			: "the LLM API-entry creation",
		(Candidate) => _LLM_Menu_UpsertApiEntryCandidate(Candidate,
			new_entry, EditId),
		SourceOptions.Get("apply", _LLM_Menu_ApplyApiEntriesCommitted), Owner.Port,
		NotifyFn, SourceOptions.Get("acquire", 0), SourceOptions.Get("settle", 0),
		SourceOptions.Get("collect", 0), SourceOptions.Get("build_config", 0),
		SourceOptions.Get("serialize", 0), SourceOptions.Get("pause", 0),
		Receipt, Owner, (*) => true)
	if !((Committed is Integer) && Committed == 1)
		return false
	; The optional post-save question must not re-authorize credentials after
	; a later API publication or lifecycle transition has retired this save.
	MenuOwner := _LLM_Menu
	Generation := LLM_AuxGeneration()
	try ValidationOwner := LLM_AuxBegin("api_validation:" . new_entry["Id"], Map(
		"backend", "api",
		"endpoint", new_entry["BaseUrl"],
		"identity", new_entry["Id"]))
	catch as Err {
		try LoggerError("LLM", "Remote API validation owner acquisition failed: {1}.", Err.Message)
		_LLM_Menu_TellUncheckedApiEntry(_LLM_Menu_ApiEntryDisplayName(new_entry), NotifyFn)
		return true
	}
	HandedOff := false
	try {
		if !_LLM_Menu_SavedApiEntryCurrent(ValidationOwner, MenuOwner, new_entry, Generation)
			return true
		new_name := _LLM_Menu_ApiEntryDisplayName(new_entry)

		; Creation only: offer the full end-to-end probe on the just-saved
		; entry, so a bad token or model surfaces here with its server message
		; instead of mid-typing. A declined offer keeps the save. The entry is
		; named: a decisions entry does not become the active one.
		if (EditId == "") {
			try {
				AskFn := Options.Get("ask_test", 0)
				TestFn := Options.Get("test_entry", 0)
				Ask := HasMethod(AskFn, "Call") ? AskFn.Call() : _LLM_Menu_AskTestNewApiEntry()
				if (Ask is Integer) && Ask == 1
						&& _LLM_Menu_SavedApiEntryCurrent(ValidationOwner, MenuOwner, new_entry, Generation) {
					if HasMethod(TestFn, "Call")
						TestFn.Call(0, new_entry["Id"])
					else
						_LLM_Menu_TestActiveApiEntry(0, new_entry["Id"])
				}
			} catch as AskErr {
				try LoggerWarn("LLM", "Post-creation API test skipped: {1}.",
					AskErr.Message)
			}
		}

		; Token validation: hit the provider's /models endpoint once with the
		; freshly-saved credentials so the user finds out NOW (with an explicit
		; TrayTip) instead of mid-typing with an empty tooltip and no idea why.
		; This MUST be async: the synchronous LLM_RemoteIsReady ran a blocking
		; WinHTTP GET on the main thread, freezing the whole driver (and dropping
		; the user's next keystrokes via LowLevelHooksTimeout) for up to 2 s when
		; the BaseUrl was unreachable. LLM_RemoteIsReady_Async polls instead, so
		; the save path returns immediately and the result is surfaced from the
		; poll callback once it resolves.
		if !LLM_RemoteHasReadyPing(provider_id) {
			try LoggerInfo("LLM", "API entry '{1}' saved: {2} has no reachability ping, the Test action probes it.",
				new_name, provider_id)
			return true
		}
		if !_LLM_Menu_SavedApiEntryCurrent(ValidationOwner, MenuOwner, new_entry, Generation)
			return true
		ReadyFn := Options.Get("ready", LLM_RemoteIsReady_Async)
		try ReadyFn.Call(new_entry,
			_LLM_Menu_MakeApiValidationHandler(new_name, new_entry["Id"],
				ValidationOwner), ValidationOwner)
		catch as Err {
			try LoggerError("LLM", "Remote API validation dispatch failed: {1}.", Err.Message)
			_LLM_Menu_TellUncheckedApiEntry(new_name, NotifyFn)
			return true
		}
		HandedOff := true
		return true
	} finally {
		if !HandedOff
			_LLM_AuxRetireOwner(ValidationOwner, true)
	}
}

; Tells that a saved entry gave no answer because its check could not start.
_LLM_Menu_TellUncheckedApiEntry(Name, NotifyFn) {
	TellFn := HasMethod(NotifyFn, "Call") ? NotifyFn : NotifierSend
	TellFn.Call(StrReplace(t("menu.llm.api_unreachable_body"), "%s", Name),
		Map("title", t("menu.llm.api_unreachable_title"), "level", "warning", "sound", true))
}

_LLM_Menu_SavedApiEntryCurrent(Owner, MenuOwner, Expected, Generation) {
	global _LLM_Menu
	PreviousCritical := Critical("On")
	try {
		if A_IsSuspended || _LLM_Menu != MenuOwner || Generation != LLM_AuxGeneration()
				|| !LLM_AuxIsCurrent(Owner) || !(Expected is Map)
			return false
		Matches := 0
		for Entry in _LLM_Menu.Get("api_entries", []) {
			; Ids are told apart by case, as the loader does: « != » would not.
			if _LLM_MenuApiEntryGet(Entry, "Id", "") !== Expected["Id"]
				continue
			Matches += 1
			for Field in ["Id", "Name", "Provider", "BaseUrl", "Token", "Model"] {
				Value := _LLM_MenuApiEntryGet(Entry, Field, 0)
				if !(Value is String) || !(Expected[Field] is String) || !(Value == Expected[Field])
					return false
			}
		}
		return Matches == 1
	} finally Critical(PreviousCritical)
}

_LLM_Menu_UpsertApiEntryCandidate(Candidate, NewEntry, EditId) {
	if !(Candidate is Map) || !Candidate.Has("api_entries")
			|| !(Candidate["api_entries"] is Array)
			|| !_LLM_Menu_ApiEntryIdsAreUnique(Candidate["api_entries"])
			|| !_LLM_Menu_ApiEntryFieldsAreSafe(NewEntry)
			|| Trim(NewEntry["Id"]) == ""
		return false
	if EditId != "" {
		if (_LLM_Menu_ApiEntryIdCount(Candidate["api_entries"], EditId) != 1)
			return false
		if (NewEntry["Id"] !== EditId
				&& _LLM_Menu_ApiEntryIdCount(Candidate["api_entries"], NewEntry["Id"]) != 0)
			return false
		for Index, Entry in Candidate["api_entries"] {
			if _LLM_MenuApiEntryGet(Entry, "Id", "") == EditId {
				Candidate["api_entries"][Index] := LLM_Menu_DeepClone(NewEntry)
				if _LLM_Menu_ApiEntryTakesActive(Candidate, NewEntry, EditId)
					Candidate["api_entry_id"] := NewEntry["Id"]
				return true
			}
		}
		return false
	}
	if (_LLM_Menu_ApiEntryIdCount(Candidate["api_entries"], NewEntry["Id"]) != 0)
		return false
	TakesActive := _LLM_Menu_ApiEntryTakesActive(Candidate, NewEntry, "")
	Candidate["api_entries"].Push(LLM_Menu_DeepClone(NewEntry))
	if TakesActive
		Candidate["api_entry_id"] := NewEntry["Id"]
	return true
}

; Tells whether a saved entry becomes the active one, the prediction backend's.
; A decisions entry (TypeSafe's Jev) only lends its key to the agent's System 1
; and cannot answer a prediction: it leaves another active entry in place.
; @param {Map} Candidate The menu candidate, before the entry is added.
; @param {Map} NewEntry The saved entry.
; @param {String} EditId The edited entry's id, "" for a creation.
; @returns {Boolean}
_LLM_Menu_ApiEntryTakesActive(Candidate, NewEntry, EditId) {
	if (LLM_RemoteProviderFormat(NewEntry["Provider"]) != "decisions")
		return true
	Current := Candidate.Get("api_entry_id", "")
	if !(Current is String) || Current == "" || Current == EditId
		return true
	return _LLM_Menu_ApiEntryIdCount(Candidate["api_entries"], Current) != 1
}

; Builds the async validation callback for an API save. The stable entry id and
; exact auxiliary owner prevent a later edit/delete/backend change from
; relabelling or publishing this completion.
_LLM_Menu_MakeApiValidationHandler(Name, EntryId, Owner) {
	return (reachable) => _LLM_Menu_OnApiValidationDone(
		reachable, Name, EntryId, Owner)
}

_LLM_Menu_OnApiValidationDone(reachable, Name, EntryId, Owner, NotifyFn := 0) {
	global _LLM_Menu
	PreviousCritical := Critical("On")
	try {
		if !LLM_AuxIsCurrent(Owner) || A_IsSuspended
			return false
		if !(_LLM_Menu is Map) || _LLM_Menu.Get("backend", "") != "api"
			return false
		Matches := 0
		CurrentName := Name
		for Entry in _LLM_Menu.Get("api_entries", []) {
			if _LLM_MenuApiEntryGet(Entry, "Id", "") == EntryId {
				Matches += 1
				CurrentName := _LLM_Menu_ApiEntryDisplayName(Entry)
			}
		}
		if Matches != 1 || !LLM_AuxFinish(Owner)
			return false
		if HasMethod(NotifyFn, "Call") {
			NotifyFn.Call(reachable ? true : false, CurrentName)
		} else if reachable {
			NotifierSend(StrReplace(t("menu.llm.api_validated_body"), "%s", CurrentName),
				Map("title", t("menu.llm.api_validated_title"), "sound", true))
		} else {
			Prefix := _LLM_Menu_ApiValidationFailurePrefix(Owner)
			NotifierSend(StrReplace(t(Prefix . "body"), "%s", CurrentName),
				Map("title", t(Prefix . "title"), "level", "warning", "sound", true))
		}
		return true
	} finally Critical(PreviousCritical)
}

; Names a refused key instead of a silent endpoint: a 401/403 is an answer, and
; "did not respond" sent the user chasing the URL instead of the key.
; @param Owner Map|any Readiness owner carrying the probe's HTTP status.
; @returns {String} Locale key prefix of the failure notice.
_LLM_Menu_ApiValidationFailurePrefix(Owner) {
	Status := Owner is Map ? Owner.Get("http_status", 0) : 0
	return (Status == 401 || Status == 403) ? "menu.llm.api_key_refused_" : "menu.llm.api_unreachable_"
}

_LLM_Menu_RemoveActiveApiEntry(Port := 0) {
	InheritedCritical := A_IsCritical
	if InheritedCritical {
		Critical("Off")
		try return _LLM_Menu_RemoveActiveApiEntry(Port)
		finally Critical(InheritedCritical)
	}
	global _LLM_Menu
	if !((Port is Integer) && Port == 0) && !(Port is Map)
		throw TypeError("API entry removal requires an optional native port Map.")
	Options := Port is Map ? Port : Map()
	ConfirmFn := Options.Get("confirm", Ui_MsgBox)
	if !HasMethod(ConfirmFn, "Call")
		throw TypeError("The API entry confirmation port is not callable.")
	SourceOptions := Options.Get("source_options", Map())
	if !(SourceOptions is Map)
		throw TypeError("API entry source options must be a native Map.")
	Owner := LLM_Menu_ApiPrivateSourceOwner(SourceOptions)
	NotifyFn := Options.Get("notify", SourceOptions.Get("notify", 0))
	Receipt := Owner.Capture()
	if !(Receipt is LLM_Menu_ApiPrivateSourceReceipt)
		return ConfigReportPersistenceFailure("the LLM API-entry removal", NotifyFn,
			"the originating private configuration is unavailable")
	active_id := _LLM_Menu["api_entry_id"]
	if (active_id == "")
		return false
	; Confirm before destroying the entry — the saved token is gone for
	; good once we delete it. Worth one extra click, especially because
	; the user is one stray click away in a small menu.
	active_entry := ""
	for e in _LLM_Menu["api_entries"] {
		if (_LLM_MenuApiEntryGet(e, "Id", "") == active_id) {
			active_entry := e
			break
		}
	}
	entry_name := (active_entry != "") ? _LLM_Menu_ApiEntryDisplayName(active_entry) : active_id
	if !Owner.Current(Receipt)
		return ConfigReportPersistenceFailure("the LLM API-entry removal", NotifyFn,
			"the originating private configuration changed before confirmation")
	confirm := ConfirmFn.Call(
		t("menu.llm.api_remove_confirm_body"),
		StrReplace(t("menu.llm.api_remove_confirm_title"), "%s", entry_name),
		"4 48"  ; Yes/No + warning icon
	)
	if (confirm != "Yes")
		return false
	if !Owner.Current(Receipt)
		return ConfigReportPersistenceFailure("the LLM API-entry removal", NotifyFn,
			"the originating private configuration changed during confirmation")
	return LLM_Menu_CommitApiEntriesMutation("the LLM API-entry removal",
		(Candidate) => _LLM_Menu_RemoveApiEntryCandidate(Candidate, active_id),
		SourceOptions.Get("apply", _LLM_Menu_ApplyApiEntriesCommitted), Owner.Port,
		NotifyFn, SourceOptions.Get("acquire", 0), SourceOptions.Get("settle", 0),
		SourceOptions.Get("collect", 0), SourceOptions.Get("build_config", 0),
		SourceOptions.Get("serialize", 0), SourceOptions.Get("pause", 0),
		Receipt, Owner, (*) => true)
}

_LLM_Menu_RemoveApiEntryCandidate(Candidate, EntryId) {
	if !(Candidate is Map) || !Candidate.Has("api_entries")
			|| !(Candidate["api_entries"] is Array)
			|| !_LLM_Menu_ApiEntryIdsAreUnique(Candidate["api_entries"])
			|| _LLM_Menu_ApiEntryIdCount(Candidate["api_entries"], EntryId) != 1
		return false
	Kept := []
	Removed := 0
	for Entry in Candidate["api_entries"] {
		if _LLM_MenuApiEntryGet(Entry, "Id", "") == EntryId {
			Removed += 1
			continue
		}
		Kept.Push(Entry)
	}
	if (Removed != 1)
		return false
	Candidate["api_entries"] := Kept
	Candidate["api_entry_id"] := (Kept.Length > 0)
		? _LLM_MenuApiEntryGet(Kept[1], "Id", "")
		: ""
	return true
}

; Heuristic: does the active model name suggest a built-in chain-of-thought
; ("thinking" / "reasoning" / DeepSeek's -r1 suffix)? Mirrors HS's
; ui/menu/menu_llm/models_manager.lua is_thinking check so both drivers
; flag the same model set without a shared metadata table.
_LLM_Menu_IsThinkingModel(model) {
	if (model == "")
		return false
	lower := StrLower(model)
	return InStr(lower, "-r1") > 0
		or InStr(lower, "thinking") > 0
		or InStr(lower, "reasoning") > 0
}

_LLM_Menu_NewApiId() {
	; Tick-based id keeps it monotonic without pulling a UUID lib. Collisions
	; would only happen on two adds within the same millisecond — vanishingly
	; unlikely from a user-driven dialog flow.
	static Sequence := 0
	Sequence += 1
	return "api_" . A_TickCount . "_" . Sequence
}





; The probe gets its own longer budget: a 30 s prediction timeout cannot
; survive a cold model load, and with a cancellable progress the user — not
; the clock — decides when to give up.
global LLM_API_TEST_TIMEOUT_MS := 120000
; At most one probe progress; a Map without "entry" means nothing is showing.
global _LLM_Menu_ApiTestProgress := Map()

; Pure label for the probe progress: entry name, elapsed whole seconds, and
; the budget — the user sees the limit, never an open-ended wait.
_LLM_Menu_ApiTestProgressText(Name, ElapsedMs, BudgetMs) {
	return Name . " — " . (ElapsedMs // 1000) . " s / "
		. (BudgetMs // 1000) . " s"
}

; Shows the cancellable probe progress immediately at click time. The window
; is modeless (the request runs on timers) with a pulse bar, a live elapsed
; label and a Cancel button. Everything UI is try-wrapped: headless or not,
; the state map is always set so Hide/Cancel stay consistent.
_LLM_Menu_ApiTestProgressShow(EntryId, Name, Owner := "") {
	global _LLM_Menu_ApiTestProgress, LLM_API_TEST_TIMEOUT_MS
	State := Map("entry", EntryId, "name", Name, "req_id", 0,
		"owner", Owner, "start", A_TickCount, "budget", LLM_API_TEST_TIMEOUT_MS)
	PreviousCritical := Critical("On")
	try {
		Retired := _LLM_Menu_ApiTestProgress
		_LLM_Menu_ApiTestProgress := State
		SetTimer(_LLM_Menu_ApiTestProgressTick, 0)
	} finally Critical(PreviousCritical)
	; Publish the reservation before native destruction can open a successor.
	if Retired.Has("gui")
		try Retired["gui"].Destroy()
	if !_LLM_Menu_ApiTestProgressIsCurrent(State) {
		_LLM_Menu_ApiTestProgressHide(State)
		return false
	}
	try {
		Worker := Gui_Create("", t("menu.llm.api_window_title"))
		State["gui"] := Worker
		if !_LLM_Menu_ApiTestProgressIsCurrent(State) {
			try Worker.Destroy()
			_LLM_Menu_ApiTestProgressHide(State)
			return false
		}
		State["label"] := Worker.Add("Text", "w300",
			_LLM_Menu_ApiTestProgressText(Name, 0, State["budget"]))
		State["bar"] := Worker.Add("Progress", "w300 h16 Range0-100", 0)
		CancelBtn := Worker.Add("Button", "w300", t("common.cancel"))
		CancelFn := _LLM_Menu_ApiTestProgressCancel.Bind(State)
		CancelBtn.OnEvent("Click", CancelFn)
		Worker.OnEvent("Close", CancelFn)
		Worker.OnEvent("Escape", CancelFn)
		; Native Show can pump cancellation. Publish its exact window and owner
		; first, and never rearm the pulse after that state has been retired.
		Worker.Show("AutoSize Center")
		if !_LLM_Menu_ApiTestProgressIsCurrent(State) {
			try Worker.Destroy()
			_LLM_Menu_ApiTestProgressHide(State)
			return false
		}
		; Named callback (not a closure) so the fast-timer inventory can pin
		; this 150 ms pulse by name; the tick itself reads the global state.
		SetTimer(_LLM_Menu_ApiTestProgressTick, TimingsGet("llm", "api_test_progress_tick_ms"))
	} catch as Err {
		try LoggerWarn("LLM", "API test progress unavailable: {1}.",
			Err.Message)
	}
	return _LLM_Menu_ApiTestProgressIsCurrent(State)
}

_LLM_Menu_ApiTestProgressIsCurrent(State) {
	global _LLM_Menu_ApiTestProgress
	if _LLM_Menu_ApiTestProgress != State
		return false
	Owner := State.Get("owner", "")
	return Owner == "" || LLM_AuxIsCurrent(Owner)
}

; Progress tick: fills the bar with the elapsed share of the budget and
; refreshes the label. Never throws into the timer thread; a missing state
; just stops meaning anything.
_LLM_Menu_ApiTestProgressTick(NowTick?) {
	global _LLM_Menu_ApiTestProgress
	if !(_LLM_Menu_ApiTestProgress is Map)
		|| !_LLM_Menu_ApiTestProgress.Has("entry")
		return
	State := _LLM_Menu_ApiTestProgress
	Elapsed := TickElapsed64(State["start"], NowTick?)
	Budget := State.Get("budget", 0)
	if State.Has("label")
		try State["label"].Text := _LLM_Menu_ApiTestProgressText(
			State["name"], Elapsed, Budget)
	; Determinate bar: elapsed share of the budget, pinned at full.
	if State.Has("bar")
		try State["bar"].Value := (Budget > 0)
			? Min(100, (Elapsed * 100) // Budget) : 0
}

; Hides the probe progress if one is showing. Silent and total: timer off,
; window destroyed, state cleared.
; @return boolean True when something was showing.
_LLM_Menu_ApiTestProgressHide(ExpectedProgress := unset) {
	global _LLM_Menu_ApiTestProgress
	PreviousCritical := Critical("On")
	try {
		if !(_LLM_Menu_ApiTestProgress is Map)
			|| !_LLM_Menu_ApiTestProgress.Has("entry")
			return false
		State := _LLM_Menu_ApiTestProgress
		if IsSet(ExpectedProgress) && State != ExpectedProgress
			return false
		; Retire publication and the pulse before native destruction can pump
		; another opening. Its replacement must keep both its state and timer.
		_LLM_Menu_ApiTestProgress := Map()
		SetTimer(_LLM_Menu_ApiTestProgressTick, 0)
	} finally Critical(PreviousCritical)
	if State.Has("gui")
		try State["gui"].Destroy()
	return true
}

; User Cancel: aborts the in-flight request, finishes the owner so a late
; completion stays silent, hides the progress. Closing the window IS the
; feedback — no popup for an action the user just chose.
; @return boolean True when a probe was showing.
_LLM_Menu_ApiTestProgressCancel(ExpectedProgress := unset, *) {
	global _LLM_Menu_ApiTestProgress
	if !(_LLM_Menu_ApiTestProgress is Map)
		|| !_LLM_Menu_ApiTestProgress.Has("entry")
		return false
	State := _LLM_Menu_ApiTestProgress
	if IsSet(ExpectedProgress) && State != ExpectedProgress
		return false
	ReqId := State.Get("req_id", 0)
	if IsInteger(ReqId) && ReqId > 0
		try LLM_RemoteCancelAsync(ReqId)
	Owner := State.Get("owner", "")
	if Owner != ""
		try LLM_AuxFinish(Owner)
	Name := State.Get("name", "")
	_LLM_Menu_ApiTestProgressHide(State)
	try LoggerInfo("LLM", "API test for '{1}' canceled by the user.", Name)
	return true
}





; ======================================
; ======================================
; ======= 2.5/ Test active entry =======
; ======================================
; ======================================

; Surfaces one probe verdict through the injectable seam in tests and through
; a blocking MsgBox in production. A TrayTip proved too easy to miss — a
; clicked Test action must always end in a visible verdict, success or not.
; @return boolean True once the verdict was handed to the seam or MsgBox.
_LLM_Menu_ApiTestSurface(Title, Body, Icon, Ok, NotifyFn := 0) {
	if HasMethod(NotifyFn, "Call") {
		try NotifyFn.Call(Ok, Map("title", Title, "body", Body))
		return true
	}
	try Ui_MsgBox(Body, Title, Icon)
	return true
}

; Tells that the probe of an entry could not start, as a probe without an answer.
_LLM_Menu_ApiTestTellFailure(Name, NotifyFn) {
	Tip := _LLM_Menu_ApiTestTip(false, Name, 0, "")
	_LLM_Menu_ApiTestSurface(Tip["title"], Tip["body"], "Icon!", false, NotifyFn)
}

; Sends the shared minimal probe (api_providers.json test_request, verbatim)
; to the active entry and surfaces the verdict. Unlike the save-time /models
; ping this proves the full path: credentials, model id and body format.
; Token never reaches a log or a popup — only the entry name, latency and a
; short reply excerpt travel.
;
; @param NotifyFn function|nil Optional test seam receiving (ok, detail-map).
;   When absent every outcome (refusal, dispatch failure, completion) goes to
;   a blocking MsgBox, never a TrayTip.
; @param EntryId string The entry to probe, "" for the active one.
; @return boolean True when a probe was dispatched.
;
; A Backboard entry sends one message with the same probe; a decisions entry
; (not a chat model) asks api_providers.json's decisions_test questions and
; succeeds when answers come back.
_LLM_Menu_TestActiveApiEntry(NotifyFn := 0, EntryId := "") {
	global _LLM_Menu_ApiFailureEpoch, _LLM_Menu_ApiPrivateAuthorityGeneration
	global _LLM_Menu, LLM_REMOTE_TEST_REQUEST, LLM_REMOTE_KIND_API_TEST,
		LLM_API_TEST_TIMEOUT_MS, LLM_REMOTE_DECISIONS_TEST
	; The test sends a prediction request, which a pause stops (EDD-1), as on
	; macOS: it waits for the resume and says so, never ending in silence.
	if A_IsSuspended {
		NotifyPausedRefusal("The API entry test")
		return false
	}
	active_id := (EntryId != "") ? EntryId
		: (_LLM_Menu.Has("api_entry_id") ? _LLM_Menu["api_entry_id"] : "")
	entry := ""
	if (active_id != "" && _LLM_Menu.Has("api_entries")
			&& (_LLM_Menu["api_entries"] is Array)) {
		for e in _LLM_Menu["api_entries"] {
			if (_LLM_MenuApiEntryGet(e, "Id", "") == active_id) {
				entry := e
				break
			}
		}
	}
	if (entry == "") {
		_LLM_Menu_ApiTestSurface(t("menu.llm.api_dialog_title"),
			t("menu.llm.api_no_entry"), "Iconx", false, NotifyFn)
		try LoggerWarn("LLM", "API test refused: no active entry selected.")
		return false
	}
	if !(LLM_REMOTE_TEST_REQUEST is Map) || (LLM_REMOTE_TEST_REQUEST.Count == 0) {
		_LLM_Menu_ApiTestSurface(t("menu.llm.api_dialog_title"),
			t("menu.llm.api_providers_unavailable"), "Iconx", false, NotifyFn)
		try LoggerError("LLM", "API test refused: shared test-request spec unavailable.")
		return false
	}
	; Snapshot plain strings so a mid-flight edit cannot relabel this result.
	snapshot := Map()
	for Field in ["Id", "Name", "Provider", "BaseUrl", "Token", "Model"]
		snapshot[Field] := _LLM_MenuApiEntryGet(entry, Field, "")
	if !_LLM_Menu_ApiEntryFieldsAreSafe(snapshot) {
		_LLM_Menu_ApiTestSurface(t("menu.llm.api_dialog_title"),
			t("menu.llm.api_no_entry"), "Iconx", false, NotifyFn)
		try LoggerError("LLM", "API test refused: active entry failed field validation.")
		return false
	}
	IsDecisions := LLM_RemoteProviderFormat(snapshot["Provider"]) == "decisions"
	if IsDecisions && (!(LLM_REMOTE_DECISIONS_TEST is Map) || LLM_REMOTE_DECISIONS_TEST.Count == 0) {
		_LLM_Menu_ApiTestSurface(t("menu.llm.api_dialog_title"),
			t("menu.llm.api_providers_unavailable"), "Iconx", false, NotifyFn)
		try LoggerError("LLM", "API test refused: shared decisions probe unavailable.")
		return false
	}
	spec := LLM_REMOTE_TEST_REQUEST
	EntryId := snapshot["Id"]
	Name := _LLM_Menu_ApiEntryDisplayName(entry)
	Owner := ""
	try Owner := LLM_AuxBegin("api_test:" . EntryId, Map(
		"backend", "api",
		"endpoint", snapshot["BaseUrl"],
		"identity", EntryId))
	catch as Err {
		try LoggerError("LLM", "API test owner acquisition failed: {1}.", Err.Message)
		_LLM_Menu_ApiTestTellFailure(Name, NotifyFn)
		return false
	}
	Owner["api_failure_epoch"] := ++_LLM_Menu_ApiFailureEpoch
	Owner["api_failure_authority"] := _LLM_Menu_ApiPrivateAuthorityGeneration
	Owner["api_failure_snapshot"] := snapshot.Clone()
	ManagedNetworkTerminalFailure.Retire("api_test")
	StartedTick := A_TickCount
	; Immediate visible feedback at click time; the Cancel button and the
	; request id are attached below once dispatch owns them.
	if !_LLM_Menu_ApiTestProgressShow(EntryId, Name, Owner) {
		try LLM_AuxFinish(Owner)
		return false
	}
	Progress := _LLM_Menu_ApiTestProgress
	RequestCurrent := _LLM_Menu_ApiTestProgressIsCurrent.Bind(Progress)
	OnSucc := (Text, Usage) => _LLM_Menu_OnApiTestDone(true, Text,
		EntryId, Name, StartedTick, Owner, NotifyFn)
	OnFail := (Info := "") => _LLM_Menu_OnApiTestDone(false, "",
		EntryId, Name, StartedTick, Owner, NotifyFn, Info)
	; Logged before dispatch, not after: if the click reaches this function
	; there is always exactly one line proving it, so a silent menu click can
	; be told apart from a handler failure. No token, no prompt content.
	try LoggerInfo("LLM", "API test dispatched for '{1}' (model {2}).",
		Name, snapshot["Model"])
	if !LLM_AuxIsCurrent(Owner) || Progress.Get("owner", "") != Owner
			|| !_LLM_Menu_ApiTestProgressIsCurrent(Progress) {
		if Progress.Get("owner", "") == Owner
			_LLM_Menu_ApiTestProgressHide(Progress)
		try LLM_AuxFinish(Owner)
		return false
	}
	try {
		; Tag the reservation with the owned-probe kind so the engine's
		; keystroke cancels (ResetPredictions, CancelInflight) spare it, and
		; give the probe its own longer budget for cold models.
		if IsDecisions {
			Resolved := _LLMRemoteResolveEntry(snapshot)
			if !(Resolved is Map)
				throw Error("the entry has no usable key, address or model")
			ReqId := LLM_RemoteDecisions_Async(Resolved, LLM_REMOTE_DECISIONS_TEST["state"],
				LLM_REMOTE_DECISIONS_TEST["questions"],
				(Answers, Usage := "") => OnSucc(LLM_RemoteFormats_Encode(Answers), Usage),
				OnFail, LLM_REMOTE_KIND_API_TEST, LLM_API_TEST_TIMEOUT_MS, RequestCurrent)
		} else {
			ReqId := LLM_RemoteGenerate_Async(snapshot, spec["system_prompt"],
				spec["user_text"], spec["temperature"], OnSucc, OnFail, "",
				spec["max_tokens"], LLM_REMOTE_KIND_API_TEST,
				LLM_API_TEST_TIMEOUT_MS, RequestCurrent)
		}
		if _LLM_Menu_ApiTestProgressIsCurrent(Progress)
			Progress["req_id"] := ReqId
		else if IsInteger(ReqId) && ReqId > 0
			try LLM_RemoteCancelAsync(ReqId)
	} catch as Err {
		WasCurrent := _LLM_Menu_ApiTestProgressIsCurrent(Progress)
		try LLM_AuxFinish(Owner)
		if !WasCurrent
			return false
		try LoggerError("LLM", "API test dispatch failed: {1}.", Err.Message)
		_LLM_Menu_ApiTestProgressHide(Progress)
		_LLM_Menu_ApiTestTellFailure(Name, NotifyFn)
		return false
	}
	; A synchronously failed dispatch already ran the completion above: never
	; leave a progress behind it.
	if !LLM_AuxIsCurrent(Owner)
		_LLM_Menu_ApiTestProgressHide(Progress)
	return true
}

; Builds the user-visible verdict triple without touching UI or logs, so the
; mapping is unit-testable headlessly. Mirrors the validation flow wording.
; @param Info Map|nil Optional failure info (reason/status/message): the
;   provider's own verdict is appended so a 402 quota refusal never reads as
;   a generic unreachable.
; @return Map { ok, title, body }
_LLM_Menu_ApiTestTip(Ok, Name, Ms, Text, Info := "") {
	if (Ok && Text is String && Text != "") {
		Excerpt := StrLen(Text) > 120 ? SubStr(Text, 1, 120) . "..." : Text
		return Map("ok", true,
			"title", t("menu.llm.api_test_ok_title"),
			"body", Format(t("menu.llm.api_test_ok_body"), Name, Ms, Excerpt))
	}
	Body := StrReplace(t("menu.llm.api_unreachable_body"), "%s", Name)
	NetworkKey := Info is Map ? ManagedNetworkFailureWindows_MessageKey(Info.Get("network_report", 0)) : ""
	if NetworkKey != ""
		Body .= "`n" . t(NetworkKey)
	if Info is Map && Info.Get("reason", "") == "token_exchange"
		Body .= "`n" . t("menu.llm.api_token_exchange_failed")
	ServerLine := _LLM_Menu_ApiTestServerLine(Info)
	if (ServerLine != "")
		Body .= "`n" . ServerLine
	return Map("ok", false,
		"title", t("menu.llm.api_unreachable_title"),
		"body", Body)
}

; Whether a failed probe's canonical managed-network report proves the network
; missing (presentation kind "offline" in managed_network.json).
; @param Info Map|nil The probe's failure info.
; @return boolean
_LLM_Menu_ApiTestOffline(Info) {
	return Info is Map && ManagedNetworkFailureWindows_Kind(Info.Get("network_report", 0)) == "offline"
}

; Renders the provider's own verdict as a language-neutral bracketed line, so
; no locale key is needed for server English plus a status code.
; @return string "" when there is nothing to show.
_LLM_Menu_ApiTestServerLine(Info) {
	if !(Info is Map)
		return ""
	Status := (Info.Has("status") && Info["status"] is Number)
		? Integer(Info["status"]) : 0
	Msg := (Info.Has("message") && Info["message"] is String)
		? Trim(Info["message"]) : ""
	if (Msg == "")
		return ""
	return (Status > 0) ? Format("[{1}] {2}", Status, Msg) : Msg
}

; Publishes one probe completion. Stale results (entry changed or deleted
; mid-flight, driver suspended) are discarded silently like the validation
; flow — a late verdict must never relabel another entry.
; @return boolean True when the verdict was surfaced.
_LLM_Menu_OnApiTestDone(Ok, Text, EntryId, Name, StartedTick, Owner,
		NotifyFn := 0, Info := "", NowTick?) {
	global _LLM_Menu, _LLM_Menu_ApiTestProgress
	; The progress belongs to this Owner reference: hide it before every
	; exit, including stale and suspended ones, so no window ever lingers.
	; A newer probe owns its own progress and is never touched here.
	if ((_LLM_Menu_ApiTestProgress is Map)
		&& _LLM_Menu_ApiTestProgress.Has("owner")
		&& _LLM_Menu_ApiTestProgress["owner"] == Owner)
		_LLM_Menu_ApiTestProgressHide()
	if !LLM_AuxIsCurrent(Owner) || A_IsSuspended
		return false
	Matches := 0
	if (_LLM_Menu is Map) && _LLM_Menu.Has("api_entries")
			&& (_LLM_Menu["api_entries"] is Array) {
		for e in _LLM_Menu["api_entries"] {
			if (_LLM_MenuApiEntryGet(e, "Id", "") == EntryId)
				Matches += 1
		}
	}
	if (Matches != 1 || !LLM_AuxFinish(Owner))
		return false
	Ms := TickElapsed64(StartedTick, NowTick?)
	Tip := _LLM_Menu_ApiTestTip(Ok, Name, Ms, Text, Info)
	; An offline PC is no fault (maintainer report 2026-12-18): the verdict is a
	; calm notice naming the network, without the managed failure page or an
	; ERROR line, as the update check does for the same report kind.
	Offline := !Tip["ok"] && _LLM_Menu_ApiTestOffline(Info)
	_LLM_Menu_ApiTestSurface(Tip["title"], Tip["body"],
		(Tip["ok"] || Offline) ? "Iconi" : "Icon!", Tip["ok"], NotifyFn)
	if !Tip["ok"] && !Offline
		_LLM_Menu_ShowApiManagedFailure(Owner, Info, NotifyFn)
	if (Tip["ok"]) {
		try LoggerInfo("LLM", "API test for '{1}' succeeded in {2} ms ({3} reply chars).",
			Name, Ms, StrLen(Text))
	} else if (Offline) {
		try LoggerInfo("LLM", "API test for '{1}' found no network after {2} ms (cause {3}).",
			Name, Ms, Info["network_report"]["cause"])
	} else {
		ServerLine := _LLM_Menu_ApiTestServerLine(Info)
		try LoggerError("LLM", "API test for '{1}' failed after {2} ms — check the token, URL and model.{3}",
			Name, Ms, ServerLine == "" ? "" : " Server said: " . ServerLine)
	}
	return true
}





; ====================================
; ====================================
; ======= 3/ Persistence Layer =======
; ====================================
; ====================================

; Path of the JSON file holding the user's API entries. Lives next to the
; main config.toml so removing the whole config folder wipes API entries
; with everything else. Kept separate from config.toml because the schema
; is a nested array-of-maps that the project's flat-TOML writer would
; mangle.
_LLM_Menu_ApiEntriesPath() {
	global ConfigurationFile
	if !IsSet(ConfigurationFile) or ConfigurationFile == ""
		return ""
	SplitPath(ConfigurationFile, , &ParentDir)
	return ParentDir . "\api_entries.json"
}

_LLM_Menu_ApiEntryFieldsAreSafe(Entry) {
	if !(Entry is Map)
		return false
	for Field in ["Id", "Name", "Provider", "BaseUrl", "Token", "Model"] {
		if !Entry.Has(Field) || !(Entry[Field] is String)
				|| !_LLMRemote_ConfigScalarIsSafe(Entry[Field])
			return false
	}
	return true
}

; Parses and validates the complete persisted image before any row becomes
; visible. A malformed sibling invalidates the whole authority: publishing a
; prefix would make selection and credential identity depend on parser order.
; A well-formed row naming a provider this build no longer lists is the one
; exception: it is returned in "retired", never usable, and written back as is.
; Name stays a required field so a file this build writes still loads in the
; builds before 2026-10; its value, a name the user typed in those builds, is
; never read: every row shows the automatic name.
_LLM_Menu_ParseAndValidateApiEntries(Raw, Providers := unset, DecryptFn := 0) {
	global LLM_API_PROVIDERS
	if !IsSet(Providers)
		Providers := LLM_API_PROVIDERS
	Result := Map("ok", false, "entries", [], "retired", [], "reason", "")
	try Parsed := JsonParse(Raw)
	catch as Err {
		Result["reason"] := "invalid JSON: " . Err.Message
		return Result
	}
	if !(Parsed is Array) {
		Result["reason"] := "the top-level value is not an array"
		return Result
	}
	if !(Providers is Map) {
		Result["reason"] := "the provider catalogue is unavailable"
		return Result
	}
	SeenIds := Map()
	RequiredFields := ["Id", "Name", "Provider", "BaseUrl", "Token", "Model"]
	for Index, Entry in Parsed {
		if !(Entry is Map) {
			Result["reason"] := "entry " . Index . " is not an object"
			return Result
		}
		for Field in RequiredFields {
			if !Entry.Has(Field) || !(Entry[Field] is String) {
				Result["reason"] := "entry " . Index
					. " has a missing or non-string " . Field . " field"
				return Result
			}
			if !_LLMRemote_ConfigScalarIsSafe(Entry[Field]) {
				Result["reason"] := "entry " . Index
					. " has a control character in " . Field
				return Result
			}
		}
		EntryId := Entry["Id"]
		if Trim(EntryId) == "" {
			Result["reason"] := "entry " . Index . " has an empty Id"
			return Result
		}
		if SeenIds.Has(EntryId) {
			Result["reason"] := "duplicate API entry id '" . EntryId . "'"
			return Result
		}
		ProviderId := Entry["Provider"]
		if Trim(ProviderId) == "" {
			Result["reason"] := "entry " . Index . " has an empty provider"
			return Result
		}
		if !Providers.Has(ProviderId) {
			; A provider this build no longer lists is outdated, not corrupt:
			; the row is kept as stored (token still encrypted) so the next save
			; writes it back, and the rest of the file stays usable.
			Retired := Map()
			for Field in RequiredFields
				Retired[Field] := Entry[Field]
			SeenIds[EntryId] := true
			Result["retired"].Push(Retired)
			continue
		}
		Candidate := Map()
		for Field in RequiredFields
			Candidate[Field] := Entry[Field]
		try Candidate["Token"] := HasMethod(DecryptFn, "Call")
			? DecryptFn.Call(Entry["Token"])
			: LLM_ApiToken_Decrypt(Entry["Token"])
		catch as Err {
			Result["reason"] := "entry " . Index
				. " token decryption failed: " . Err.Message
			return Result
		}
		if !(Candidate["Token"] is String) {
			Result["reason"] := "entry " . Index
				. " token decryption returned a non-string value"
			return Result
		}
		if !_LLMRemote_ConfigScalarIsSafe(Candidate["Token"]) {
			Result["reason"] := "entry " . Index
				. " has a control character in decrypted Token"
			return Result
		}
		SeenIds[EntryId] := true
		Result["entries"].Push(Candidate)
	}
	Result["ok"] := true
	return Result
}


_LLM_Menu_ReportApiEntriesLoadFailure(Reason, ReportFn := 0) {
	if HasMethod(ReportFn, "Call") {
		try ReportFn.Call(Reason)
		catch as Err
			try LoggerError("LLM", "API-entry load reporter failed: {1}.", Err.Message)
		return false
	}
	try LoggerError("LLM", "Rejected api_entries.json: {1}.", Reason)
	return false
}


; One WARNING per outdated row, naming it as Linux does, so the user can fix the
; entry by hand: api_entries.json has no cleanup offer.
; @param Path {String} The api_entries.json the rows came from.
; @param Retired {Array} The rows _LLM_Menu_ParseAndValidateApiEntries kept aside.
; @param WarnFn {Func|Integer} Test seam for the log sink.
_LLM_Menu_ReportRetiredApiEntries(Path, Retired, WarnFn := 0) {
	Sink := HasMethod(WarnFn, "Call") ? WarnFn : (Message, Args*) => LoggerWarn("LLM", Message, Args*)
	for Row in Retired
		ConfigOutdatedReportInFile(Path, "entries[id=" . Row["Id"] . "]",
			"this build no longer lists its provider '" . Row["Provider"]
			. "'; the entry is not usable and is written back unchanged", Sink)
}


; Read api_entries.json on startup and publish only one completely validated
; authority. A missing file is normal first-run state; unreadable or corrupt
; files are reported and retained byte-for-byte for recovery.
_LLM_Menu_LoadApiEntries(ReadFn := 0, ReportFn := 0, DecryptFn := 0,
		Providers := unset) {
	global _LLM_Menu, LLM_API_PROVIDERS
	if !IsSet(Providers)
		Providers := LLM_API_PROVIDERS
	path := _LLM_Menu_ApiEntriesPath()
	if (path == "" or !FileExist(path))
		return true
	try {
		raw := HasMethod(ReadFn, "Call") ? ReadFn.Call(path)
			: FileRead(path, "UTF-8")
	} catch as Err {
		return _LLM_Menu_ReportApiEntriesLoadFailure(
			"the file could not be read: " . Err.Message, ReportFn)
	}
	Parsed := _LLM_Menu_ParseAndValidateApiEntries(raw, Providers, DecryptFn)
	if !Parsed["ok"]
		return _LLM_Menu_ReportApiEntriesLoadFailure(Parsed["reason"], ReportFn)
	entries := Parsed["entries"]
	_LLM_Menu_ReportRetiredApiEntries(path, Parsed["retired"])
	; Re-anchor the active id only if it still exists; otherwise pick the
	; first entry so a corrupted ``api_entry_id`` does not leave the user
	; with "no active entry" while entries exist on disk.
	active := _LLM_Menu_ResolveApiEntryId(entries, _LLM_Menu.Get("api_entry_id", _LLM_Menu_DefaultApiEntryId()))
	; Parsing and anchoring precede this bounded native authority publication.
	; Equal reload remains semantically current for existing general receipts;
	; only a final transaction claim pins this narrow publication revision.
	global _LLM_Menu_ApiPrivateAuthorityGeneration
	PreviousCritical := Critical("On")
	try {
		_LLM_Menu["api_entries"] := entries
		_LLM_Menu["api_entries_retired"] := Parsed["retired"]
		_LLM_Menu["api_entry_id"] := active
		_LLM_Menu_ApiPrivateAuthorityGeneration += 1
	} finally Critical(PreviousCritical)
	return true
}

; The loader and opening-source projection resolve a neutral selection alike.
_LLM_Menu_ResolveApiEntryId(Entries, Requested) {
	if !(Entries is Array) || !(Requested is String)
		throw TypeError("API selection requires validated entries and a String id.")
	Active := Requested
	if Active != "" {
		Found := false
		for Entry in Entries {
			if Entry["Id"] == Active {
				Found := true
				break
			}
		}
		if !Found
			Active := _LLM_Menu_DefaultApiEntryId()
	}
	if Active == _LLM_Menu_DefaultApiEntryId() && Entries.Length > 0
		Active := Entries[1]["Id"]
	return Active
}

; Unknown entry fields cannot be serialized losslessly by this six-field writer.
; Refuse replacement rather than interpreting future fields or losing their bytes.
_LLM_Menu_ApiEntriesFieldsOwned(Entry) {
	if !(Entry is Map)
		return false
	for Field in Entry {
		if !(Field is String) || !RegExMatch(Field, "^(Id|Name|Provider|BaseUrl|Token|Model)$")
			return false
	}
	return _LLM_Menu_ApiEntryFieldsAreSafe(Entry)
}

_LLM_Menu_ApiSourceOwned(Raw) {
	try Entries := JsonParse(Raw)
	catch
		return false
	if !(Entries is Array) || !_LLM_Menu_ApiEntryIdsAreUnique(Entries)
		return false
	for Entry in Entries {
		if !_LLM_Menu_ApiEntriesFieldsOwned(Entry)
			return false
	}
	return true
}

; Builds the exact api_entries.json image for a detached menu candidate. Token
; encryption therefore happens before the WAL captures either new target; no
; CRUD action ever writes this sibling store independently of config.toml.
_LLM_Menu_SerializeApiEntries(MenuState, EncryptFn := 0) {
	if !(MenuState is Map) || !MenuState.Has("api_entries")
			|| !(MenuState["api_entries"] is Array)
		return false
	entries := MenuState["api_entries"]
	lines := []
	for e in entries {
		if !_LLM_Menu_ApiEntriesFieldsOwned(e)
			return false
		fields := []
		for field in ["Id", "Name", "Provider", "BaseUrl", "Token", "Model"] {
			val := _LLM_MenuApiEntryGet(e, field, "")
			if !(val is String)
				return false
			if (field == "Token" and val != "") {
				try val := HasMethod(EncryptFn, "Call")
					? EncryptFn.Call(val) : LLM_ApiToken_Encrypt(val)
				catch as Err {
					try LoggerError("LLM", "API-token encryption raised: {1}.", Err.Message)
					return false
				}
				if !(val is String) || !LLM_ApiToken_IsValidEnvelope(val) {
					try LoggerError("LLM",
						"API-entry serialization refused an unencrypted token.")
					return false
				}
			}
			fields.Push('"' . field . '":"' . _LLM_MenuApiJsonEscape(val) . '"')
		}
		lines.Push("{" . _LLM_MenuJoin(fields, ",") . "}")
	}
	; Retired rows follow the live ones byte-for-byte as loaded (token still
	; encrypted); a live id that collides with one would make the image ambiguous.
	Retired := MenuState.Get("api_entries_retired", [])
	if !(Retired is Array)
		return false
	LiveIds := Map()
	for e in entries
		LiveIds[_LLM_MenuApiEntryGet(e, "Id", "")] := true
	for e in Retired {
		if !_LLM_Menu_ApiEntriesFieldsOwned(e) || LiveIds.Has(e["Id"])
			return false
		fields := []
		for field in ["Id", "Name", "Provider", "BaseUrl", "Token", "Model"]
			fields.Push('"' . field . '":"' . _LLM_MenuApiJsonEscape(e[field]) . '"')
		lines.Push("{" . _LLM_MenuJoin(fields, ",") . "}")
	}
	return "[" . _LLM_MenuJoin(lines, ",`n  ") . "]"
}

; Legacy one-file seam retained for focused serializer/write tests only. User
; CRUD actions must use LLM_Menu_CommitApiEntriesMutation so config.toml and
; api_entries.json cannot split. Unlike the former best-effort writer, every
; failure now has a strict false result.
_LLM_Menu_PersistApiEntries(MenuState := 0, WriterFn := 0) {
	PreviousCritical := Critical("Off")
	try return _LLM_Menu_PersistApiEntriesNonCritical(MenuState, WriterFn)
	finally Critical(PreviousCritical)
}

_LLM_Menu_PersistApiEntriesNonCritical(MenuState, WriterFn) {
	global _LLM_Menu
	if !(MenuState is Map)
		MenuState := _LLM_Menu
	path := _LLM_Menu_ApiEntriesPath()
	if (path == "")
		return false
	body := _LLM_Menu_SerializeApiEntries(MenuState)
	if !(body is String)
		return false
	if HasMethod(WriterFn, "Call") {
		try Written := WriterFn.Call(path, body)
		catch as e {
			try LoggerError("LLM", "Failed to persist API entries to '{1}': {2}", path, e.Message)
			return false
		}
		if (Written is Integer) && Written == 1
			return true
		try LoggerError("LLM", "Failed to persist API entries to '{1}': the writer refused the image.", path)
		return false
	}
	; Ensure the parent directory exists before writing — first run on a
	; freshly-checked-out repo would otherwise hit ENOENT.
	SplitPath(path, , &parent)
	if (parent != "" and !DirExist(parent))
		try DirCreate(parent)
	try {
		tmp := path . ".tmp"
		if !FSWriteDurable(tmp, body)
			throw Error("API-entry stage write was incomplete")
		if !FSUtf8ExactMatches(tmp, body)
			throw Error("API-entry stage bytes did not verify")
		if !FSAtomicMoveReplace(tmp, path)
			throw Error("API-entry stage could not be published")
		return true
	} catch as e {
		try LoggerError("LLM", "Failed to persist API entries to '{1}': {2}", path, e.Message)
		return false
	}
}





; ===============================
; ===============================
; ======= 4/ JSON Helpers =======
; ===============================
; ===============================

_LLM_MenuJoin(arr, sep) {
	out := ""
	for i, v in arr
		out .= (i > 1 ? sep : "") . v
	return out
}

_LLM_MenuApiJsonEscape(s) {
	return JsonStringContents(s)
}





; =================================================
; =================================================
; ======= 5/ Private Local Server Authority =======
; =================================================
; =================================================

global _LLM_Menu_ApiPrivateAuthorityGeneration := 0

; Lifecycle registers OnExit before this include's auto-execute initialization.
; Lazy private state cannot be re-zeroed by a later top-level assignment.
_LLM_Menu_ApiPrivateLifecycleState() {
	static State := Map("generation", 0, "attempt", 0)
	return State
}

/** @returns {Integer} Exact positive attempt; beginning also revokes old receipts. */
LLM_Menu_ApiPrivateBeginShutdown() {
	PreviousCritical := Critical("On")
	try {
		State := _LLM_Menu_ApiPrivateLifecycleState()
		State["generation"] += 1
		State["attempt"] := State["generation"]
		return State["attempt"]
	} finally Critical(PreviousCritical)
}

/** @returns {Boolean} True only for the exact active attempt canceled by a veto. */
LLM_Menu_ApiPrivateRefuseShutdown(ExactAttempt) {
	PreviousCritical := Critical("On")
	try {
		State := _LLM_Menu_ApiPrivateLifecycleState()
		if !(ExactAttempt is Integer) || ExactAttempt <= 0 || State["attempt"] != ExactAttempt
			return false
		State["generation"] += 1
		State["attempt"] := 0
		return true
	} finally Critical(PreviousCritical)
}

; Opaque receipts carry no source bytes or credentials into shared discoveries.
; Pointer-indexed storage does not retain the receipt itself; dropping the last
; native view releases its private snapshots rather than retaining every sweep.
_LLM_Menu_ApiPrivateSourceReceipts() {
	static Receipts := Map()
	return Receipts
}

/** Opaque native authority token; its private record is released with its last owner. */
class LLM_Menu_ApiPrivateSourceReceipt {
	__Delete() {
		Receipts := _LLM_Menu_ApiPrivateSourceReceipts()
		if Receipts.Has(ObjPtr(this))
			Receipts.Delete(ObjPtr(this))
	}
}

/** Private durable-candidate token; ordinary source receipts never inherit its authority. */
class LLM_Menu_ApiPrivateCandidateReceipt {
	__Delete() {
		Receipts := _LLM_Menu_ApiPrivateSourceReceipts()
		if Receipts.Has(ObjPtr(this))
			Receipts.Delete(ObjPtr(this))
	}
}

/**
 * Retains both exact private files and their effective native API authority.
 * @param {Map} Options Optional existing native I/O and transaction test seams.
 */
class LLM_Menu_ApiPrivateSourceOwner {
	__New(Options := unset) {
		if IsSet(Options) && !(Options is Map)
			throw TypeError("Private API ownership requires a native options Map.")
		this.Options := IsSet(Options) ? Options.Clone() : Map()
		this.Port := _ConfigTransitionRuntimePort(this.Options.Get("port", 0))
		this.Bundle := 0
		this.BoundReceipt := 0
		this.Writing := false
		this.RegistryProof := { registry: 0, shadow: 0 }
		this.SweepAdmission := false
		this.PausedRead := false
	}

	/**
	 * Returns native ports without exporting private snapshots through the receipt.
	 * The local server owner's reads cross a pause (PausedRead), so a sweep's
	 * cache outlives it; its writes keep the pause fence through Apply.
	 */
	Ports() {
		return Map("capture_source", ObjBindMethod(this, "Capture"),
			"source_current", ObjBindMethod(this, "SweepCurrent"),
			"entry", ObjBindMethod(this, "Entry"),
			"entry_bound", ObjBindMethod(this, "_PausedReadPort", "EntryBound"),
			"entries_bound", ObjBindMethod(this, "_PausedReadPort", "EntriesBound"),
			"views_bound", ObjBindMethod(this, "_PausedReadPort", "ViewsBound"),
			"admit", ObjBindMethod(this, "SweepAdmit"),
			"apply", ObjBindMethod(this, "Apply"))
	}

	/**
	 * Refuses incomplete, transitioning and foreign-owned configuration. A pause
	 * is not a cause (EDD-1): API entries change while paused, and what serves
	 * predictions (the bridge, readiness probes) waits for the resume.
	 */
	Admit() {
		PreviousCritical := Critical("Off")
		try return this._AdmitNonCritical()
		finally Critical(PreviousCritical)
	}

	; Every source operation compares the whole migration registry, so a changed
	; registry never mints currentness, and that comparison arms the proof below.
	; Only the local server sweep's own ports (SweepAdmit, SweepCurrent), which
	; revalidate hundreds of times (18 ms, 1,500 times in one join) and can write
	; nothing, reuse the proof; each sweep's Capture compares again, and so does a
	; bound bundle's admission and the transaction's own port.
	_AdmitNonCritical() {
		Standing := this.RegistryProof
		if !this.SweepAdmission || (this.Bundle is Object)
			Standing.registry := 0, Standing.shadow := 0
		if !ConfigMigrateWithRegistryProof(ConfigFullStateCanPersist, Standing)
			return false
		return this._AdmitContextNonCritical()
	}

	/** Admit for a local server sweep: reuses the proof of its last full comparison. */
	SweepAdmit() {
		return this._WithSweepAdmission(ObjBindMethod(this, "Admit"))
	}

	/** Current for a local server sweep: reuses the proof of its last full comparison. */
	SweepCurrent(Receipt) {
		return this._WithSweepAdmission(ObjBindMethod(this, "Current", Receipt))
	}

	_WithSweepAdmission(Operation) {
		Previous := this.SweepAdmission
		this.SweepAdmission := true
		try return this._PausedReadPort("_CallOperation", Operation)
		finally this.SweepAdmission := Previous
	}

	_CallOperation(Operation) {
		return Operation.Call()
	}

	; A read for the local server owner: a pause between its capture and now
	; does not retire it (EDD-1); the source images still must match.
	_PausedReadPort(Method, Args*) {
		Previous := this.PausedRead
		this.PausedRead := true
		try return this.%Method%(Args*)
		finally this.PausedRead := Previous
	}

	; This context fence grants no schema or source permission by itself.
	_AdmitContextNonCritical() {
		global _LLM_Menu_Loaded, _LifecycleLatestTransition
		if !IsSet(_LLM_Menu_Loaded) || !_LLM_Menu_Loaded
				|| ReloadTerminalHandoffActive()
				|| _LLM_Menu_ApiPrivateLifecycleState()["attempt"] != 0
			return false
		if IsSet(_LifecycleLatestTransition) && (_LifecycleLatestTransition is Object)
				&& !_LifecycleLatestTransition.finished
			return false
		if !_ConfigWriteTerminalIsActive()
			return !ConfigWriteLeaseBusy()
		global ConfigurationFile
		return (this.Bundle is Object)
			&& _ConfigWriteLeaseState().terminal == this.Bundle
			&& (_ConfigWriteLeaseSelectOwner(this.Bundle, ConfigurationFile) is Object)
			&& (_ConfigWriteLeaseSelectOwner(this.Bundle, _LLM_Menu_ApiEntriesPath()) is Object)
	}

	/** Mints authority only after decoded disk entries agree with ordered native RAM. */
	Capture() {
		PreviousCritical := Critical("Off")
		try return this._CaptureNonCritical()
		finally Critical(PreviousCritical)
	}

	_CaptureNonCritical() {
		global ConfigurationFile, _PathsFile, Features, _LLM_Menu
		global LLM_API_PROVIDERS, LLM_LOCAL_API_SERVERS, LLM_Defaults
		if !this.Admit() || !IsSet(Features) || !(Features is Map)
				|| !IsSet(_LLM_Menu) || !(_LLM_Menu is Map)
				|| !IsSet(LLM_Defaults) || !(LLM_Defaults is Map)
				|| !IsSet(LLM_API_PROVIDERS) || !(LLM_API_PROVIDERS is Map)
				|| !IsSet(LLM_LOCAL_API_SERVERS) || !(LLM_LOCAL_API_SERVERS is Map)
				|| !IsSet(_PathsFile) || !(_PathsFile is String) || _PathsFile == ""
				|| !IsSet(ConfigurationFile) || !(ConfigurationFile is String) || ConfigurationFile == ""
			return false
		if !(_LLM_Menu.Get("api_entries", 0) is Array)
				|| !(_LLM_Menu.Get("backend", 0) is String)
				|| !(_LLM_Menu.Get("api_entry_id", 0) is String)
				|| !LLM_Defaults.Has("llm_backend")
			return false
		Lifecycle := _LLM_Menu_ApiPrivateLifecycleState()
		; The pause state is a fence, not a refusal (EDD-1): a capture taken paused
		; commits paused, and a pause or a resume in between retires it. Only the
		; local server owner's reads cross it (_PausedReadPort).
		Held := Map("owner", this, "lifecycle", Lifecycle, "lifecycle_generation", Lifecycle["generation"],
			"paused", A_IsSuspended ? 1 : 0, "features", Features, "menu", _LLM_Menu,
			"config_path", ConfigurationFile, "api_path", _LLM_Menu_ApiEntriesPath(),
			"locator", _PathsFile, "providers", LLM_API_PROVIDERS,
			"servers", LLM_LOCAL_API_SERVERS, "defaults", LLM_Defaults,
			"default_backend", LLM_Defaults["llm_backend"],
			"backend", _LLM_Menu["backend"], "active_id", _LLM_Menu["api_entry_id"],
			"entries", LLM_Menu_DeepClone(_LLM_Menu["api_entries"]))
		; Admit above ran the full schema/persistence admission; nothing but RAM
		; reads separates it from this context fence.
		if !this._NativeContextCurrent(Held)
			return false
		try {
			ConfigImage := this._Snapshot(Held["config_path"])
			if !(ConfigImage is Map) || !this._NativeContextCurrent(Held)
				return false
			ApiImage := this._Snapshot(Held["api_path"])
			if !(ApiImage is Map) || !this._NativeContextCurrent(Held)
				return false
			if ApiImage["present"] {
				if !_LLM_Menu_ApiSourceOwned(ApiImage["content"])
					return false
				Parsed := _LLM_Menu_ParseAndValidateApiEntries(ApiImage["content"],
					Held["providers"], this.Options.Get("decrypt", 0))
				if !Parsed["ok"] || !this._EntriesEqual(Parsed["entries"], Held["entries"])
					return false
			} else if Held["entries"].Length
				return false
			if !this._ConfigAuthorityMatches(ConfigImage, Held)
				return false
			Held["config"] := ConfigImage
			Held["api"] := ApiImage
			if !this._ImagesCurrent(Held)
				return false
		} catch {
			; Decoder and native I/O errors can contain private input. Refuse without
			; forwarding their messages to diagnostics or a shared discovery result.
			try LoggerWarn("LLM", "Private API source acquisition was refused.")
			return false
		}
		Receipt := LLM_Menu_ApiPrivateSourceReceipt()
		_LLM_Menu_ApiPrivateSourceReceipts()[ObjPtr(Receipt)] := Held
		return Receipt
	}

	/** Rechecks exact files and complete relevant RAM without trusting a fresh disk hash. */
	Current(Receipt) {
		PreviousCritical := Critical("Off")
		try return this._CurrentNonCritical(Receipt)
		finally Critical(PreviousCritical)
	}

	_CurrentNonCritical(Receipt) {
		Held := this._Held(Receipt)
		if !(Held is Map)
			return false
		try return this._ImagesCurrent(Held)
		catch {
			try LoggerWarn("LLM", "Private API source revalidation was refused.")
			return false
		}
	}

	/** Returns detached active-first matching authority; false means proved absence. */
	Entry(ProviderId) {
		PreviousCritical := Critical("Off")
		try return this._EntryNonCritical(ProviderId)
		finally Critical(PreviousCritical)
	}

	_EntryNonCritical(ProviderId) {
		Receipt := this.Capture()
		if !(Receipt is LLM_Menu_ApiPrivateSourceReceipt)
			throw Error("The private API source authority is unavailable.")
		Held := this._Held(Receipt)
		if !(ProviderId is String) || !this._ViewAllowed(Held, ProviderId)
			throw ValueError("The requested local server is outside the native catalogue.")
		Entry := this._EntryFrom(Held, ProviderId)
		if !this.Current(Receipt)
			throw Error("The private API source authority changed during resolution.")
		return Entry is Map ? LLM_Menu_DeepClone(Entry) : false
	}

	/**
	 * Resolves detached entries from the exact originating verified source.
	 * @param {String} ProviderId Native local-provider identifier.
	 * @param {LLM_Menu_ApiPrivateSourceReceipt} Receipt Same-owner captured authority.
	 * @returns {Map|Integer} Detached entry, or false only for verified absence.
	 */
	EntryBound(ProviderId, Receipt) {
		PreviousCritical := Critical("Off")
		try return this._EntryBoundNonCritical(ProviderId, Receipt)
		finally Critical(PreviousCritical)
	}

	_EntryBoundNonCritical(ProviderId, Receipt) {
		Held := this._Held(Receipt)
		if !(Held is Map)
			throw Error("The private API source receipt is unavailable.")
		if !(ProviderId is String) || !this._ViewAllowed(Held, ProviderId)
			throw ValueError("The requested local server is outside the native catalogue.")
		if !this.Current(Receipt)
			throw Error("The private API source authority changed during resolution.")
		Entry := this._EntryFrom(Held, ProviderId)
		Detached := Entry is Map ? LLM_Menu_DeepClone(Entry) : false
		if !this.Current(Receipt)
			throw Error("The private API source authority changed during resolution.")
		return Detached
	}

	/** Returns one detached provider batch fenced by the same originating source. */
	EntriesBound(ProviderIds, Receipt) {
		PreviousCritical := Critical("Off")
		try {
			global _LLM_Menu_ApiPrivateAuthorityGeneration
			Held := this._Held(Receipt)
			if !(Held is Map)
				return false
			if !(ProviderIds is Array) || ProviderIds.Length == 0
				throw TypeError("Private API entry projection requires a provider batch.")
			CapturedIds := ProviderIds.Clone()
			Seen := Map()
			for Id in CapturedIds {
				if !(Id is String) || !this._ViewAllowed(Held, Id) || Seen.Has(Id)
					throw ValueError("Private API entry projection refuses an unknown or duplicate provider.")
				Seen[Id] := true
			}
			Authority := _LLM_Menu_ApiPrivateAuthorityGeneration
			if !this.Current(Receipt)
				return false
			Entries := Map()
			for Id in CapturedIds {
				Entry := this._EntryFrom(Held, Id)
				Entries[Id] := Entry is Map ? LLM_Menu_DeepClone(Entry) : 0
			}
			Projection := Map("source", Receipt, "entries", Entries, "backend", Held["backend"],
				"active_id", Held["active_id"], "menu_owner", Held["menu"], "authority", Authority)
			if !this.Current(Receipt) || this._Held(Receipt) != Held
					|| _LLM_Menu_ApiPrivateAuthorityGeneration != Authority
				return false
			return Projection
		} finally Critical(PreviousCritical)
	}

	/** Applies exact configured fields through the existing joint WAL and native lifecycle. */
	Apply(ProviderId, Fields, Receipt, AdmissionFn, SelectModel) {
		PreviousCritical := Critical("Off")
		try return this._ApplyNonCritical(ProviderId, Fields, Receipt, AdmissionFn, SelectModel)
		finally Critical(PreviousCritical)
	}

	_ApplyNonCritical(ProviderId, Fields, Receipt, AdmissionFn, SelectModel) {
		if this.Writing || !(Fields is Map) || !HasMethod(AdmissionFn, "Call")
				|| !((SelectModel is Integer) && (SelectModel == 0 || SelectModel == 1))
				|| !this.Current(Receipt)
			return false
		Held := this._Held(Receipt)
		if !(ProviderId is String) || !this._ViewAllowed(Held, ProviderId)
			return false
		for Key in ["base_url", "token", "model"] {
			if !Fields.Has(Key) || !(Fields[Key] is String)
					|| !_LLMRemote_ConfigScalarIsSafe(Fields[Key])
				return false
		}
		Dynamic := SubStr(ProviderId, 1, 11) == "configured:"
		if Fields.Count != 3 || Trim(Fields["model"]) == ""
				|| !RegExMatch(Fields["base_url"], "i)^https?://[^[:space:]]+$")
				|| (!Dynamic && !LocalServerAuthTokenAllowed(ProviderId, Fields["token"], Held["servers"]))
			return false
		OldEntry := this._EntryFrom(Held, ProviderId)
		if !SelectModel && (!(OldEntry is Map) || !(Fields["model"] == OldEntry["Model"]))
			return false
		EditId := OldEntry is Map ? OldEntry["Id"] : ""
		NewEntry := OldEntry is Map ? LLM_Menu_DeepClone(OldEntry)
			: Map("Id", _LLM_Menu_NewApiId(), "Name", ProviderId . "/" . Fields["model"],
				"Provider", ProviderId, "BaseUrl", "", "Token", "", "Model", "")
		NewEntry["BaseUrl"] := Fields["base_url"]
		NewEntry["Token"] := Fields["token"]
		NewEntry["Model"] := Fields["model"]
		; A generic row keeps its saved provider. Reject address/key edits that
		; would leave its catalogue affinity or actual provider policy before WAL.
		if !(NewEntry["Provider"] == ProviderId)
				&& ((!Dynamic && !LocalServerAuthEntryMatches(NewEntry["Provider"], NewEntry["BaseUrl"], ProviderId, Held["servers"]))
					|| (Dynamic && !(_LocalServerAuthLoopbackIdentity(NewEntry["BaseUrl"]) is Map))
					|| !LocalServerAuthEntryTokenAllowed(NewEntry["Provider"], NewEntry["Token"], NewEntry["BaseUrl"], Held["servers"]))
			return false
		this.Writing := true
		try {
			Committed := LLM_Menu_CommitApiEntriesMutation("the local AI server selection",
				(Candidate) => this._Mutate(Candidate, NewEntry, EditId, SelectModel),
				this.Options.Get("apply", _LLM_Menu_ApplyApiEntriesCommitted), this.Port,
				this.Options.Get("notify", 0), this.Options.Get("acquire", 0),
				this.Options.Get("settle", 0), this.Options.Get("collect", 0),
				this.Options.Get("build_config", 0), this.Options.Get("serialize", 0),
				this.Options.Get("pause", 0), Receipt, this, AdmissionFn)
			if !((Committed is Integer) && Committed == 1)
				return false
			Acknowledged := this.Capture()
			if !(Acknowledged is LLM_Menu_ApiPrivateSourceReceipt)
				return false
			Published := this._Held(Acknowledged)
			Actual := this._EntryFrom(Published, ProviderId)
			if !(Actual is Map) || !this._EntriesEqual([Actual], [NewEntry])
					|| (SelectModel && (Published["backend"] != "api" || Published["active_id"] != NewEntry["Id"]))
					|| !this.Current(Acknowledged)
				return false
			return Map("saved", true, "entry_id", NewEntry["Id"], "selected", SelectModel == 1)
		} finally this.Writing := false
	}

	/** Binds only the exact acquired terminal bundle; foreign barriers remain refused. */
	BindBundle(Receipt, Bundle) {
		Held := this._Held(Receipt)
		if !(Held is Map) || (this.Bundle is Object) || !(Bundle is Object)
				|| _ConfigWriteLeaseState().terminal != Bundle
				|| !(_ConfigWriteLeaseSelectOwner(Bundle, Held["config_path"]) is Object)
				|| !(_ConfigWriteLeaseSelectOwner(Bundle, Held["api_path"]) is Object)
			return false
		this.Bundle := Bundle
		this.BoundReceipt := Receipt
		return true
	}

	/** Releases permission to bypass only this owner's admitted terminal lease. */
	UnbindBundle(Bundle) {
		if this.Bundle == Bundle {
			this.Bundle := 0
			this.BoundReceipt := 0
		}
	}

	/** Returns detached original expected images; receipt validation owns their provenance. */
	Expected(Receipt) {
		Held := this._Held(Receipt)
		if !(Held is Map) || !this.Current(Receipt)
			return false
		return Map("config", Map("present", Held["config"]["present"], "hash", Held["config"]["hash"]),
			"api", Map("present", Held["api"]["present"], "hash", Held["api"]["hash"]))
	}

	/**
	 * Captures only this transaction's exact durable-new files and retained old RAM.
	 * @param {Object} Receipt Original opaque source receipt.
	 * @param {Object} Bundle Exact admitted joint transaction bundle.
	 * @param {String} ConfigContent Acknowledged candidate configuration image.
	 * @param {String} ApiContent Acknowledged candidate API image.
	 * @returns {Object|Integer} Distinct private capability, or false on drift.
	 */
	CaptureCandidate(Receipt, Bundle, ConfigContent, ApiContent) {
		PreviousCritical := Critical("Off")
		try return this._CaptureCandidateNonCritical(Receipt, Bundle, ConfigContent, ApiContent)
		finally Critical(PreviousCritical)
	}

	_CaptureCandidateNonCritical(Receipt, Bundle, ConfigContent, ApiContent) {
		Held := this._Held(Receipt)
		if !(Held is Map) || this.BoundReceipt != Receipt || this.Bundle != Bundle || !(Bundle is Object)
				|| !this._NativeCurrent(Held)
			return false
		try {
			ConfigExpected := ConfigTransitionExpectedOld(1, ConfigContent, this.Port)
			ApiExpected := ConfigTransitionExpectedOld(1, ApiContent, this.Port)
			if !(ConfigExpected is Map) || !(ApiExpected is Map)
					|| !this._NativeCurrent(Held)
				return false
			Candidate := Map("owner", this, "source", Receipt, "bundle", Bundle,
				"config", ConfigExpected, "api", ApiExpected)
			if !this._ImagesCurrent(Held, Candidate)
				return false
		} catch {
			try LoggerWarn("LLM", "Private durable API candidate validation was refused.")
			return false
		}
		Capability := LLM_Menu_ApiPrivateCandidateReceipt()
		_LLM_Menu_ApiPrivateSourceReceipts()[ObjPtr(Capability)] := Candidate
		return Capability
	}

	/** Revalidates a distinct transaction capability without granting old source authority. */
	CandidateCurrent(Capability) {
		PreviousCritical := Critical("Off")
		try return this._CandidateCurrentNonCritical(Capability)
		finally Critical(PreviousCritical)
	}

	_CandidateCurrentNonCritical(Capability) {
		if !(Capability is LLM_Menu_ApiPrivateCandidateReceipt)
			return false
		Candidate := _LLM_Menu_ApiPrivateSourceReceipts().Get(ObjPtr(Capability), 0)
		if !(Candidate is Map) || Candidate["owner"] != this || this.Bundle != Candidate["bundle"]
				|| this.BoundReceipt != Candidate["source"]
			return false
		Held := this._Held(Candidate["source"])
		if !(Held is Map)
			return false
		try return this._ImagesCurrent(Held, Candidate)
		catch {
			try LoggerWarn("LLM", "Private durable API candidate revalidation was refused.")
			return false
		}
	}

	/** Validates the originating logical view with a distinct durable-candidate contract. */
	CandidateAdmitted(Capability, AdmissionFn) {
		PreviousCritical := Critical("Off")
		try return this._CandidateAdmittedNonCritical(Capability, AdmissionFn)
		finally Critical(PreviousCritical)
	}

	_CandidateAdmittedNonCritical(Capability, AdmissionFn) {
		if !HasMethod(AdmissionFn, "Call") || !this.CandidateCurrent(Capability)
			return false
		try Admitted := AdmissionFn.Call("committed", Capability)
		catch {
			try LoggerWarn("LLM", "Private durable API view admission was refused.")
			return false
		}
		return (Admitted is Integer) && Admitted == 1 && this.CandidateCurrent(Capability)
	}

	/** Publishes after all I/O/scans, then claims only bounded native owner state. */
	PublishCandidate(CandidateFeatures, CandidateMenu, Capability, AdmissionFn) {
		PreviousCritical := Critical("Off")
		try return this._PublishCandidateNonCritical(CandidateFeatures, CandidateMenu, Capability, AdmissionFn)
		finally Critical(PreviousCritical)
	}

	_PublishCandidateNonCritical(CandidateFeatures, CandidateMenu, Capability, AdmissionFn) {
		global Features, _LLM_Menu, _LLM_Menu_ApiPrivateAuthorityGeneration
		if !(CandidateFeatures is Map) || !(CandidateMenu is Map)
				|| !(Capability is LLM_Menu_ApiPrivateCandidateReceipt)
			return false
		Candidate := _LLM_Menu_ApiPrivateSourceReceipts().Get(ObjPtr(Capability), 0)
		if !(Candidate is Map) || Candidate["owner"] != this
				|| !(Candidate["bundle"] is Object) || this.Bundle != Candidate["bundle"]
				|| this.BoundReceipt != Candidate["source"]
			return false
		Held := this._Held(Candidate["source"])
		if !(Held is Map)
			return false
		; Capture BEFORE all final semantic/admission/file validation. Never pin a
		; fresh native revision after an earlier source or model proof.
		Stamp := this._CaptureNativeClaim(Held, Candidate)
		; This private mutation owns API fields only. Establish unchanged picker
		; selections outside Critical; the ordinary publisher's no-change branch
		; has exactly the two native Map assignments performed below.
		if !(Stamp is Map) || !AppPicker_SelectionsEqual(Held["menu"].Get(ConfigLeaf.DISABLED_APPS, []),
				CandidateMenu.Get(ConfigLeaf.DISABLED_APPS, []))
				|| !this.CandidateAdmitted(Capability, AdmissionFn)
			return false
		PreviousCritical := Critical("On")
		try {
			if !this._NativeClaimCurrent(Stamp)
				return false
			; Native composition supplies a pure bounded claim: no I/O, paths,
			; logging, model scans or effects, preserving inherited Critical.
			try Claimed := AdmissionFn.Call("claim", Capability)
			catch
				return false
			if !((Claimed is Integer) && Claimed == 1) || !this._NativeClaimCurrent(Stamp)
				return false
			Features := CandidateFeatures
			_LLM_Menu := CandidateMenu
			_LLM_Menu_ApiPrivateAuthorityGeneration += 1
			return true
		} finally Critical(PreviousCritical)
	}

	; Capture BEFORE complete validation. Never stamp a new publication revision
	; onto an earlier semantic scan. Real writers publish detached owners; loading
	; publishes a fresh array/id with the revision. General receipts still inspect
	; all six fields and refuse arbitrary in-place semantic changes.
	_CaptureNativeClaim(Held, Candidate) {
		global Features, _LLM_Menu, _LLM_Menu_ApiPrivateAuthorityGeneration
		global _LifecycleLatestTransition, _ReloadTerminalHandoff
		global _ConfigBootReadFailed, _ConfigBootRejectedOverrides
		Llm := Features.Get("llm", 0), Models := Llm is Map ? Llm.Get("models", 0) : 0
		if !(Llm is Map) || !(Models is Map)
			return false
		LeaseState := _ConfigWriteLeaseState()
		ConfigToken := _ConfigWriteLeaseSelectOwner(Candidate["bundle"], Held["config_path"])
		ApiToken := _ConfigWriteLeaseSelectOwner(Candidate["bundle"], Held["api_path"])
		LocatorToken := _ConfigWriteLeaseSelectOwner(Candidate["bundle"], Held["locator"])
		if !(ConfigToken is Object) || !(ApiToken is Object) || !(LocatorToken is Object)
			return false
		Refusals := _TOML_WriteRefusals(), RefusalKey := _TOML_WriteRefusalKey(Held["config_path"])
		Stamp := Map("generation", _LLM_Menu_ApiPrivateAuthorityGeneration,
			"lifecycle", Held["lifecycle"], "lifecycle_generation", Held["lifecycle_generation"],
			"held", Held, "source", Candidate["source"], "bundle", Candidate["bundle"],
			"llm", Llm, "models", Models, "entries", _LLM_Menu.Get("api_entries", 0),
			ConfigLeaf.DISABLED_APPS, _LLM_Menu.Get(ConfigLeaf.DISABLED_APPS, 0),
			"lease_state", LeaseState, "lease_owners", LeaseState.owners,
			"config_token", ConfigToken, "api_token", ApiToken, "locator_token", LocatorToken,
			"refusals", Refusals, "refusal_key", RefusalKey,
			"transition", _LifecycleLatestTransition, "handoff", _ReloadTerminalHandoff)
		; Logging/path helpers and ordered semantic scans are allowed only here,
		; before the final Critical. Native claim then rechecks this exact stamp.
		if !this._NativeCurrent(Held) || !this._NativeClaimCurrent(Stamp)
			return false
		return Stamp
	}

	; Pure, fixed-size native comparisons. No filesystem, path helpers, logging,
	; acquisition, ordered collections or callback execution belongs here.
	_NativeClaimCurrent(Stamp) {
		global ConfigurationFile, _PathsFile, Features, _LLM_Menu
		global LLM_API_PROVIDERS, LLM_LOCAL_API_SERVERS, LLM_Defaults, _LLM_Menu_Loaded
		global _LLM_Menu_ApiPrivateAuthorityGeneration, _LifecycleLatestTransition
		global _ReloadTerminalHandoff
		global _ConfigBootReadFailed, _ConfigBootRejectedOverrides
		Held := Stamp["held"], State := Stamp["lease_state"]
		Transition := Stamp["transition"], Handoff := Stamp["handoff"]
		return _LLM_Menu_Loaded && !_ConfigBootReadFailed && !_ConfigBootRejectedOverrides
			&& (A_IsSuspended ? 1 : 0) == Held["paused"]
			&& Stamp["lifecycle"]["attempt"] == 0
			&& Stamp["lifecycle"]["generation"] == Stamp["lifecycle_generation"]
			&& _LifecycleLatestTransition == Transition
			&& (!(Transition is Object) || Transition.finished)
			&& _ReloadTerminalHandoff == Handoff && (!(Handoff is Map) || Handoff["state"] == "cancel_failed")
			&& Stamp["refusals"].Get(Stamp["refusal_key"], "") == ""
			&& _LLM_Menu_ApiPrivateAuthorityGeneration == Stamp["generation"]
			&& this.Bundle == Stamp["bundle"] && this.BoundReceipt == Stamp["source"]
			&& State.terminal == Stamp["bundle"] && State.owners == Stamp["lease_owners"]
			&& State.owners.Get(Stamp["config_token"].key, 0) == Stamp["config_token"]
			&& State.owners.Get(Stamp["api_token"].key, 0) == Stamp["api_token"]
			&& State.owners.Get(Stamp["locator_token"].key, 0) == Stamp["locator_token"]
			&& Features == Held["features"] && _LLM_Menu == Held["menu"]
			&& Features.Get("llm", 0) == Stamp["llm"] && Stamp["llm"].Get("models", 0) == Stamp["models"]
			&& Stamp["models"].Get("selected", 0) == Held["backend"]
			&& ConfigurationFile == Held["config_path"] && _PathsFile == Held["locator"]
			&& LLM_API_PROVIDERS == Held["providers"] && LLM_LOCAL_API_SERVERS == Held["servers"]
			&& LLM_Defaults == Held["defaults"] && LLM_Defaults.Get("llm_backend", 0) == Held["default_backend"]
			&& _LLM_Menu.Get("backend", 0) == Held["backend"] && _LLM_Menu.Get("api_entry_id", 0) == Held["active_id"]
			&& _LLM_Menu.Get("api_entries", 0) == Stamp["entries"]
			&& _LLM_Menu.Get(ConfigLeaf.DISABLED_APPS, 0) == Stamp[ConfigLeaf.DISABLED_APPS]
	}

	_Held(Receipt) {
		if !(Receipt is LLM_Menu_ApiPrivateSourceReceipt)
			return false
		Held := _LLM_Menu_ApiPrivateSourceReceipts().Get(ObjPtr(Receipt), 0)
		return (Held is Map) && Held["owner"] == this ? Held : false
	}

	_NativeCurrent(Held) {
		global ConfigurationFile, _PathsFile, Features, _LLM_Menu
		global LLM_API_PROVIDERS, LLM_LOCAL_API_SERVERS, LLM_Defaults
		Llm := Features.Get("llm", 0)
		if !(Llm is Map) || !(Llm.Get("models", 0) is Map)
				|| !(Llm["models"].Get("selected", 0) == Held["backend"])
			return false
		return this.Admit() && this._NativeContextCurrent(Held)
	}

	_NativeContextCurrent(Held) {
		global ConfigurationFile, _PathsFile, Features, _LLM_Menu
		global LLM_API_PROVIDERS, LLM_LOCAL_API_SERVERS, LLM_Defaults
		Llm := Features.Get("llm", 0)
		if !(Llm is Map) || !(Llm.Get("models", 0) is Map)
				|| !(Llm["models"].Get("selected", 0) == Held["backend"])
			return false
		return this._AdmitContextNonCritical() && Features == Held["features"] && _LLM_Menu == Held["menu"]
			&& ConfigurationFile == Held["config_path"] && _PathsFile == Held["locator"]
			&& _LLM_Menu_ApiEntriesPath() == Held["api_path"]
			&& LLM_API_PROVIDERS == Held["providers"] && LLM_LOCAL_API_SERVERS == Held["servers"]
			&& LLM_Defaults == Held["defaults"] && LLM_Defaults.Get("llm_backend", 0) == Held["default_backend"]
			&& _LLM_Menu.Get("backend", 0) == Held["backend"]
			&& _LLM_Menu.Get("api_entry_id", 0) == Held["active_id"]
			&& this._EntriesEqual(_LLM_Menu.Get("api_entries", 0), Held["entries"])
			&& Held["lifecycle"]["attempt"] == 0
			&& Held["lifecycle"]["generation"] == Held["lifecycle_generation"]
			&& (this.PausedRead || (A_IsSuspended ? 1 : 0) == Held["paused"])
	}

	_Snapshot(Path) {
		Result := _ConfigTransitionReadSnapshot(this.Port, Path)
		return ConfigTransitionResultIs(Result, "snapshot") ? Result["snapshot"] : false
	}

	_ImagesCurrent(Held, Expected := unset) {
		; Classified second reads fence mutations during snapshot/hash/decrypt. This
		; is current-at-check authority; the WAL owns the final expected-image claim.
		Images := IsSet(Expected) ? Expected : Held
		; The full schema/persistence admission (a fresh registry comparison,
		; about 25 ms) closes the operation below, after every read: a refusal
		; that appears while the files are read is still refused there. Opening
		; with it too doubled the cost of every check, which a menu build pays
		; seven times (llm-source-current-single-admission).
		if !this._NativeContextCurrent(Held)
			return false
		loop 2 {
			if !this._NativeContextCurrent(Held)
				return false
			for Key in ["config", "api"] {
				Observed := this._Snapshot(Held[Key . "_path"])
				if !(Observed is Map) || !this._NativeContextCurrent(Held)
						|| !_ConfigTransitionSnapshotMatches(Observed, Images[Key]["present"], Images[Key]["hash"])
					return false
			}
		}
		return this._NativeCurrent(Held)
	}

	_EntriesEqual(Left, Right) {
		if !(Left is Array) || !(Right is Array) || Left.Length != Right.Length
				|| !_LLM_Menu_ApiEntryIdsAreUnique(Left) || !_LLM_Menu_ApiEntryIdsAreUnique(Right)
			return false
		for Index, Entry in Left {
			if !_LLM_Menu_ApiEntriesFieldsOwned(Entry) || !_LLM_Menu_ApiEntriesFieldsOwned(Right[Index])
				return false
			for Field in ["Id", "Name", "Provider", "BaseUrl", "Token", "Model"]
				if !(Entry[Field] == Right[Index][Field])
					return false
		}
		return true
	}

	_ConfigAuthorityMatches(Image, Held) {
		Document := TOML_ParseDocument(Image["content"], &Records, &Physical)
		for Record in Physical {
			if Record.Kind == "opaque"
				return false
		}
		; The actual legacy loader uses flat case-insensitive sections. Never stamp
		; an ignored semantic alias with a fresh hash beside stale default RAM.
		; Only canonical physical spelling is supported by this bounded projection;
		; config_scope remains the owner of normalization outside this AI port.
		if !this._ConfigProjectionCanonical(Document, Records)
			return false
		Meta := Document.Get("_meta", Map())
		if !(Meta is Map) || (Meta.Has("schema_version")
				&& (!_ConfigMigrateIsVersion(Meta["schema_version"])
				|| Meta["schema_version"] > ConfigMigrateCurrentVersion()))
			return false
		Llm := Document.Get("llm", Map())
		if !(Llm is Map)
			return false
		Models := Llm.Get("models", Map())
		if !(Models is Map)
			return false
		Backend := Models.Get("selected", Held["default_backend"])
		if !(Backend is String) || !LLM_Option_TryNormalize("backend", Backend, &Normalized)
				|| !(Normalized == Held["backend"])
			return false
		ActiveId := Llm.Get("api_entry_id", "")
		if !(ActiveId is String) || !_LLMRemote_ConfigScalarIsSafe(ActiveId)
			return false
		if ActiveId != "" && _LLM_Menu_ApiEntryIdCount(Held["entries"], ActiveId) != 1
			ActiveId := ""
		if ActiveId == "" && Held["entries"].Length
			ActiveId := Held["entries"][1]["Id"]
		return ActiveId == Held["active_id"]
	}

	_ConfigProjectionCanonical(Document, Records) {
		for Key in Document {
			if (StrLower(Key) == "llm" && !(Key == "llm"))
					|| (StrLower(Key) == "_meta" && !(Key == "_meta"))
				return false
		}
		for Pair in [["llm", "models"], ["llm", "api_entry_id"], ["_meta", "schema_version"]] {
			Table := Document.Get(Pair[1], Map())
			if !(Table is Map)
				return false
			for Key in Table {
				if StrLower(Key) == Pair[2] && !(Key == Pair[2])
					return false
			}
		}
		Llm := Document.Get("llm", Map())
		Models := Llm.Get("models", Map())
		if !(Models is Map)
			return false
		for Key in Models {
			if StrLower(Key) == "selected" && !(Key == "selected")
				return false
		}
		for Record in Records {
			Path := Record.Path
			if Path.Length == 0
				continue
			if Path[1] == "llm" {
				if Path.Length == 1 && Record.Value is Map
						&& (Record.Value.Has("models") || Record.Value.Has("api_entry_id"))
					return false
				if Path.Length >= 2 && Path[2] == "models" {
					if Path.Length < 3 || (Path[3] == "selected"
							&& (!(Record.NativeSection == ConfigKey.LLM_MODELS) || !(Record.NativeKey == "selected")))
						return false
				}
				if Path.Length >= 2 && Path[2] == "api_entry_id"
						&& (!(Record.NativeSection == "llm") || !(Record.NativeKey == "api_entry_id"))
					return false
			}
			if Path[1] == "_meta" {
				if Path.Length == 1 && Record.Value is Map && Record.Value.Has("schema_version")
					return false
				if Path.Length >= 2 && Path[2] == "schema_version"
						&& (!(Record.NativeSection == "_meta") || !(Record.NativeKey == "schema_version"))
					return false
			}
		}
		return true
	}

	/** Projects view membership and entries through the exact originating receipt. */
	ViewsBound(Receipt, BaseOrder) {
		PreviousCritical := Critical("Off")
		try {
			Held := this._Held(Receipt)
			if !(Held is Map) || !(BaseOrder is Array)
				return false
			Order := BaseOrder.Clone(), Servers := Map()
			for Id in Order {
				if !(Id is String) || !Held["servers"].Has(Id) || Servers.Has(Id)
					throw ValueError("Private configured views require the original local catalogue order.")
				Servers[Id] := Held["servers"][Id].Clone()
			}
			Configured := LocalServerAuthConfiguredViews(Held["entries"], Held["servers"], Held["providers"])
			for Id in Configured["order"] {
				Order.Push(Id)
				Servers[Id] := Configured["views"][Id].Clone()
			}
			Projection := this.EntriesBound(Order, Receipt)
			if !(Projection is Map)
				return false
			Projection["order"] := Order
			Projection["servers"] := Servers
			return Projection
		} finally Critical(PreviousCritical)
	}

	_ViewAllowed(Held, Id) {
		if Held["servers"].Has(Id)
			return true
		return SubStr(Id, 1, 11) == "configured:" && this._EntryFrom(Held, Id) is Map
	}

	_EntryFrom(Held, ProviderId) {
		if SubStr(ProviderId, 1, 11) == "configured:" {
			EntryId := SubStr(ProviderId, 12)
			for Entry in Held["entries"] {
				if Entry["Id"] == EntryId && Held["providers"].Has(Entry["Provider"])
						&& ((Entry["Provider"] == "openai") || (Entry["Provider"] == "openai_compat"))
						&& _LocalServerAuthLoopbackIdentity(Entry["BaseUrl"]) is Map
					return Entry
			}
			return false
		}
		; Explicit catalogue identities remain authoritative over generic aliases,
		; including when a generic entry happens to be the active API selection.
		for ExactProvider in [true, false] {
			First := false
			for Entry in Held["entries"] {
				if (Entry["Provider"] == ProviderId) != ExactProvider
						|| !LocalServerAuthEntryMatches(Entry["Provider"], Entry["BaseUrl"], ProviderId, Held["servers"])
					continue
				if Entry["Id"] == Held["active_id"]
					return Entry
				if !(First is Map)
					First := Entry
			}
			if First is Map
				return First
		}
		return false
	}

	_Mutate(Candidate, NewEntry, EditId, SelectModel) {
		OldActive := Candidate.Get("api_entry_id", "")
		if !_LLM_Menu_UpsertApiEntryCandidate(Candidate, NewEntry, EditId)
			return false
		Candidate["api_entry_id"] := SelectModel ? NewEntry["Id"] : OldActive
		if SelectModel
			Candidate["backend"] := "api"
		return true
	}
}


global _LLM_Menu_ApiFailureEpoch := 0

_LLM_Menu_ApiFailureCurrent(Owner) {
	global _LLM_Menu, _LLM_Menu_ApiFailureEpoch, _LLM_Menu_ApiPrivateAuthorityGeneration
	if !(Owner is Map) || Owner.Get("api_failure_epoch", 0) != _LLM_Menu_ApiFailureEpoch
		|| Owner.Get("api_failure_authority", -1) != _LLM_Menu_ApiPrivateAuthorityGeneration
		|| Owner.Get("backend_generation", -1) != LLM_AuxGeneration()
		|| Owner.Get("endpoint_generation", -1) != LLM_AuxGeneration()
		|| Owner.Get("lifecycle_generation", -1) != LLM_AuxGeneration()
		|| !(Owner.Get("api_failure_snapshot", 0) is Map)
		return false
	Snapshot := Owner["api_failure_snapshot"]
	Matches := 0
	if _LLM_Menu is Map && _LLM_Menu.Get("api_entries", 0) is Array {
		for Entry in _LLM_Menu["api_entries"] {
			if !_ManagedNetwork_Equal(_LLM_MenuApiEntryGet(Entry, "Id", ""), Snapshot["Id"])
				continue
			for Field, Value in Snapshot
				if !_ManagedNetwork_Equal(_LLM_MenuApiEntryGet(Entry, Field, ""), Value)
					return false
			Matches += 1
		}
	}
	return Matches == 1 && !A_IsSuspended
}

_LLM_Menu_ShowApiManagedFailure(Owner, Info, NotifyFn := 0, PresentFn := 0) {
	if !(Info is Map) || !_LLM_Menu_ApiFailureCurrent(Owner)
		return false
	EntryId := Owner["api_failure_snapshot"]["Id"]
	return ManagedNetworkTerminalFailure.Publish("api_test", Info.Get("network_report", 0),
		() => _LLM_Menu_ApiFailureCurrent(Owner), "menu.llm.api_unreachable_title",
		() => _LLM_Menu_TestActiveApiEntry(NotifyFn, EntryId), PresentFn)
}





; ===========================================
; ===========================================
; ======= 6/ Model Selector Page Rows =======
; ===========================================
; ===========================================

/**
 * The model selector page's API rows: one per model the entry's provider
 * listed, or, while that listing is pending, refused or unavailable, the
 * provider's known models and a typed-id row with the reason as its hint
 * (LLM_ApiListingPlan, the port of _shared/ai/engine/api/model_listing.lua). An
 * entry without its key keeps one greyed row that offers the edit setting it.
 * @param {Map} Rows Page rows by "<backend>`n<name>", filled.
 * @param {Array} Models Row JSON, filled.
 * @param {Map|Integer} Listings Listing state by entry id; 0 when never asked.
 */
_LLM_Menu_ApiEntryPageRows(Rows, Models, Listings := 0) {
	global _LLM_Menu, LLM_LOCAL_API_SERVERS, LLM_API_PROVIDERS
	Entries := _LLM_Menu.Has("api_entries") && _LLM_Menu["api_entries"] is Array ? _LLM_Menu["api_entries"] : []
	ActiveId := _LLM_Menu.Get("api_entry_id", "")
	if Entries.Length == 0
		return
	Names := _LLM_Menu_ApiEntryNameList(Entries)
	; Two entries of one provider and host can share a model name: each entry's
	; own model wins, then the first entry keeps a shared known model or
	; typed-id row (_LLM_Menu_ApiPageRow keeps the first name).
	Later := []
	for Index, Entry in Entries {
		Id := _LLM_MenuApiEntryGet(Entry, "Id", "")
		ProviderId := _LLM_MenuApiEntryGet(Entry, "Provider", "")
		; The same token rule as the request path: an entry its endpoint
		; would refuse, or whose restored key DPAPI cannot decrypt here, is
		; greyed and offers only the edit that sets the key.
		KeyMissing := LLM_ApiToken_Unusable(_LLM_MenuApiEntryGet(Entry, "Token", ""))
			|| !LocalServerAuthEntryTokenAllowed(ProviderId,
			_LLM_MenuApiEntryGet(Entry, "Token", ""), _LLM_MenuApiEntryGet(Entry, "BaseUrl", ""),
			LLM_LOCAL_API_SERVERS)
		Configured := _LLM_Menu_ResolveApiEntry(Entry)["model"]
		if KeyMissing {
			RowActions := Map("set_key", _LLM_Menu_PromptApiEntry.Bind(Id))
			_LLM_Menu_ApiPageRow(Rows, Models, Names[Index], Configured, ProviderId, RowActions,
				"{id:" . JsonStringLiteral("set_key") . ",text:" . JsonStringLiteral(t("menu.llm.api_edit_entry")) . "}",
				0, ",available:false,hint_key:" . JsonStringLiteral("model_browser.hint_api_no_key"))
			continue
		}
		Provider := LLM_API_PROVIDERS.Has(ProviderId) ? LLM_API_PROVIDERS[ProviderId] : Map()
		Extras := []
		for ExtraId in Provider.Get("ModelExtras", Map())
			Extras.Push(ExtraId)
		Plan := LLM_ApiListingPlan(Map("model", Configured, "default_model", Provider.Get("DefaultModel", ""),
			"extras", Extras, "format", Provider.Get("Format", "")),
			Listings is Map ? Listings.Get(Id, 0) : 0)
		Parts := LLM_ApiListingNameParts(Names[Index], Configured)
		for Item in Plan["models"] {
			Model := Item["model"]
			RowActions := Map(), ActionsJson := ""
			if (Id == ActiveId && Model == Configured) {
				for Pair in [["test", t("menu.llm.api_test_entry"), (*) => _LLM_Menu_TestActiveApiEntry()],
						["edit", t("menu.llm.api_edit_entry"), (*) => _LLM_Menu_PromptApiEntry(ActiveId)],
						["remove", t("menu.llm.api_remove_entry"), (*) => _LLM_Menu_RemoveActiveApiEntry()]] {
					RowActions[Pair[1]] := _LLM_Menu_ApiActiveEntryAction.Bind(ActiveId, Pair[3])
					ActionsJson .= (ActionsJson == "" ? "" : ",") . "{id:" . JsonStringLiteral(Pair[1]) . ",text:" . JsonStringLiteral(Pair[2]) . "}"
				}
			}
			Select := Model == Configured ? _LLM_Menu_ApiPageSelectAction(Entry) : _LLM_Menu_ApiPageModelAction(Id, Model)
			Args := [Parts[1] . "/" . Model . Parts[2], Model, ProviderId, RowActions, ActionsJson, Select, ""]
			if (Model == Configured)
				_LLM_Menu_ApiPageRow(Rows, Models, Args*)
			else
				Later.Push(Args)
		}
		if (Plan["typed_hint"] != "") {
			; Not a model: the place to type one the provider serves, with the
			; reason its list is missing. Named by the provider (and the entry's
			; host), it cannot collide with a "<provider>/<model>" row.
			Later.Push([Parts[1] . Parts[2], Configured, ProviderId,
				Map("other_model", _LLM_Menu_PromptApiPageModel.Bind(Id, Configured)),
				"{id:" . JsonStringLiteral("other_model") . ",text:" . JsonStringLiteral(t("model_browser.api_other_model")) . "}",
				0, ",available:false,typed:true,hint_key:" . JsonStringLiteral(Plan["typed_hint"])])
		}
	}
	for Args in Later
		_LLM_Menu_ApiPageRow(Rows, Models, Args*)
}

; Registers one API row of the page and its JSON. Two entries of one provider
; can share a known model or the typed-id row: the first entry keeps that name.
_LLM_Menu_ApiPageRow(Rows, Models, Name, Model, ProviderId, RowActions, ActionsJson, Select, ExtraJson) {
	if Rows.Has("api`n" . Name)
		return false
	Row := Map("backend", "api", "name", Name, "installed", true, "row_actions", RowActions)
	if HasMethod(Select, "Call")
		Row["select"] := Select
	Row["json"] := "{backend:" . JsonStringLiteral("api") . ",name:" . JsonStringLiteral(Name)
		. ",runtime_name:" . JsonStringLiteral(Model) . ",provider:" . JsonStringLiteral(ProviderId)
		. ExtraJson . ",installed:true,actions:[" . ActionsJson . "]}"
	Models.Push(Row["json"])
	Rows["api`n" . Name] := Row
}

/** A listed model other than the entry's own: the entry takes it, then the API backend. */
_LLM_Menu_ApiPageModelAction(EntryId, Model) {
	return (*) => _LLM_Menu_SetApiEntryModel(EntryId, Model)
}

/**
 * Asks for a model id the provider serves but did not list, then makes it the
 * entry's model.
 * @returns {Boolean|Integer} The selection's result, false when cancelled or refused.
 */
_LLM_Menu_PromptApiPageModel(EntryId, Configured, InputFn := Ui_InputBox) {
	ib := InputFn.Call(t("menu.llm.api_prompt_model"), t("menu.llm.api_window_title"), "w420 h130", Configured)
	if !IsObject(ib) || ib.Result != "OK"
		return false
	return _LLM_Menu_SetApiEntryModel(EntryId, Trim(ib.Value))
}

/**
 * Makes one model the entry's own and the entry the active one, in one
 * private-entries transaction, then selects the API backend.
 * @param {String} EntryId The entry.
 * @param {String} Model A model id LLM_ApiListingValidId admits.
 * @returns {Boolean|Integer} 1 or true when committed, false when refused.
 */
_LLM_Menu_SetApiEntryModel(EntryId, Model) {
	global _LLM_Menu
	if !LLM_ApiListingValidId(Model) {
		try LoggerWarn("LLM", "Refused an API model id from the selector page: it is not a model id.")
		return false
	}
	Owner := LLM_Menu_ApiPrivateSourceOwner(Map())
	Receipt := Owner.Capture()
	if !(Receipt is LLM_Menu_ApiPrivateSourceReceipt)
		return ConfigReportPersistenceFailure("the LLM API-entry model", 0,
			"the originating private configuration is unavailable")
	Committed := LLM_Menu_CommitApiEntriesMutation("the LLM API-entry model",
		(Candidate) => _LLM_Menu_SetApiEntryModelCandidate(Candidate, EntryId, Model),
		_LLM_Menu_ApplyApiEntriesCommitted, Owner.Port, 0, 0, 0, 0, 0, 0, 0, Receipt, Owner, (*) => true)
	if !((Committed is Integer) && Committed == 1)
		return false
	try LoggerInfo("LLM", "API entry '{1}' model set from the selector page: {2}.", EntryId, Model)
	if (_LLM_Menu.Get("backend", "") != "api")
		return LLM_Menu_SetBackend("api")
	return true
}

_LLM_Menu_SetApiEntryModelCandidate(Candidate, EntryId, Model) {
	if !_LLM_Menu_SelectApiEntryCandidate(Candidate, EntryId)
		return false
	for Index, Entry in Candidate["api_entries"] {
		if _LLM_MenuApiEntryGet(Entry, "Id", "") !== EntryId
			continue
		if !(Entry is Map)
			return false
		Copy := LLM_Menu_DeepClone(Entry)
		Copy["Model"] := Model
		if !_LLM_Menu_ApiEntryFieldsAreSafe(Copy)
			return false
		Candidate["api_entries"][Index] := Copy
		return true
	}
	return false
}

/**
 * Runs an active-entry action only while that entry is still the active one:
 * a page drawn before a switch or removal cannot act on its successor.
 * @returns {Boolean|Integer} The action's result, false when refused.
 */
_LLM_Menu_ApiActiveEntryAction(EntryId, Action, *) {
	global _LLM_Menu
	if (_LLM_Menu.Get("api_entry_id", "") !== EntryId) {
		try LoggerWarn("LLM", "Refused an action on API entry '{1}': it is no longer active.", EntryId)
		return false
	}
	return Action.Call()
}

/** The API entry selection, after the API backend when another one is active. */
_LLM_Menu_ApiPageSelectAction(Entry) {
	return (*) => _LLM_Menu_ApiPageSelect(Entry)
}

_LLM_Menu_ApiPageSelect(Entry) {
	global _LLM_Menu
	if !_LLM_Menu_SelectApiEntry(Entry)
		return false
	if (_LLM_Menu.Get("backend", "") != "api")
		return LLM_Menu_SetBackend("api")
	return true
}
