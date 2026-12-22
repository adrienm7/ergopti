--- hotstrings/engine/dynamic/personal_info.lua

--- ==============================================================================
--- MODULE: Personal Info Tracker
--- DESCRIPTION:
--- Monitors typed characters and expands  @<letters><trigger>  into
--- tab-separated personal-information values.
---
--- FEATURES & RATIONALE:
--- 1. Single Tap Integration: Registers an interceptor directly inside keymap's keyDown tap.
--- 2. Conflict Avoidance: Runs BEFORE backspace, escape, and hotstring matching.
--- ==============================================================================

local M = {}

local hs       = hs
local Logger   = require("core.logger.engine.logger")
local SyntheticInput = require("platform.input.synthetic_input")
local Terminators = require("layouts.engine.layers.terminators")
local LOG      = "personal_info"

-- Safely require the UI editor module to prevent crashes
local ok_editor, ui_editor = pcall(require, "hotstrings.ui.personal_info_editor")
if not ok_editor then ui_editor = nil end

local ok_kl, keystats = pcall(require, "metrics.engine")
if not ok_kl then keystats = nil end
local FileSystem = require("core.fs.adapters.file_system")
local BasicString = require("core.text.engine.toml_codec.basic_string")
local TomlCodec = require("core.text.engine.toml_codec.codec")
local UnicodeCase = require("core.text.engine.unicode_case")
local NamedTags   = require("hotstrings.engine.personal_info.tags")
local LanguageFilter = require("hotstrings.engine.expander.language_filter")

-- The dynamic family section the @-tags belong to: their expansion delay is the
-- dynamic category's, as on Linux and Windows (maintainer decision HCD-4,
-- 2026-11-21). The shared name the Linux manager reads too.
local PERSONAL_SECTION = NamedTags.SECTION

-- The shared personal-info field classification, used ONLY by the preview
-- provider below. Optional-require rather than a hard dependency so a driver
-- shipped without the shared tree still expands correctly — the provider then
-- withholds instead, which is the safe direction.
local ok_fields, personal_info_fields = pcall(require, "hotstrings.engine.catalogue.personal_info_fields")
if not ok_fields then personal_info_fields = nil end





-- ====================================
-- ====================================
-- ======= 1/ Constants & State =======
-- ====================================
-- ====================================

local STATE_IDLE       = "idle"
local STATE_COLLECTING = "collecting"

local _enabled   = false
local _replacing = false
local _state     = STATE_IDLE
local _combo     = ""
local _action_revision = {}

local _trigger         = "★"
local _info            = {}
local _letters         = {}
local _base_dir        = ""
local _info_toml_path  = ""
local _source_snapshot = nil

local _keymap    = nil
local _refresh_personal_data = nil
local _active_start_token = nil
local _starting_token = nil
local ManifestReader = require("menu.engine.manifest_reader")
local TableUtil = require("core.text.engine.table_util")
local ConfigKeys = require("settings.engine.keys")

-- The magic key as declared in the shared feature manifest. Named once here so
-- the three sites below cannot drift apart from each other or from the manifest.
local DEFAULT_TRIGGER = ManifestReader.default_for(ConfigKeys.KEY.HOTSTRINGS_TRIGGER_CHAR)

-- Same-directory staging keeps the final rename atomic on macOS
local SAVE_TEMP_SUFFIX = ".ergopti-save.tmp"

-- Width of the placeholder a preview part falls back to when the shared field
-- classification cannot be reached. Fixed rather than the value's own length:
-- how long a secret is, is itself a hint about which one it is.
local UNCLASSIFIED_PREVIEW_BULLETS = 8

--- Registers one append-only keymap callback as part of a prospective start.
--- @param label string Stable diagnostic label.
--- @param registrar function Keymap registration function.
--- @param callback function Token-gated callback to publish.
--- @return boolean committed
local function register_start_callback(label, registrar, callback)
	if type(registrar) ~= "function" then
		Logger.error(LOG, "Personal-info start requires keymap.%s.", label)
		return false
	end
	local ok, result = xpcall(function() return registrar(callback) end, debug.traceback)
	if ok and result ~= false then return true end
	Logger.error(LOG, "Personal-info %s failed (callback content withheld; terminal type: %s).",
		label, type(result))
	return false
end

--- Invalidates every callback published by an uncommitted start generation.
--- @param token table Prospective generation token.
--- @param reason string Failure context.
--- @return boolean false
local function rollback_start(token, reason)
	if _starting_token == token or _active_start_token == token then
		_starting_token = nil
		_active_start_token = nil
		_enabled = false
		_replacing = false
		_state = STATE_IDLE
		_combo = ""
		_keymap = nil
		_refresh_personal_data = nil
	end
	Logger.error(LOG, "Personal info tracker start rolled back after %s.", tostring(reason))
	return false
end

local SharedDefaults = require("hotstrings.engine.personal_info.defaults")

local DEFAULT_CONFIG = {
	-- Read from the shared manifest rather than restated: a second copy of the
	-- magic key is a second thing to change when the user picks another one.
	trigger_char = ManifestReader.default_for(ConfigKeys.KEY.HOTSTRINGS_TRIGGER_CHAR),
	info = SharedDefaults.info,
	letters = SharedDefaults.letters,
}

--- Returns the deterministic key order for one immutable schema map.
--- @param schema table Canonical field map.
--- @return string[] keys Sorted schema keys.
local function sorted_schema_keys(schema)
	return TableUtil.sorted_keys(schema)
end

local INFO_FIELD_KEYS = sorted_schema_keys(DEFAULT_CONFIG.info)
local LETTER_KEYS = sorted_schema_keys(DEFAULT_CONFIG.letters)

--- Validates one complete editor update against the immutable info schema.
--- Diagnostics deliberately omit rejected keys and values because either can
--- contain personal data supplied by an untrusted bridge message.
--- @param update table Candidate partial update.
--- @return boolean valid Whether every member is a known string field.
local function validate_info_update(update)
	for key, value in pairs(update) do
		if type(key) ~= "string"
			or DEFAULT_CONFIG.info[key] == nil
			or type(value) ~= "string"
		then
			Logger.error(LOG, "Personal-info save rejected an unknown or non-string field.")
			return false
		end
	end
	return true
end

--- Copies one flat configuration map so runtime edits can never mutate the
--- module-level defaults retained across stop/start cycles.
--- @param source table
--- @return table copy
local function copy_config_map(source)
	return TableUtil.shallow_copy(source or {})
end

--- Returns a fresh default configuration with no mutable table shared with
--- DEFAULT_CONFIG. Personal data saved during one session must never become the
--- fallback for a later missing or partially populated file.
--- @return table config
local function fresh_default_config()
	return {
		trigger_char = DEFAULT_CONFIG.trigger_char,
		info = copy_config_map(DEFAULT_CONFIG.info),
		letters = copy_config_map(DEFAULT_CONFIG.letters),
	}
end





-- ===========================================
-- ===========================================
-- ======= 2/ Configuration Management =======
-- ===========================================
-- ===========================================

--- Accepts one cased Unicode scalar, without normalizing the user's alias.
--- @param value any Candidate alias.
--- @return boolean accepted
local function is_alias(value)
	if type(value) ~= "string" then return false end
	local okay, length = pcall(utf8.len, value)
	return okay and length == 1 and UnicodeCase.upper(value) ~= UnicodeCase.lower(value)
end

--- Validates a decoded section before filling genuinely absent schema fields.
--- The `info` section is closed; `letters` is an open map of cased scalar aliases.
--- @param document table Decoded TOML document.
--- @param section string Section name (without brackets).
--- @return table|nil values Validated values, or nil for invalid declared data.
local function parse_toml_section(document, section)
	local declared = document[section]
	if declared == nil then declared = {} end
	if type(declared) ~= "table" then return nil end
	for key in pairs(declared) do
		if type(key) ~= "string" then return nil end
		-- An alias outside the collector alphabet could never be typed; refuse it
		-- explicitly rather than dropping it and erasing it on the next save.
		if section == "letters" and not is_alias(key) then return nil end
	end
	local result = {}
	for key, default in pairs(DEFAULT_CONFIG[section]) do
		local value = declared[key]
		if value ~= nil and type(value) ~= "string" then return nil end
		result[key] = value == nil and default or value
	end
	if section == "letters" then
		for key, value in pairs(declared) do
			if type(value) ~= "string" then return nil end
			result[key] = value
		end
	end
	return result
end

--- Escapes a string for a TOML double-quoted value.
--- @param s string
--- @return string
local function escape_toml(s)
	return BasicString.escape_body(s)
end

--- Builds an isolated candidate without publishing partial edits to live consumers.
--- @param new_info table Updated personal-information fields.
--- @return table candidate Complete candidate table.
local function build_info_candidate(new_info)
	local candidate = {}
	for _, key in ipairs(INFO_FIELD_KEYS) do candidate[key] = _info[key] end
	for key, value in pairs(new_info) do candidate[key] = value end
	return candidate
end

--- Serializes one complete personal-information candidate.
--- @param candidate table Complete personal-information table.
--- @return string|nil content TOML payload, or nil for an invalid candidate.
local function serialize_config(candidate)
	if type(candidate) ~= "table" then
		Logger.error(LOG, "Personal-info serializer requires a table candidate.")
		return nil
	end
	local lines = {
		"# personal_info.toml — Personal information",
		"# Auto-managed by the personal information editor.",
		"# Do not edit manually unless you know what you are doing.",
		"",
		"[info]",
	}
	for _, key in ipairs(INFO_FIELD_KEYS) do
		local value = candidate[key]
		if type(value) ~= "string" then
			Logger.error(LOG, "Personal-info serializer rejected a non-string schema field.")
			return nil
		end
		lines[#lines + 1] = key .. " = \"" .. escape_toml(value) .. "\""
	end
	lines[#lines + 1] = ""
	lines[#lines + 1] = "[letters]"
	-- Every alias, user-added ones included, not just the shipped defaults.
	local alias_keys = {}
	for key in pairs(_letters) do alias_keys[#alias_keys + 1] = key end
	for _, key in ipairs(LETTER_KEYS) do
		if _letters[key] == nil then alias_keys[#alias_keys + 1] = key end
	end
	table.sort(alias_keys)
	for _, key in ipairs(alias_keys) do
		local value = _letters[key]
		if not is_alias(key) or type(value) ~= "string" then
			Logger.error(LOG, "Personal-info serializer rejected a non-string letter mapping.")
			return nil
		end
		local encoded_key = key:match("^[A-Za-z]$") and key or '"' .. escape_toml(key) .. '"'
		lines[#lines + 1] = encoded_key .. " = \"" .. escape_toml(value) .. "\""
	end
	lines[#lines + 1] = ""
	return table.concat(lines, "\n")
end

--- Revokes any visible or prospective preview before its source data changes.
--- @return boolean committed True only when mutation may proceed safely.
local function invalidate_preview_before_save()
	-- The nil case is bootstrap-only: start() materialises a missing file before
	-- registering this module's preview provider, so no visible promise exists.
	if not _keymap then return true end
	if type(_keymap.invalidate_hotstring_preview) ~= "function" then
		Logger.error(LOG, "Personal-info save refused because the keymap preview fence is unavailable.")
		return false
	end
	local ok, committed = xpcall(_keymap.invalidate_hotstring_preview, debug.traceback)
	if not ok or committed ~= true then
		Logger.error(LOG, "Personal-info save refused because preview revocation did not commit "
			.. "(failure content withheld).")
		return false
	end
	return true
end

--- Removes an unpublished staging file and reports cleanup failure.
--- @param staged_path string Staging file path.
local function remove_staged_file(staged_path)
	local ok, removed, remove_err = pcall(os.remove, staged_path)
	if not ok or removed ~= true then
		Logger.warn(LOG, "Could not remove the unpublished personal-info staging file "
			.. "(failure content withheld).")
	end
end

--- Writes and flushes a complete payload to its staging file.
--- @param staged_path string Same-directory staging file path.
--- @param content string Complete TOML payload.
--- @return boolean committed True after write, flush, and close succeed.
local function write_staged_config(staged_path, content)
	local open_ok, file_or_err, open_err = pcall(io.open, staged_path, "wb")
	if not open_ok or not file_or_err then
		Logger.error(LOG, "Cannot open the personal-info staging file (failure content withheld).")
		return false
	end
	local file = file_or_err
	local write_ok, write_committed, write_err = xpcall(function()
		local written, err = file:write(content)
		if not written then return false, err end
		local flushed, flush_err = file:flush()
		if flushed ~= true then return false, flush_err end
		return true
	end, debug.traceback)
	local close_ok, close_committed, close_err = pcall(file.close, file)
	if not write_ok or write_committed ~= true or not close_ok or close_committed ~= true then
		Logger.error(LOG, "Personal-info staging write did not commit (failure content withheld).")
		remove_staged_file(staged_path)
		return false
	end
	return true
end

--- Reads personal_info.toml and returns a config table compatible with DEFAULT_CONFIG.
--- @param toml_path string Absolute path to personal_info.toml.
--- @return table|nil config The loaded/default configuration, or nil on read failure.
--- @return boolean was_missing True if the file did not exist on disk and defaults were used.
--- @return table|nil source_snapshot Exact classified bytes used to build the config.
local function load_config(toml_path)
	Logger.debug(LOG, "Loading personal info from '%s'…", toml_path)
	local content, read_status = FileSystem.read_with_status(toml_path)
	if read_status ~= "ok" then
		if read_status == "absent" then
			Logger.info(LOG, "personal_info.toml not found — using default values.")
			return fresh_default_config(), true, { status = "absent" }
		end
		Logger.error(LOG, "personal_info.toml could not be read; startup refused "
			.. "(failure content withheld).")
		return nil, false
	end

	local document = TomlCodec.decode(content)
	if type(document) ~= "table" then
		Logger.error(LOG, "Personal-info configuration contains invalid TOML; load refused (content withheld).")
		return nil, false
	end
	local info = parse_toml_section(document, "info")
	local letters = parse_toml_section(document, "letters")
	if not info or not letters then
		Logger.error(LOG, "Personal-info configuration contains invalid section or field types; load refused (content withheld).")
		return nil, false
	end

	Logger.info(LOG, "Personal info configuration loaded successfully.")
	return {
		trigger_char = DEFAULT_CONFIG.trigger_char,
		info         = info,
		letters      = letters,
	}, false, { status = "ok", content = content }
end

--- Replaces a published table without invalidating references held by consumers.
--- @param target table Published table.
--- @param source table Validated replacement.
local function replace_table_contents(target, source)
	for key in pairs(target) do target[key] = nil end
	for key, value in pairs(source) do target[key] = value end
end

--- Adopts a valid external winner only when it demonstrably differs from the
--- snapshot that the rejected save attempted to replace. Ordinary I/O failures
--- against unchanged bytes keep the current runtime state, preserving rollback.
--- @param expected_source table Snapshot used by the rejected publication.
--- @return boolean adopted True only after registry and live state commit.
local function adopt_changed_config(expected_source)
	local config, was_missing, current_source = load_config(_info_toml_path)
	if type(config) ~= "table" or was_missing or type(current_source) ~= "table"
		or current_source.status ~= "ok"
	then
		return false
	end
	if type(expected_source) == "table"
		and expected_source.status == current_source.status
		and expected_source.content == current_source.content
	then
		return false
	end
	if type(config.info) ~= "table" or type(config.letters) ~= "table" then return false end
	local adopted = _refresh_personal_data(config.info, function()
		replace_table_contents(_info, config.info)
		replace_table_contents(_letters, config.letters)
		_source_snapshot = current_source
		return true
	end)
	if adopted ~= true then
		Logger.error(LOG, "Personal-info external winner could not refresh live prefix mappings.")
		return false
	end
	Logger.warn(LOG, "Personal-info save rejected a stale candidate and adopted the external winner.")
	return true
end

--- Persists updated info fields through a preview-fenced atomic transaction.
--- @param new_info table The updated fields to save.
--- @return boolean committed True only after disk and live memory commit.
function M.save_info(new_info)
	_action_revision = {}
	if type(new_info) ~= "table" then
		Logger.error(LOG, "save_info(): expected a table, got %s — save refused.", type(new_info))
		return false
	end
	if not validate_info_update(new_info) then return false end
	if type(_info_toml_path) ~= "string" or _info_toml_path == "" then
		Logger.error(LOG, "save_info() called before the personal-info path was initialized.")
		return false
	end
	if type(_refresh_personal_data) ~= "function" then
		Logger.error(LOG, "Personal-info save refused because its registry refresher is unavailable.")
		return false
	end
	Logger.debug(LOG, "Saving personal info to '%s'…", _info_toml_path)

	local candidate = build_info_candidate(new_info)
	local content = serialize_config(candidate)
	if type(content) ~= "string" then return false end
	if not invalidate_preview_before_save() then return false end

	if type(_source_snapshot) ~= "table" then
		Logger.error(LOG, "Personal-info save refused because its source snapshot is unavailable.")
		return false
	end
	local expected_source = _source_snapshot
	local committed = _refresh_personal_data(candidate, function()
		if FileSystem.write_if_unchanged(_info_toml_path, content, expected_source) ~= true then
			return false
		end
		-- Preserve the shared table identity held by dependent engines. This is the
		-- final fallible transaction callback: no registry operation follows it.
		replace_table_contents(_info, candidate)
		_source_snapshot = { status = "ok", content = content }
		return true
	end)
	if committed ~= true then
		Logger.error(LOG, "Personal-info registry and atomic publication did not commit.")
		adopt_changed_config(expected_source)
		return false
	end

	Logger.info(LOG, "Personal info configuration saved successfully.")
	return true
end





-- ====================================
-- ====================================
-- ======= 3/ Engine Operations =======
-- ====================================
-- ====================================

--- Resolves accumulated letters into actual mapped strings.
---
--- Returns the field NAMES alongside the values, in the same order. The values
--- alone are what gets typed, but the preview has to ask the shared declaration
--- how much of each one may appear on screen — and only the letter that produced
--- a part knows which personal_info.toml field it is. Losing that here is what
--- would put an IBAN on screen in full.
--- ALL OR NOTHING. A letter that aliases nothing, or that aliases a field the
--- user left blank, declines the WHOLE combo rather than being skipped.
---
--- This used to skip. The failure it caused is silent and personal: typing "@npz"
--- with a stray "z" expanded as "@np", so the values landed one form field short
--- of where the user was aiming and every later box held the wrong thing — a
--- surname in the address line, and no error anywhere. Nothing happening is
--- merely visibly wrong, which the user corrects in a second.
---
--- Aligned deliberately with Linux (`manager.resolve_combo`) and Windows
--- (`HSE_TryPersonalInfoCombo`), which both refuse. Three drivers answering the
--- same question differently is the divergence the shared corpus exists to end,
--- and this one changes what gets TYPED, not only what is shown.
--- @param combo string Sequence of typed letters.
--- @return table values List of strings resolved from the letters; empty when
---   any letter of the combo cannot be resolved.
--- @return table fields Matching personal_info.toml field names, same indices.
local function resolve_combo(combo)
	local parts  = {}
	local fields = {}
	if type(combo) ~= "string" then return parts, fields end

	local okay, length = pcall(utf8.len, combo)
	if not okay or not length then return parts, fields end
	-- A named tag types its one field, never its letters' aliases (HCD-3).
	local named = NamedTags.field(combo)
	if named then
		local value = _info[named]
		if type(value) ~= "string" or value == "" then return parts, fields end
		return { value }, { named }
	end
	for _, codepoint in utf8.codes(combo) do
		local letter = utf8.char(codepoint)
		if not is_alias(letter) then return {}, {} end
		local lower = UnicodeCase.lower(letter)
		local upper = UnicodeCase.upper(letter)
		local key
		for alias, field in pairs(_letters) do
			-- Never merge conflicting case twins or multi-scalar case expansions.
			if alias == letter or (is_alias(lower) and UnicodeCase.lower(alias) == lower)
				or (is_alias(upper) and UnicodeCase.upper(alias) == upper) then
				if key and key ~= field then return {}, {} end
				key = field
			end
		end
		local value  = key and _info[key] or nil
		if type(value) ~= "string" or value == "" then return {}, {} end
		-- The letter's typed case sets its field's case (HCD-5): « @Np » types
		-- « NOM Prénom ».
		table.insert(parts, NamedTags.cased_value(letter, value))
		table.insert(fields, key)
	end
	return parts, fields
end

--- What the preview bubble may show for one resolved part.
---
--- DISPLAY ONLY: do_expand() calls resolve_combo() and injects the values it
--- returns, never this. A mask that reached the injector would type bullets into
--- whatever form the user was filling in.
--- @param value string The resolved value.
--- @param field string|nil The personal_info.toml field it came from.
--- @return string
local function masked_for_preview(value, field)
	if type(value) ~= "string" then return value end
	if not personal_info_fields or type(personal_info_fields.for_preview) ~= "function" then
		-- Fail closed. Every value this provider resolves comes straight out of
		-- personal_info.toml, so an unreachable classifier is precisely the case
		-- where showing the value is the wrong guess.
		Logger.error(LOG, "Field classification unavailable — withholding a personal-info preview.")
		return ("•"):rep(UNCLASSIFIED_PREVIEW_BULLETS)
	end
	return personal_info_fields.for_preview(value, field)
end

--- Performs the actual injection of the requested data.
--- @param combo string Sequence of typed letters corresponding to the data.
--- @return boolean injected True only when the keymap accepted the transaction.
local function do_expand(combo)
	Logger.debug(LOG, "Injecting personal data…")
	local n_back = 1 + utf8.len(combo)
	local parts  = resolve_combo(combo)
	_replacing = true
	-- Two strings serve the historical emitter return contract; neither identifies
	-- an OS event. Immutable transaction tags now provide that provenance.
	-- `emitted` describes the character-producing key sequence: field values plus
	-- each inter-field Tab. It remains compatibility metadata for callers that
	-- inspect physical_echo.
	-- `echoed` is the LOGICAL text: values only, no tab. A Tab moves focus to the
	-- next field, it inserts nothing on screen, so this is what CoreState.buffer
	-- and the keystats's logical record must hold.
	local emitted = table.concat(parts, "\t")
	local echoed  = table.concat(parts, "")

	local ok, err = pcall(function()
		if _keymap and type(_keymap.inject_dynamic) == "function" then
			local injected = _keymap.inject_dynamic(n_back, echoed, function()
				local c = 0
				local ok_tu, text_utils = pcall(require, "core.text.engine.utils")
				for i, value in ipairs(parts) do
					assert(SyntheticInput.emit_key_strokes(value),
						"personal-info field could not be dispatched")
					if ok_tu and type(text_utils.utf8_len) == "function" then
						c = c + text_utils.utf8_len(value)
					else
						c = c + #value
					end
					if i < #parts then
						assert(SyntheticInput.emit_key_stroke({}, "tab", 0),
							"personal-info Tab could not be dispatched")
						c = c + 1
					end
				end
				-- Historical (count, physical_echo, logical_text) contract.
				-- physical_echo describes field keydowns and inter-field Tabs for
				-- compatibility only; immutable tags on the emitted events provide
				-- exact ownership and prevent them from being classified as human.
				-- logical_text stays tab-free so the buffer and logical telemetry hold
				-- only text inserted into fields, not focus-navigation keys.
				return c, emitted, echoed
			-- is_private = true: every value this module emits comes from
			-- personal_info.toml, which rules_engine already treats as PII in its
			-- entirety when it registers the same data as mappings. The two paths
			-- must agree — an @-tag expansion of the SSN is exactly as secret as
			-- the prefix-triggered one, and only this argument tells the keystats
			-- to redact what it persists.
			end, "personal", true)
			assert(injected == true,
				"keymap rejected the personal-info replacement transaction")
		else
			-- The fallback still needs one keymap-owned replacement transaction.
			-- Independent implicit actions would expose its tabs/deletes as user input.
			if not _keymap or type(_keymap.arm_synthetic) ~= "function"
					or type(_keymap.with_synthetic_transaction) ~= "function"
					or type(_keymap.finish_synthetic) ~= "function"
					or type(_keymap.cancel_synthetic) ~= "function" then
				error("personal-info fallback requires the keymap synthetic-transaction API", 0)
			end
			local transaction = _keymap.arm_synthetic(n_back, "")
			if type(_keymap.suppress_rescan) == "function" then _keymap.suppress_rescan() end
			if keystats and type(keystats.notify_synthetic) == "function" then
				-- Same privacy contract as the primary path: this branch reaches
				-- the identical sink and must carry the identical flag.
				pcall(keystats.notify_synthetic, emitted, "hotstring", n_back, "personal", nil, true)
			end
			local ok_emit, emit_err = pcall(_keymap.with_synthetic_transaction, transaction, function()
				for _ = 1, n_back do
					assert(SyntheticInput.emit_key_stroke({}, "delete", 0),
						"personal-info fallback Backspace could not be dispatched")
				end
				for i, value in ipairs(parts) do
					assert(SyntheticInput.emit_key_strokes(value),
						"personal-info fallback field could not be dispatched")
					if i < #parts then
						assert(SyntheticInput.emit_key_stroke({}, "tab", 0),
							"personal-info fallback Tab could not be dispatched")
					end
				end
			end)
			-- Failed multi-field construction may already own deletes, field text and
			-- Tabs. Cancel that whole prefix; sealing it while passing the physical
			-- trigger through would produce a private, partial replacement.
			local close = ok_emit and _keymap.finish_synthetic or _keymap.cancel_synthetic
			local ok_close, close_err = pcall(close, transaction)
			if not ok_close then
				error(string.format("personal-info fallback transaction close failed: %s (emission: %s)",
					tostring(close_err), ok_emit and "ok" or tostring(emit_err)), 0)
			end
			if not ok_emit then error(emit_err, 0) end
		end
	end)

	if not ok then
		Logger.error(LOG, "Personal data injection failed: %s.", tostring(err))
	end

	-- Tagged synthetic events are filtered before interceptors, so ownership can
	-- end with the transaction. A delay here would only hide real physical input.
	_replacing = false
	if ok then
		if keystats and type(keystats.log_private_hotstring) == "function" then
			pcall(keystats.log_private_hotstring, "@" .. combo .. _trigger, echoed)
		end
		Logger.info(LOG, "Personal data injection completed.")
	end
	return ok
end

--- Returns whether the static registry owns a complete personal-info trigger.
--- Both the interceptor and preview provider use this exact gate so a static
--- `@x<magic>` collision cannot be declined by one and advertised by the other.
--- @param full_trigger string Complete `@` combo including the magic key.
--- @return boolean
local function static_claims_full_trigger(full_trigger)
	if not _keymap or type(_keymap.classify_trigger) ~= "function" then return false end
	return (_keymap.classify_trigger(full_trigger)) == true
end





-- =========================================
-- =========================================
-- ======= 4/ Key Interceptor Engine =======
-- =========================================
-- =========================================

--- Intercepts keystrokes to detect prefix + trigger combinations for dynamic resolution.
--- @param event userdata The Hammerspoon hs.eventtap.event object.
--- @param _km_buffer string The current typing buffer maintained by the keymap module.
--- @return string|nil Returns "consume" to swallow the event, or "suppress" to block hotstrings.
--- @param event userdata The keyDown event.
--- @param _km_buffer string The keymap buffer (unused here).
--- @param ctx table|nil Fields the keymap tap already read from the event
---        (keyCode, flags, chars). Re-fetching them is an ObjC accessor call
---        per interceptor per keystroke; the fallback keeps this working if the
---        contract is ever invoked without a context.
local function interceptor(event, _km_buffer, ctx)
	if not _enabled then return nil end
	if _replacing then return nil end
	-- « Applications sans hotstrings »: no @-tag there. Personal-only ones keep them.
	if not LanguageFilter.runs(true) then
		_state = STATE_IDLE
		_combo = ""
		return nil
	end

	local flags = (ctx and ctx.flags) or event:getFlags()
	
	-- Reset state on command or control modifiers
	if flags.cmd or flags.ctrl then
		_state = STATE_IDLE
		_combo = ""
		return nil
	end

	local kc = event:getKeyCode()

	-- Reset state on escape, return, or navigation keys
	if kc == 53 or kc == 36 or kc == 76 or (kc >= 123 and kc <= 126) then
		_state = STATE_IDLE
		_combo = ""
		return nil
	end

	-- Handle backspace during collection
	if kc == 51 then
		if _state == STATE_COLLECTING then
			-- Alt+Backspace deletes an entire word on macOS, so trimming one char
			-- from _combo would leave it out of sync with the actual screen content.
			-- Reset to IDLE so the next @-trigger starts a clean collection.
			if flags.alt then
				_state = STATE_IDLE
				_combo = ""
			elseif #_combo > 0 then
				_combo = _combo:sub(1, utf8.offset(_combo, -1) - 1)
			else
				_state = STATE_IDLE
			end
		end
		return nil
	end

	local char = (ctx and ctx.chars) or event:getCharacters(false) or ""
	if char == "" then return nil end

	if _state == STATE_IDLE then
		if char == "@" then
			local revision, token, owner = _action_revision, _active_start_token, _keymap
			local full_trigger = (_km_buffer or "") .. "@"
			if _keymap then
				-- Single-pass and memoised: classify_trigger returns all three flags
				-- from one walk of the corpus, and its answer is cached until the
				-- corpus changes.
				--
				-- There is no fallback. The else branch here used to run
				-- has_exact_trigger, has_trigger_prefix and has_trigger_suffix as three
				-- separate, uncached full scans — and it was unreachable in production,
				-- because keymap always exports classify_trigger. Its only real effect
				-- would have been to hide a partial keymap injection behind a slower
				-- path with different caching, which is the hardcoded behavioural
				-- fallback convention 5.4 forbids.
				local exact, pref, suff = false, false, false
				if type(_keymap.classify_trigger) == "function" then
					exact, pref, suff = _keymap.classify_trigger(full_trigger)
				else
					-- Loud, not silent. Absent means the keymap module was injected
					-- partially, which is a wiring mistake and used to be absorbed by
					-- three slower scans that reported nothing. Collection still proceeds
					-- on the all-false answer, exactly as before, so the diagnostic is
					-- added without changing what the user sees.
					Logger.error(LOG, "keymap.classify_trigger is missing — cannot tell whether "
						.. "'%s' is already claimed by a static hotstring; proceeding as "
						.. "unclaimed.", full_trigger)
				end
				if exact or pref or suff then
					return nil
				end
			end
			if not _enabled or revision ~= _action_revision or token ~= _active_start_token or owner ~= _keymap then
				return nil
			end

			_state = STATE_COLLECTING
			_combo = ""
			return nil
		end
		return nil
	end

	if _state == STATE_COLLECTING then
		if Terminators.matches_magic_event(char, _trigger) then
			-- The keymap buffer is the authority on what is actually on screen.
			--
			-- This state machine is fed exclusively from keyDown, so it resets on
			-- modifiers, navigation, backspace and any non-letter — but a MOUSE
			-- CLICK produces no keyDown at all, and neither does a focus change.
			-- The pending combo therefore survived a caret move, and do_expand
			-- sizes its backspaces from #_combo alone: it would erase that many
			-- characters wherever the caret now sits and inject the PII there.
			-- Cross-checking against the buffer makes every unobserved caret move
			-- invalidate the combo by construction, and makes this engine's answer
			-- identical to the preview's, which already derives it from the buffer.
			local buffer = _km_buffer or ""
			if buffer:sub(-(#_combo + 1)) ~= "@" .. _combo then
				Logger.debug(LOG, "Pending @-combo no longer matches the buffer — discarding.")
				_state = STATE_IDLE
				_combo = ""
				return nil
			end
			if #_combo > 0 and #resolve_combo(_combo) > 0 then
				local combo = _combo
				
				local full_trigger = "@" .. combo .. _trigger
				local revision, token, owner = _action_revision, _active_start_token, _keymap
				-- Through the memoised classifier, like the @-entry check above.
				-- has_exact_trigger walks the whole mapping corpus and caches nothing,
				-- and this runs on the keystroke that completes a combo - so the same
				-- question was answered by a full scan here and from cache there.
				-- classify_trigger returns all three flags; only `exact` matters at this
				-- point, because a prefix or suffix match does not claim the trigger.
				local claimed = static_claims_full_trigger(full_trigger)
				if not _enabled or revision ~= _action_revision or token ~= _active_start_token or owner ~= _keymap then
					return nil
				end
				if claimed and full_trigger:sub(1, 1) == "@" then
					_state = STATE_IDLE
					_combo = ""
					return nil
				end
				
				_state = STATE_IDLE
				_combo = ""

				-- The magic key must follow the tag within the dynamic category's
				-- delay (HCD-4); an expired tag fires nothing and the key goes on.
				if not _keymap or type(_keymap.dynamic_rule_within_delay) ~= "function" then
					Logger.error(LOG, "keymap.dynamic_rule_within_delay is missing — @-tag refused.")
					return nil
				end
				if not _keymap.dynamic_rule_within_delay(PERSONAL_SECTION, ctx and ctx.elapsed) then
					Logger.debug(LOG, "@-tag expired before the magic key (content withheld).")
					return nil
				end

				if do_expand(combo) then return "consume" end
				return nil
			end
			
			_state = STATE_IDLE
			_combo = ""
			return nil
		end

		-- Preserve the typed scalar; resolution checks exact and case-equivalent aliases.
		if is_alias(char) then
			_combo = _combo .. char
			return nil
		end

		_state = STATE_IDLE
		_combo = ""
		return nil
	end

	return nil
end





-- =============================
-- =============================
-- ======= 5/ Public API =======
-- =============================
-- =============================

--- Retrieves the current personal info table.
--- @return table The info table.
function M.get_info()         return _info    end
--- The live [letters] alias map (shortcut letter -> info field name).
--- @return table
function M.get_letters()      return _letters end

--- Seeds the two lookup tables and resolves a combo. TESTS ONLY.
---
--- `resolve_combo` is a local, and the all-or-nothing rule it enforces decides
--- what gets TYPED into a user's form — so it needs a behavioural test rather
--- than a source-grep pinning its current spelling. Linux exposes `_reset` for
--- the same reason and the same audience.
--- @param info table The [info] table to resolve against.
--- @param letters table The [letters] alias map.
--- @param combo string The letters typed after "@".
--- @return table values, table fields
function M._resolve_combo_for_test(info, letters, combo)
	local prev_info, prev_letters = _info, _letters
	_info, _letters = info or {}, letters or {}
	local ok, values, fields = pcall(resolve_combo, combo)
	_info, _letters = prev_info, prev_letters
	if not ok then error(values, 0) end
	return values, fields
end

--- Retrieves the configured trigger character.
--- @return string The trigger character.
function M.get_trigger_char() return _trigger end

--- Updates the live trigger character used by the @-tag interceptor.
---
--- Without this the module had no way to learn about a magic key changed from
--- the menu: the sibling RulesEngine gained a setter, and dynamic_hotstrings
--- aliased its own proxy straight to that one engine, so the fix for the shared
--- defect reached exactly half of the pair. The @-tag engine went deaf while the
--- preview kept advertising the expansion.
--- @param char string The new trigger character.
function M.set_trigger_char(char)
	if type(char) ~= "string" or char == "" then
		Logger.error(LOG, "set_trigger_char(): expected a non-empty string, got %s — trigger unchanged.", type(char))
		return false
	end
	_action_revision = {}
	_trigger = char
	-- A pending combo was accumulated against the OLD trigger; keeping it would
	-- let the next keystroke fire a combo the user started under different rules.
	_state = STATE_IDLE
	_combo = ""
	Logger.debug(LOG, "Trigger char: %s.", char)
	return true
end

--- Opens the browser-based HTML form using the extracted UI module.
function M.open_editor()
	Logger.debug(LOG, "Opening personal info editor UI…")
	if ui_editor and type(ui_editor.open) == "function" then
		ui_editor.open(_info, M.save_info)
	else
		Logger.error(LOG, "The editor UI module is not available.")
	end
end

--- Initializes the module, wiring it into the keymap engine.
--- @param base_dir string Base configuration directory.
--- @param keymap_module table The active keymap module reference.
--- @param info_toml_path string|nil Absolute path to personal_info.toml (optional override).
--- @param refresh_personal_data function RulesEngine transaction boundary.
function M.start(base_dir, keymap_module, info_toml_path, refresh_personal_data)
	Logger.debug(LOG, "Starting personal info tracker…")
	if _active_start_token then
		if _keymap == keymap_module and _refresh_personal_data == refresh_personal_data then return true end
		Logger.error(LOG, "Personal info tracker already owns a different keymap.")
		return false
	end
	if _starting_token then
		Logger.error(LOG, "Personal info tracker start refused because another start is in progress.")
		return false
	end
	if type(refresh_personal_data) ~= "function" then
		Logger.error(LOG, "Personal info tracker requires a registry refresh transaction.")
		return false
	end

	local token = {}
	_starting_token = token
	_refresh_personal_data = refresh_personal_data
	if type(base_dir) == "string" then _base_dir = base_dir end

	-- Resolve the TOML path: explicit override > default relative to base_dir
	if type(info_toml_path) == "string" and info_toml_path ~= "" then
		_info_toml_path = info_toml_path
	else
		_info_toml_path = _base_dir .. "../hotstrings/personal_info.toml"
	end

	local config, was_missing, source_snapshot = load_config(_info_toml_path)
	if type(config) ~= "table" then
		Logger.warn(LOG, "Module disabled because configuration is missing or invalid.")
		return rollback_start(token, "configuration load")
	end

	_info    = type(config.info) == "table" and config.info or {}
	_letters = type(config.letters) == "table" and config.letters or {}
	_source_snapshot = source_snapshot

	-- Source the trigger from the real, user-configurable magic key, exactly as
	-- the sibling RulesEngine already does. personal_info.toml's trigger_char is
	-- only this module's own default and never reflects a magic key changed from
	-- the menu, so booting from it left the @-tag engine listening for a key the
	-- user had stopped typing — while the preview, which has no trigger of its
	-- own, kept promising the expansion.
	if type(keymap_module) == "table" and type(keymap_module.get_trigger_char) == "function" then
		_trigger = tostring(keymap_module.get_trigger_char() or config.trigger_char or DEFAULT_TRIGGER)
	else
		_trigger = tostring(config.trigger_char or DEFAULT_TRIGGER)
	end

	-- Materialise defaults to disk if the file did not exist, so the user can
	-- edit it directly and so renaming or deleting it triggers a fresh
	-- re-creation on the next launch (mirrors the AHK side's behaviour).
	if was_missing then
		Logger.info(LOG, "Writing default personal_info.toml at '%s'…", _info_toml_path)
		-- serialize_config receives the flat [info] map. Passing the surrounding
		-- runtime configuration would stringify its nested tables and publish an
		-- invalid first-launch schema (`info = "table: ..."`).
		local serialized = serialize_config(_info)
		if type(serialized) ~= "string" then
			return rollback_start(token, "default configuration serialization")
		end
		local _, create_status = FileSystem.create_if_absent(
			_info_toml_path,
			serialized
		)
		if create_status == "exists" then
			local concurrent, _, concurrent_snapshot = load_config(_info_toml_path)
			if type(concurrent) ~= "table" then
				return rollback_start(token, "concurrent default configuration load")
			end
			_info = concurrent.info
			_letters = concurrent.letters
			_source_snapshot = concurrent_snapshot
		elseif create_status ~= "created" then
			return rollback_start(token, "default configuration publication")
		else
			_source_snapshot = { status = "ok", content = serialized }
		end
	end

	_state     = STATE_IDLE
	_combo     = ""
	_replacing = false
	_enabled   = true
	
	_keymap = type(keymap_module) == "table" and keymap_module or nil
	local callback_keymap = _keymap

	-- Register the keystroke interceptor
	if _keymap and not register_start_callback("register_interceptor", _keymap.register_interceptor,
		function(...)
			if _active_start_token ~= token or _keymap ~= callback_keymap then return nil end
			return interceptor(...)
		end)
	then
		return rollback_start(token, "interceptor registration")
	end

	-- Register the preview provider for UI feedback
	if _keymap and not register_start_callback("register_preview_provider", _keymap.register_preview_provider,
		function(buf)
			if _active_start_token ~= token or _keymap ~= callback_keymap then return nil end
			if not _enabled or type(buf) ~= "string" then return nil end
			
			local match = buf:match("@([^@]+)$")
			if match then
				-- The interceptor owns collection entry. It may deliberately remain
				-- IDLE because a static mapping already claims this `@` sequence.
				if _state ~= STATE_COLLECTING or _combo ~= match then return nil end
				if static_claims_full_trigger("@" .. match .. _trigger) then return nil end
				local parts, fields = resolve_combo(match)
				if #parts > 0 then
					-- Masked part by part, not row by row: one @-combo can resolve to
					-- several fields at once (`@ip★` is an IBAN AND a first name), and
					-- they are not classified alike. Masking the joined string would
					-- have no field to ask about and would have to hide all of it.
					local shown = {}
					for index, value in ipairs(parts) do
						shown[index] = masked_for_preview(value, fields[index])
					end
					return table.concat(shown, " ⇥ ")
				end
			end
			return nil
		end)
	then
		return rollback_start(token, "preview-provider registration")
	end
	_active_start_token = token
	_starting_token = nil
	Logger.info(LOG, "Personal info tracker started successfully.")
	return true
end

--- Enables the engine tracking.
function M.enable()
	Logger.debug(LOG, "Enabling personal info tracking…")
	_action_revision = {}
	_enabled = true; _state = STATE_IDLE; _combo = ""
	Logger.info(LOG, "Personal info tracking enabled.")
	return true
end

--- Disables the engine tracking.
function M.disable()
	Logger.debug(LOG, "Disabling personal info tracking…")
	_action_revision = {}
	_enabled = false; _state = STATE_IDLE; _combo = ""
	Logger.info(LOG, "Personal info tracking disabled.")
	return true
end

--- Reads the desired personal-information expansion state.
--- @return boolean enabled
function M.is_enabled()
	return _enabled
end

--- Applies an explicit choice without changing the personal-information file.
--- @param enabled boolean Desired expansion state.
--- @return boolean committed
function M.set_enabled(enabled)
	if type(enabled) ~= "boolean" then return false end
	if enabled then return M.enable() end
	return M.disable()
end

--- Stops the engine tracking.
function M.stop()
	_active_start_token = nil
	_starting_token = nil
	M.disable()
	_keymap = nil
	_refresh_personal_data = nil
end

return M
