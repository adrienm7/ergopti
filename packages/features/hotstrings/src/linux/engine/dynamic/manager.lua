--- hotstrings/engine/dynamic/manager.lua

--- ==============================================================================
--- MODULE: Dynamic Hotstrings Manager (Linux)
--- DESCRIPTION:
--- Loads personal_info.toml, registers @-tag letter-shortcut rules and date
--- expansion rules in the shared dynamic_hotstrings engine, and provides an
--- on_char hook for the daemon to match and inject dynamic expansions.
---
--- FEATURES & RATIONALE:
--- 1. TOML-driven: reads personal_info.toml from ~/.config/<app folder>/ (or falls
---    back to shared defaults), parses [info] fields and [letters] mappings,
---    and registers one rule per letter shortcut (e.g. "@p" → first_name).
--- 2. Date rules: td → 2026_07_08, dt → 08/07/2026, date → long French.
--- 3. Shared engine: delegates all matching logic to the canonical
---    common/hotstrings/engine/dynamic/core.lua module — zero duplication.
--- 4. Trigger-agnostic: the caller supplies the trigger character (default
---    "★") so the engine matches regardless of which key the user configured.
--- 5. Injection: when a match fires, delegates to hotstrings.engine.injector
---    for ydotool-based text injection (same path as static hotstrings).
--- ==============================================================================

local M = {}
local TableUtil = require("core.text.engine.table_util")
local UnicodeCase = require("core.text.engine.unicode_case")
local NamedTags = require("hotstrings.engine.personal_info.tags")
local AppScope = require("hotstrings.engine.catalogue.app_scope")

local Logger = require("core.logger.engine.shim")
local ManifestReader = require("menu.engine.manifest_reader")
local Preferences = require("hotstrings.engine.matcher.preferences")
local UserCode = require("hotstrings.engine.dynamic.user_code")

-- Shared TOML decoder — this module owns no bespoke parser.
local TomlCodec = require("core.text.engine.toml_codec")
local TomlWriter = require("core.text.engine.toml_codec.writer")
local KEY = require("settings._generated.keys").KEY
local SystemCommands = require("core.process.engine.system_commands")

local LOG = "hotstrings.engine.dynamic.manager"

-- The category these rules belong to, as the menu and the delay cascade name it.
-- Passed to the shared engine's section guard, which takes (group, section).
local DYNAMIC_GROUP = "dynamichotstrings"

-- How many rules register_date_rules adds: td, dt and date. Named because the
-- rule total is also read back the other way — to work out how many @-tags there
-- are, which is everything that is not one of these three.
local DATE_RULE_COUNT = 3

--- The local day the date rules write, one reading for all its components.
--- @return table day
local function local_day() return os.date("*t") end

-- U+21E5 RIGHTWARDS ARROW TO BAR, between two fields of a multi-field preview
-- row. The expansion types a real Tab keystroke there (the values land in
-- consecutive form fields) and a literal tab is invisible in a bubble, so the
-- glyph stands in for it. macOS shows the same character in the same place
-- (personal_info.lua) and so does Windows (PI_PREVIEW_FIELD_SEPARATOR); a row
-- that read differently on two machines is not the same check.
local PREVIEW_FIELD_SEPARATOR = " \226\135\165 "

-- The category a personal-information preview row resolves its colour, delay and
-- "show the bubble" toggle through. These rows carry the user's own data, so they
-- wear the personal colour on all three drivers — core/ui/ui/tooltip/preview.lua keys its
-- PERSONAL_CATEGORY tint on exactly this string.
local PERSONAL_PREVIEW_GROUP = "personal"

-- The engine section every @-tag rule is registered under. Named because three
-- separate decisions read it — the per-family switch, the preview gate and the
-- privacy flag on a fired expansion — and a literal repeated at three sites is a
-- literal that can be corrected at two of them.
local PERSONAL_SECTION = NamedTags.SECTION


-- =========================================
-- =========================================
-- ======= 1/ State ========================
-- =========================================
-- =========================================

-- Active trigger character. Seeded from the shared manifest — the declaration
-- is the only place the default lives — and overridden by init() when the user
-- has chosen another one.
local _trigger_char = ManifestReader.default_for(KEY.HOTSTRINGS_TRIGGER_CHAR)
-- The canonical master leaf; its desired value is read at init() and refresh().
local MASTER_PATH = KEY.HOTSTRINGS_DYNAMIC_ENABLED
local _desired_enabled = ManifestReader.default_for(MASTER_PATH)
local _enabled      = false        -- builtin availability and desired master
local _rules_count  = 0            -- how many rules were registered
local _info         = {}           -- parsed [info] table
local _letters      = {}           -- parsed [letters] map
local _tag_fields   = {}           -- registered "@x" suffix -> field, one per typed case
local _info_path    = nil          -- active personal_info.toml owner
local _info_generation = 0
local _info_edits = setmetatable({}, { __mode = "k" })

local native_utf8 = rawget(_G, "utf8")
local utf8_lib = (type(native_utf8) == "table" and native_utf8.len
	and native_utf8.codes and native_utf8.char)
	and native_utf8 or require("core.lifecycle.engine.compat.utf8")

local function strict_codepoint_length(value)
	if type(value) ~= "string" then return nil end
	local ok, length = pcall(utf8_lib.len, value)
	if not ok or type(length) ~= "number" then return nil end
	return length
end

local function strict_codepoints(value)
	local expected_length = strict_codepoint_length(value)
	if expected_length == nil then return nil end

	local codepoints = {}
	local ok = pcall(function()
		for _, codepoint in utf8_lib.codes(value) do
			codepoints[#codepoints + 1] = utf8_lib.char(codepoint)
		end
	end)
	if not ok or #codepoints ~= expected_length then return nil end
	return codepoints
end


-- =========================================
-- =========================================
-- ======= 2/ TOML Parser ==================
-- =========================================
-- =========================================

--- Serialises the shared first-boot placeholders as a personal_info.toml source.
--- @return string content
local function _first_boot_source()
	local Defaults = require("hotstrings.engine.personal_info.defaults")
	local function quoted(value) return '"' .. value:gsub('[\\"]', "\\%0") .. '"' end
	local function section(name, values)
		local keys = TableUtil.sorted_keys(values)
		local lines = { "[" .. name .. "]" }
		for _, key in ipairs(keys) do lines[#lines + 1] = key .. " = " .. quoted(values[key]) end
		return table.concat(lines, "\n")
	end
	return table.concat({
		"# personal_info.toml — Personal information",
		"# Auto-managed by the personal information editor.",
		"# Do not edit manually unless you know what you are doing.",
		"",
		section("info", Defaults.info),
		"",
		section("letters", Defaults.letters),
		"",
	}, "\n")
end

--- Materialises a missing personal_info.toml with the shared placeholders, as
--- macOS does at start, so the editor has a source to open and save into. An
--- existing file (including one a concurrent writer just created) is never
--- touched.
--- @param path string Absolute path to personal_info.toml.
--- @return boolean ok False when the file is absent and could not be created.
local function _seed_missing_source(path)
	local _, status = TomlWriter.read_classified(path)
	if status ~= "absent" then return true end
	Logger.info(LOG, "Writing default personal_info.toml at '%s'…", path)
	-- A fresh install starts before anything created the configuration folder:
	-- the exclusive create then failed with ENOENT, and the editor had no source.
	local Shell = require("core.process.adapters.shell_runner")
	local directory = require("core.fs.engine.native_path").dirname(path)
	if not directory or not Shell.run(SystemCommands.path("mkdir") .. " -p -- " .. Shell.quote(directory) .. " 2>/dev/null") then
		Logger.error(LOG, "Could not create the configuration folder for personal_info.toml — the editor has no source.")
		return false
	end
	local written, errno = require("core.fs.adapters.file_system").write_new(path, _first_boot_source())
	if written or errno == "EEXIST" or errno == 17 then return true end
	Logger.error(LOG, "Could not create the default personal_info.toml (%s) — the editor has no source.",
		tostring(errno))
	return false
end

--- Decodes personal_info.toml via the shared toml_codec and returns the [info]
--- and [letters] tables. All TOML parsing is delegated to the shared codec —
--- this module owns no bespoke parser.
--- @param path string Absolute path to personal_info.toml.
--- @return table info, table letters
local function _parse_personal_info_toml(path)
	local content, status, detail = TomlWriter.read_classified(path)
	if status ~= "ok" then
		if status ~= "absent" then
			Logger.error(LOG, "personal_info.toml at '%s' is unreadable (%s) — @-tag shortcuts disabled.",
				path, tostring(detail or status))
		end
		return {}, {}
	end

	-- Delegate all TOML parsing to the shared codec; decode returns nil on a
	-- spec violation.
	local parsed, refusal = TomlCodec.decode(content)
	if type(parsed) ~= "table" then
		Logger.error(LOG, "personal_info.toml at '%s' is %s — @-tag shortcuts disabled.", path, TomlCodec.refusal("malformed", refusal))
		return {}, {}
	end

	local info    = (type(parsed.info) == "table") and parsed.info or {}
	local letters = (type(parsed.letters) == "table") and parsed.letters or {}
	-- A field its shared value schema declaration refuses (a number, a table)
	-- was read as an empty value without a word; it is now reported by its
	-- path, never its value, and still left out of the rules.
	local ValueCheck = require("settings.engine.value_check")
	local Outdated = require("settings.engine.migration.outdated")
	for section, key in pairs({ info = ValueCheck.KEY.PERSONAL_INFO_INFO_ANY,
		letters = ValueCheck.KEY.PERSONAL_INFO_LETTERS_ANY }) do
		local declaration = ValueCheck.declaration(key)
		for name, value in pairs(section == "info" and info or letters) do
			local checked = ValueCheck.check_value(declaration, value)
			if not checked.ok then
				Outdated.report_in_file(path, { section, tostring(name) },
					"the value is refused by its shared declaration (" .. checked.reason .. ")", Logger)
			end
		end
	end
	return info, letters
end





-- ===========================================
-- ===========================================
-- ======= 3/ Init & Rule Registration =======
-- ===========================================
-- ===========================================

--- Loads personal_info.toml and registers @-tag + date rules in the shared
--- dynamic_hotstrings engine.
--- @param opts table|nil { trigger_char?, personal_info_path? }
function M.init(opts)
	_info_generation = _info_generation + 1
	if UserCode.invalidate("dynamic initialization") ~= true then
		Logger.error(LOG, "Dynamic initialization refused while programmable cancellation remains pending.")
		return false
	end
	local options = type(opts) == "table" and opts or {}

	-- Resolve trigger character (default "★").
	if options.trigger_char ~= nil then
		if strict_codepoint_length(options.trigger_char) ~= 1 then
			Logger.error(LOG, "Dynamic hotstring trigger must be exactly one valid UTF-8 codepoint.")
			_enabled = false
			return false
		end
		_trigger_char = options.trigger_char
	end
	if strict_codepoint_length(_trigger_char) ~= 1 then
		Logger.error(LOG, "Dynamic hotstring trigger must be exactly one valid UTF-8 codepoint.")
		_enabled = false
		return false
	end

	-- Resolve personal_info.toml path.
	-- The EFFECTIVE configuration directory (the user's override included), the
	-- same file the open-personal-information action and the editor point at.
	local info_path = options.personal_info_path or require("settings.engine.paths").config("personal_info.toml")

	-- Load shared engine.
	local ok_eng, Engine = pcall(require, "hotstrings.engine.dynamic.core")
	if not ok_eng or not Engine then
		Logger.warn(LOG, "Shared dynamic_hotstrings engine not available — disabled.")
		_enabled = false
		return
	end

	-- Reset any previously registered rules.
	Engine.reset_rules()

	-- Stage parsed state and the count locally. Re-initialisation is synchronous,
	-- but readers must never observe a cumulative count left over from the
	-- previous rule set while the engine itself has already been reset.
	_seed_missing_source(info_path)
	local staged_info, staged_letters = _parse_personal_info_toml(info_path)

	-- Register @-tag letter shortcuts (e.g. "@p" → first_name).
	local staged_tag_fields = {}
	for letter, field in pairs(staged_letters) do
		local alias_length = strict_codepoint_length(letter)
		-- Alias keys are exact codepoints: a decomposed spelling is rejected rather than
		-- normalized, which would silently merge two user-owned mappings.
		if alias_length == 1 and staged_info[field] then
			-- One rule per typed case, the letter's case setting the value's
			-- (HCD-5): « @n » types the field as stored, « @N » in capitals. A
			-- case twin another alias names differently stays exact, so the two
			-- user mappings never merge.
			local value = staged_info[field]
			local lower = UnicodeCase.lower(letter)
			local upper = UnicodeCase.upper(letter)
			for _, typed in ipairs(lower == upper and { letter } or { lower, upper }) do
				local twin = staged_letters[typed]
				if strict_codepoint_length(typed) == 1 and (typed == letter or twin == nil) then
					local cased = NamedTags.cased_value(typed, value)
					staged_tag_fields["@" .. typed] = field
					Engine.add_rule(
						"@" .. typed,                        -- suffix: "@p" / "@P"
						PERSONAL_SECTION,                     -- section
						function() return cased end           -- resolver
					)
				end
			end
		elseif alias_length == nil then
			Logger.error(LOG, "Personal alias rejected: key is not valid UTF-8.")
		elseif alias_length ~= 1 then
			Logger.error(LOG,
				"Personal alias rejected: key must be exactly one codepoint; normalization is not applied (got %d).",
				alias_length)
		end
	end

	-- Register date rules (td, dt, date).
	Engine.register_date_rules(_trigger_char, local_day)
	local registered_rules = Engine.get_rules()
	if type(registered_rules) ~= "table" then
		Logger.error(LOG, "Dynamic rule registration returned no readable rule set.")
		_enabled = false
		return false
	end
	local staged_rules_count = #registered_rules

	-- Publish the staged snapshot only after registration completed. This keeps
	-- the reported count identical to the engine after every reload or magic-key
	-- change instead of accumulating the previous initialisation's total.
	_info = staged_info
	_letters = staged_letters
	_tag_fields = staged_tag_fields
	_rules_count = staged_rules_count
	_info_path = info_path

	-- The parsed [info] table is string-keyed, so the length operator (#) always
	-- reports 0; count its keys explicitly to log the real field total
	local info_field_count = TableUtil.count(_info)

	_desired_enabled = Preferences.get(MASTER_PATH)
	_enabled = _desired_enabled and _rules_count > 0
	Logger.info(LOG, "Dynamic hotstrings initialised: %d rule(s), trigger='%s', info=%d field(s).",
		_rules_count, _trigger_char, info_field_count)
	return true
end

--- The personal_info fields an @-tag expands to, in the order they are typed.
---
--- THE SINGLE SOURCE for what "@np" means: the fire path and the preview bubble
--- both call this, so the two cannot answer differently. Windows learned that the
--- expensive way — its bubble and its engine each had their own idea of which
--- combos existed, and the bubble stayed silent for a family that expanded fine.
---
--- Multi-letter combos are NOT registered as rules. With thirteen alias letters
--- the space is 169 combinations at length two and 28 561 at length four, so
--- pre-registering is not an option and a hand-written selection of them is worse
--- than none (Windows shipped thirty-one and was missing @npdt and @nt). Resolving
--- at use time makes every combination work at flat cost, and makes the ORDER
--- significant for free: @np and @pn walk the same letters in different sequence.
---
--- An unknown letter, or a letter aliasing a field the user left blank, declines
--- the WHOLE tag rather than skipping that field. A partial expansion in a form
--- shifts every later value up by one box, which is silently wrong; nothing
--- happening is merely visibly wrong. Note this differs from macOS's
--- `resolve_combo`, which skips what it cannot resolve — see {docs.memory}.
--- @param tag string The tag WITHOUT its leading "@" and without the trigger.
--- @return table Array of personal_info field names; empty when the tag resolves to none.
function M.resolve_combo(tag)
	local fields = {}
	if type(tag) ~= "string" or tag == "" then return fields end
	local letters = strict_codepoints(tag)
	if not letters then return fields end

	-- A named tag types its one field, never its letters' aliases (HCD-3).
	local named = NamedTags.field(tag)
	if named then
		local value = _info[named]
		if type(value) ~= "string" or value == "" then return fields end
		return { named }
	end

	-- Lower-cased because the single-letter rules are registered lower-cased and
	-- typing "@NP" must mean what "@np" means.
	for _, raw_letter in ipairs(letters) do
		local letter = UnicodeCase.lower(raw_letter)
		-- Aliases are case-insensitive; the typed case sets the value's case
		-- (resolve_combo_values). If equivalent aliases name different fields, refusing the
		-- entire combo avoids silently putting a different value in a form.
		-- Case conversion can expand one codepoint (e.g. İ): do not normalize
		-- the user's keys or admit the resulting multi-codepoint spelling.
		local single_lower = strict_codepoint_length(letter) == 1
		local upper = single_lower and UnicodeCase.upper(letter) or nil
		local single_upper = upper and strict_codepoint_length(upper) == 1
		local field
		for alias, candidate in pairs(_letters) do
			if strict_codepoint_length(alias) == 1 and (alias == raw_letter
				or single_lower and UnicodeCase.lower(alias) == letter
				or single_upper and UnicodeCase.upper(alias) == upper) then
				if field and field ~= candidate then return {} end
				field = candidate
			end
		end
		if not field then return {} end
		local value = _info[field]
		if type(value) ~= "string" or value == "" then return {} end
		fields[#fields + 1] = field
	end
	return fields
end

--- The values an @-tag expands to, in order.
--- @param tag string The tag without its "@" and without the trigger.
--- @return table Array of strings; empty when the tag resolves to nothing.
function M.resolve_combo_values(tag)
	local values = {}
	local fields = M.resolve_combo(tag)
	-- A named tag types its value as stored; each letter of a letter tag sets
	-- the case of its own field (HCD-5, NamedTags.cased_value).
	local letters = NamedTags.field(tag) == nil and strict_codepoints(tag) or nil
	for index, field in ipairs(fields) do
		local value = _info[field]
		values[#values + 1] = letters and NamedTags.cased_value(letters[index], value) or value
	end
	return values
end

--- One field of the personal information, for the `pi` variable of a hotstring
--- output template. Read from the same parsed table the @-tags use.
--- @param field string A field name of personal_info.toml.
--- @return string|nil value The stored text (empty text is a value).
--- @return string|nil reason `unavailable` when personal information is off,
---   `not_found` when the field is not stored.
function M.template_field(field)
	if not M.is_rule_enabled(nil, "personal_info") then return nil, "unavailable" end
	local value = _info[field]
	if type(value) ~= "string" then return nil, "not_found" end
	return value
end

--- The @-tag the buffer ends with, or "" when it does not end with one.
---
--- Walks backwards over letters to the "@" rather than matching a pattern: Lua's
--- `%a` class is byte-oriented and would stop at the first byte of an accented
--- letter, and an accented alias is a thing a user can put in [letters].
--- @param buffer string The typing buffer, WITHOUT the trigger character.
--- @return string The tag without its "@", or "".
function M.trailing_tag(buffer)
	if type(buffer) ~= "string" or buffer == "" then return "" end
	local at = buffer:find("@[^@]*$")
	if not at then return "" end
	local tag = buffer:sub(at + 1)
	-- "@" with nothing after it is not a tag yet.
	if tag == "" then return "" end
	-- Anything that is not a letter ends the tag — and since a separator can only
	-- appear INSIDE what we just cut, its presence means the "@" belongs to an
	-- earlier word (an email address, most often) rather than to a tag.
	if tag:find("[%s%p%d]") then return "" end
	return tag
end

--- Returns true when the module has been initialised and has active rules.
--- @return boolean
function M.is_enabled()
	-- The programmable owner can start, reload or stop independently of builtin
	-- registration. Read its admitted availability live rather than caching it
	-- only on refresh, which made identical scope snapshots restore differently.
	return _enabled or (_desired_enabled and UserCode.is_enabled() and UserCode.count() > 0)
end

--- Commits the master and every canonical family through one runtime owner.
--- @param state boolean Explicit requested posture.
--- @param config table|nil Ordinary matcher owner used by prefix families.
--- @return boolean committed
--- @return string|nil detail
function M.set_scope_enabled(state, config)
	return require("hotstrings.engine.dynamic.scope").apply(state, M, config)
end

--- Enables/disables the module, persisting the canonical master leaf first.
--- @param state boolean
--- @return boolean True when the runtime reached the requested state.
function M.set_enabled(state)
	if type(state) ~= "boolean" then
		Logger.error(LOG, "Dynamic hotstring activation requires a boolean preference.")
		return false
	end
	if UserCode.invalidate("dynamic activation") ~= true then return false end
	if not Preferences.set(MASTER_PATH, state) then
		Logger.error(LOG, "The dynamic hotstring master was not persisted; the runtime was not changed.")
		return false
	end
	_desired_enabled = state
	_enabled = state and _rules_count > 0
	return M.is_enabled() == state
end

--- Adopts the master's canonical value after another owner published it.
--- The family switches are read from the same owner at match time.
--- @return boolean True when the runtime reached the desired state.
function M.refresh(snapshot, inverse)
	if UserCode.invalidate("dynamic preference refresh") ~= true then return false, "programmable-refused" end
	_desired_enabled = Preferences.get(MASTER_PATH)
	_enabled = _desired_enabled and _rules_count > 0
	if UserCode.time_activation() ~= nil then
		if snapshot and inverse then
			if UserCode.scope_restore(snapshot) ~= true then return false, "programmable-refused" end
		elseif snapshot then
			if UserCode.scope_adopt(snapshot, Preferences.get(KEY.HOTSTRINGS_DYNAMIC_USER_CODE_TIME_ACTIVATION_SECONDS),
				Preferences.get(KEY.HOTSTRINGS_DYNAMIC_USER_CODE_ENABLED)) ~= true then return false, "programmable-refused" end
		elseif UserCode.set_time_activation(Preferences.get(KEY.HOTSTRINGS_DYNAMIC_USER_CODE_TIME_ACTIVATION_SECONDS)) ~= true
			or UserCode.set_enabled(Preferences.get(KEY.HOTSTRINGS_DYNAMIC_USER_CODE_ENABLED)) ~= true then
			return false, "programmable-refused"
		end
	end
	if M.is_enabled() == _desired_enabled then return true end
	return false, "builtin-unavailable"
end


-- =========================================
-- =========================================
-- ======= 4/ Match & Inject ===============
-- =========================================
-- =========================================

--- Whether a rule runs in the application in front: its family is on and, where
--- only the user's own hotstrings run (hotstrings.personal_only_apps), it types
--- their data. The menu reads the switch alone (M.is_rule_enabled).
--- @param group string|nil
--- @param section string
--- @return boolean
local function rule_runs(group, section)
	return M.is_rule_enabled(group, section) and (AppScope.is_personal_rule(section)
		or not require("hotstrings.engine.catalogue.language_settings").personal_only())
end

--- Expands a multi-letter @-combo, the fallback when no registered rule matched.
---
--- Gated on the SAME switch as the single-letter tags: a combo is a concatenation
--- of the very fields those tags expand to, so a user who turned the personal-info
--- family off has turned this off too. Reading the switch here rather than at
--- registration is what makes the toggle live — there is nothing registered to
--- remove when it flips.
--- @param prefix string The buffer without the trigger character.
--- @param trigger string The trigger character that fired.
--- @param publication table|nil Retained text destination captured with the trigger.
--- @param within_delay function (group, section, count) -> boolean expansion-delay admission.
--- @param space_after function|nil As for on_trigger.
--- @return boolean fired
--- @return table|nil event Canonical event details when it fired.
--- @return boolean|nil claimed True when the combo resolved but its delay expired.
local function _fire_combo(prefix, trigger, publication, within_delay, space_after)
	if not M.is_rule_enabled(DYNAMIC_GROUP, PERSONAL_SECTION) then return false end

	local tag = M.trailing_tag(prefix)
	if tag == "" then return false end
	if type(publication) ~= "table" or getmetatable(publication) ~= nil
		or type(publication.current) ~= "function" or type(publication.cached) ~= "function" then
		Logger.warn(LOG, "Dynamic @-combo expansion refused: no retained text destination (content withheld).")
		return false
	end

	local values = M.resolve_combo_values(tag)
	-- A single-letter tag that resolves here is one the registered rule already
	-- declined — its section is off, or the engine holds no rule for it — so
	-- expanding it now would route around a decision that was already taken.
	-- A named tag (@iban) is no registered rule: its one field fires here.
	if #values < 2 and (#values == 0 or NamedTags.field(tag) == nil) then return false end
	local tag_length = strict_codepoint_length(tag)
	if tag_length == nil then
		Logger.error(LOG,
			"@-combo contains invalid UTF-8 (%d-byte tag withheld; content withheld); expansion refused.",
			#tag)
		return false
	end
	local total = 0
	for _, value in ipairs(values) do total = total + #value end

	-- "@" + the letters + the trigger: everything the user typed for this.
	local backspace_count = tag_length + 2
	if not within_delay(DYNAMIC_GROUP, PERSONAL_SECTION, backspace_count) then
		Logger.debug(LOG, "@-combo '@%s' expired before the magic key (%d field(s), content withheld).",
			tag, #values)
		return false, nil, true
	end

	local ok_inj, injector = pcall(require, "hotstrings.engine.injector")
	if not ok_inj or not injector or type(injector.inject_fields) ~= "function" then
		Logger.warn(LOG,
			"Injector not available — @-combo '@%s' dropped (%d field(s), %d-byte content withheld).",
			tag, #values, total)
		return false
	end

	-- is_private is not optional: every value here comes out of personal_info.toml,
	-- so the payload is the user's own data by construction.
	-- Several fields are typed in several places: no space follows the last one.
	local space = #values == 1 and space_after and space_after(values[1]) or nil
	local delivery = injector.inject_fields(backspace_count, space and { values[1] .. space } or values, true, publication)
	if type(delivery) ~= "table" or delivery.ok ~= true then
		Logger.error(LOG,
			"@-combo output did not commit for '@%s' (%d field(s), %d-byte content withheld).",
			tag, #values, total)
		return false
	end

	Logger.info(LOG, "@-combo expansion: '@%s' → %d field(s), %d byte(s) (content withheld).",
		tag, #values, total)

	return true, {
		trigger = "@" .. tag .. trigger,
		-- The LOGICAL text: values only, no tab. A Tab moves focus and inserts
		-- nothing on screen, so this is what the buffer and the keystats's record
		-- must hold — the same split macOS documents at its own injection seam.
		replacement = table.concat(values),
		h_type = "dynamic",
		backspace_count = backspace_count,
		is_private = true, space = space,
	}
end

--- Called by the daemon on every character. Checks the current typing buffer
--- against the shared engine and injects when a rule matches.
---
--- @param buffer string The current typing buffer (engine:current_buffer()).
--- @param trigger string The character that just triggered the check (the
---   magic key, typically "★" or "\\").
--- @param start_is_boundary boolean|nil Input owner state captured with the complete buffer.
--- @param publication table|nil Original single-field text destination.
--- @param within_delay function (group, section, count) -> boolean: whether the
---   last `count` codepoints of the input owner (the trigger included) were typed
---   within that category's expansion delay. The daemon owns the timing.
--- @param space_after function|nil (text) -> string|nil: the space after a magic-key
---   expansion (hotstrings.magic_key_space_enabled); nil where none is wanted.
--- @return boolean True if a dynamic expansion was performed.
--- @return table|nil Canonical event details for a successful expansion.
function M.on_trigger(buffer, trigger, start_is_boundary, publication, within_delay, space_after)
	if type(within_delay) ~= "function" then
		Logger.error(LOG, "Dynamic expansion refused: no expansion-delay admission (content withheld).")
		return false
	end
	if not M.is_enabled() then return false end
	if type(buffer) ~= "string" or buffer == "" then return false end

	-- Only fire on the configured trigger character.
	-- The daemon calls this for every character, so accepting the current one as
	-- the trigger makes the guard tautological and lets `tdx` fire the `td` rule.
	if trigger ~= _trigger_char then return false end
	local t = _trigger_char
	if strict_codepoint_length(t) ~= 1 or buffer:sub(-#t) ~= t then return false end

	local Engine = require("hotstrings.engine.dynamic.core")
	if not Engine then return false end

	-- The shared engine matches the buffer SUFFIX (without the trigger char
	-- itself). Pass the buffer MINUS the last char (the trigger).
	local prefix = buffer:sub(1, -(#t + 1))
	if prefix == "" then return false end

	local match = Engine.match_buffer(prefix, DYNAMIC_GROUP, rule_runs, start_is_boundary)
	if not match then
		-- Nothing registered claimed the sequence. Only now try the multi-letter
		-- @-combo, so a registered tag always wins over the combo of aliases.
		-- A resolved combo whose delay expired still owns the sequence: the
		-- programmable source is not a fallback for a late magic key.
		local expanded, event, claimed = _fire_combo(prefix, t, publication, within_delay, space_after)
		if expanded or claimed then return expanded, event end
		if UserCode.request(prefix) then return true, { pending_user = true } end
		return false
	end

	-- Inject: erase the suffix + trigger, type the result.
	-- e.g. buffer "@p★" → backspace 3 chars → type "Adrien"
	local suffix_length = strict_codepoint_length(match.rule.suffix)
	local result_length = strict_codepoint_length(match.result)
	if not suffix_length or not result_length then
		Logger.error(LOG, "Dynamic rule output is invalid UTF-8 (%d-byte resolved content withheld); expansion refused.",
			#match.result)
		return false
	end
	local backspace_count = suffix_length + 1  -- suffix + trigger
	-- The same last-letter-to-expander gate as the static matcher and the
	-- programmable source, under the family's own category and section.
	if not within_delay(DYNAMIC_GROUP, match.rule.section, backspace_count) then
		Logger.debug(LOG, "Dynamic rule '%s' expired before the magic key (family=%s, content withheld).",
			match.rule.suffix, tostring(match.rule.section))
		return false
	end
	if type(publication) ~= "table" or getmetatable(publication) ~= nil
		or type(publication.current) ~= "function" or type(publication.cached) ~= "function" then
		Logger.warn(LOG, "Dynamic single-field expansion refused: no retained text destination.")
		return false
	end
	local ok_inj, injector = pcall(require, "hotstrings.engine.injector")
	if ok_inj and injector and type(injector.inject) == "function" then
		local space = space_after and space_after(match.result) or nil
		local delivery = injector.inject(backspace_count, match.result,
			match.rule.section == PERSONAL_SECTION, space, publication)
		if type(delivery) ~= "table" or delivery.ok ~= true then
			Logger.error(LOG,
				"Dynamic expansion output did not commit for '%s' (family=%s, %d-char content withheld).",
				match.rule.suffix, tostring(match.rule.section), result_length)
			return false
		end
		-- `match.result` is the RESOLVED value: for "@i★" it is the user's IBAN,
		-- for "@t★" their phone number. This line used to print it in full, at
		-- INFO, with the shared logger's default level at 10 — so it reached the
		-- driver's log unconditionally, no opt-in, on every expansion. Windows
		-- redacts the equivalent site and macOS has no such line at all; Linux was
		-- the only driver still writing it.
		--
		-- Redacted rather than dropped: the length tells WHICH field expanded when a
		-- rule misfires. A date is no secret, but printing it is not worth a branch
		-- that could get the answer wrong.
		Logger.info(LOG, "Dynamic expansion: '%s' → %d char(s) (content withheld).",
			match.rule.suffix, result_length)
		return true, {
			trigger = match.rule.suffix .. t,
			replacement = match.result,
			h_type = "dynamic",
			backspace_count = backspace_count,
			-- The SECTION decides, and it is the only thing here that can: the
			-- resolver has already run and its output is just a string. Everything
			-- registered under "personal_info" resolves a field of the user's own
			-- personal_info.toml; the three date rules resolve a date, which is not
			-- a secret and must stay legible in the metrics.
			is_private = (match.rule.section == PERSONAL_SECTION), space = space,
		}
	end

	Logger.warn(LOG,
		"Injector not available — expansion '%s' dropped (family=%s, %d-char content withheld).",
		match.rule.suffix, tostring(match.rule.section), result_length)
	return false
end

--- Whether a registered rule owns the buffer the magic key just ended, so the
--- daemon's magic-key repeat leaves it to on_trigger: the repeat is the
--- fallback when nothing matched, and it used to run before this engine, which
--- turned « dt★ » into « dtt » (the same rule as on_trigger, without its output).
--- @param buffer string The typing buffer, the trigger character included.
--- @param start_is_boundary boolean|nil Input owner state captured with this buffer.
--- @return boolean claimed
function M.claims(buffer, start_is_boundary)
	if not M.is_enabled() or type(buffer) ~= "string" then return false end
	local t = _trigger_char
	if type(t) ~= "string" or strict_codepoint_length(t) ~= 1 or buffer:sub(-#t) ~= t then return false end
	local prefix = buffer:sub(1, -(#t + 1))
	if prefix == "" then return false end
	return require("hotstrings.engine.dynamic.core").match_buffer(prefix, DYNAMIC_GROUP, rule_runs,
		start_is_boundary) ~= nil
end

--- Preview rows for the @-family, in the shape `engine:candidates()` returns.
---
--- WHY THE BUBBLE NEEDED A SECOND SOURCE: the daemon builds its preview from
--- `engine:candidates()`, which reads the static hotstring matcher's buckets. The
--- @-tags live in a DIFFERENT engine (the dynamic one) and the multi-letter
--- combos are not registered anywhere at all, so no key beginning with "@" could
--- ever appear there. The whole family expanded correctly and previewed nothing —
--- the same gap Windows had, for the same reason, and fixed the same way.
---
--- `parts` and `fields` are parallel arrays rather than one joined string: each
--- value has to be masked against ITS OWN classification, so an IBAN is hidden
--- while the phone number beside it is not. Joining first would force one verdict
--- on the whole row.
--- @param buffer string The typing buffer, WITHOUT the trigger character.
--- @param start_is_boundary boolean|nil Input owner state captured with this buffer.
--- @return table Array of candidate records; empty when nothing is offered.
function M.preview_candidates(buffer, start_is_boundary)
	local rows = {}
	if not M.is_enabled() then return rows end
	-- A registered rule (a single-letter @-tag or a date) wins at fire time over
	-- the combo and the programmable source, so it is the one row offered: the static
	-- matcher never holds these rules, and "@p" or "td" would expand with no bubble.
	local match = require("hotstrings.engine.dynamic.core").match_buffer(buffer, DYNAMIC_GROUP, rule_runs,
		start_is_boundary)
	if match then
		local suffix = match.rule.suffix
		if match.rule.section == PERSONAL_SECTION then
			-- `field` masks the value in the preview: without it, no row is offered.
			local field = _tag_fields[suffix]
			if type(field) ~= "string" then
				Logger.error(LOG, "Personal preview withheld: a registered @-tag names no field.")
				return rows
			end
			rows[1] = { trigger = suffix .. _trigger_char, replacement = match.result,
				field = field, group = PERSONAL_PREVIEW_GROUP, section = PERSONAL_SECTION, fires = true }
		else
			rows[1] = { trigger = suffix .. _trigger_char, replacement = match.result,
				group = DYNAMIC_GROUP, section = match.rule.section, fires = true }
		end
		return rows
	end
	local user = UserCode.preview(buffer)
	if user then
		rows[#rows + 1] = { trigger = user.suffix .. _trigger_char, replacement = user.preview,
			group = DYNAMIC_GROUP, section = require("settings._generated.keys").LEAF.USER_CODE, fires = true }
	end
	if not M.is_rule_enabled(DYNAMIC_GROUP, PERSONAL_SECTION) then return rows end

	local tag = M.trailing_tag(buffer)
	if tag == "" then return rows end

	local fields = M.resolve_combo(tag)
	if #fields == 0 then return rows end

	-- A single-letter tag that resolves here is one no registered rule offered
	-- above (its rule is absent or declined), and the fire path refuses it too;
	-- a named tag (@iban) is no registered rule and fires its one field.
	if #fields < 2 and NamedTags.field(tag) == nil then return rows end
	-- Builtin personal combinations have the same precedence at preview and fire.
	rows = {}

	-- The values the fire path types, cased by the typed letters (HCD-5).
	local parts = M.resolve_combo_values(tag)

	rows[#rows + 1] = {
		trigger  = "@" .. tag .. _trigger_char,
		-- `replacement` is what a consumer that knows nothing about `parts` would
		-- show. It stays UNMASKED here for the same reason the fire path holds the
		-- real values: masking is the display layer's job, and doing it twice or in
		-- the wrong place is how a masked value once reached an injector.
		replacement = table.concat(parts, PREVIEW_FIELD_SEPARATOR),
		parts    = parts,
		fields   = fields,
		group    = PERSONAL_PREVIEW_GROUP,
		section  = PERSONAL_SECTION,
		fires    = true,
	}
	return rows
end

--- Returns the preview string for the current buffer (tooltip display).
--- @param buffer string The current typing buffer.
--- @param start_is_boundary boolean|nil Input owner state captured with the complete buffer.
--- @return string|nil Preview text, or nil.
function M.preview(buffer, start_is_boundary)
	if not M.is_enabled() then return nil end
	if type(buffer) ~= "string" or buffer == "" then return nil end

	local ok_eng, Engine = pcall(require, "hotstrings.engine.dynamic.core")
	if not ok_eng or not Engine then return nil end

	-- The same guard as the match path. A preview that offers what the engine
	-- will refuse is worse than no preview: the user sees a rule they switched
	-- off and concludes the toggle does nothing.
	if strict_codepoint_length(_trigger_char) ~= 1 or buffer:sub(-#_trigger_char) ~= _trigger_char then
		return nil
	end
	return Engine.preview(buffer:sub(1, -(#_trigger_char + 1)), DYNAMIC_GROUP, rule_runs, start_is_boundary)
end


-- =========================================
-- =========================================
-- ======= 5/ Accessors ====================
-- =========================================
-- =========================================

--- Returns the active trigger character.
--- @return string
function M.get_trigger_char()
	return _trigger_char
end

--- Returns the number of registered rules.
---
--- The RULES only — the @-tags and the three dates. The prefix expansions are
--- mappings held by the ordinary matcher and are not registered here, so the
--- menu asks `active_count()` instead; this stays what its name says for the
--- boot log, which reports what the dynamic engine took.
--- @return number
function M.get_rules_count()
	return _rules_count
end

--- How many expansions this category currently offers, switches accounted for.
---
--- What the other two drivers show beside the category name: the sum over
--- ENABLED families, so the number tracks what is live rather than what would
--- come back. Windows computes it the same way in `_HS_CategoriesDynamic`.
--- @return number
function M.active_count()
	local total = 0

	-- One rule each, and the engine registers them as a batch, so the count is
	-- the number of enabled date families rather than anything it can be asked.
	for _, section in ipairs({ "date", "datefr", "datelongfr" }) do
		if M.is_rule_enabled(nil, section) then total = total + 1 end
	end

	-- The @-tags: whatever [letters] mapped to a field that exists.
	if M.is_rule_enabled(nil, "personal_info") then
		total = total + math.max(0, _rules_count - DATE_RULE_COUNT)
	end

	local ok, Prefix = pcall(require, "hotstrings.engine.dynamic.prefix_rules")
	if ok and Prefix then
		local counts = Prefix.counts(_info)
		for _, section in ipairs({ "phoneprefixes", "ssnprefixes", "ibanprefixes" }) do
			if M.is_rule_enabled(nil, section) then total = total + (counts[section] or 0) end
		end
	end

	return total
end

-- Native facade bindings keep source execution owned by the daemon generation.
M.start_user_code = UserCode.start
M.stop_user_code = UserCode.stop
M.reload_user_code = UserCode.reload
M.set_user_code_enabled = UserCode.set_enabled
M.user_code_source_path = UserCode.source_path
M.user_code_count = UserCode.count
M.create_user_code_example = UserCode.create_example
M.user_code_problem = UserCode.problem
M.set_user_code_time_activation = UserCode.set_time_activation
M.user_code_is_enabled = UserCode.is_enabled
M.user_code_time_activation = UserCode.time_activation
M.user_code_scope_snapshot = UserCode.scope_snapshot
M.user_code_scope_current = UserCode.scope_current
M.user_code_scope_adopt = UserCode.scope_adopt
M.user_code_scope_restore = UserCode.scope_restore
M.invalidate_user_code = UserCode.invalidate

--- Returns a copy of the parsed personal info (for testing/diagnostics).
--- @return table
function M.get_info()
	local copy = {}
	for k, v in pairs(_info) do copy[k] = v end
	return copy
end

--- Returns a copy of the active personal-information alias map.
--- @return table
function M.get_letters()
	local copy = {}
	for k, v in pairs(_letters) do copy[k] = v end
	return copy
end

--- Captures fresh personal fields with an opaque source and initialization receipt.
--- @return table|nil receipt Private edit capability, never a page payload.
--- @return table|nil info Detached fields from the exact captured file.
--- @return table|nil letters Detached aliases from the same file.
--- @return string|nil trigger Active trigger character.
function M.capture_info_edit()
	local path, generation, trigger = _info_path, _info_generation, _trigger_char
	if type(path) ~= "string" or path == "" then return nil end
	local read, content, status = pcall(TomlWriter.read_classified, path)
	if not read or status ~= "ok" or type(content) ~= "string" then return nil end
	local decoded, document = pcall(TomlCodec.decode, content)
	if not decoded or type(document) ~= "table" or type(document.info) ~= "table"
		or path ~= _info_path or generation ~= _info_generation or trigger ~= _trigger_char then return nil end
	local info, letters, keys = {}, {}, {}
	for key, value in pairs(document.info) do info[key], keys[key] = value, true end
	for key, value in pairs(type(document.letters) == "table" and document.letters or {}) do letters[key] = value end
	local receipt = {}
	_info_edits[receipt] = { path = path, generation = generation, trigger = trigger,
		keys = keys, source = { status = "ok", content = content } }
	return receipt, info, letters, trigger
end


--- Persists edited personal-information fields and refreshes their live rules.
---
--- Only fields present in the active source may be changed. This keeps a stale
--- or foreign page from growing an arbitrary TOML namespace, while preserving
--- user-defined fields that were valid when the editor opened.
--- @param values table Map of field names to string values.
--- @param receipt table|nil Opaque display source; omitted for an immediate API edit.
--- @param admission function|nil Final page admission, rechecked by the native writer.
--- @return boolean committed
--- @return table|nil next_receipt Receipt for only the acknowledged committed bytes.
function M.save_info(values, receipt, admission)
	if type(values) ~= "table" or next(values) == nil then
		Logger.error(LOG, "Personal-info save requires at least one edited field.")
		return false
	end
	if type(_info_path) ~= "string" or _info_path == "" then
		Logger.error(LOG, "Personal-info save refused before its source path was initialized.")
		return false
	end

	if admission ~= nil and type(admission) ~= "function" then return false end
	if receipt == nil then receipt = M.capture_info_edit() end
	local edit = type(receipt) == "table" and _info_edits[receipt] or nil
	local function current()
		if not edit or edit.path ~= _info_path or edit.generation ~= _info_generation
			or edit.trigger ~= _trigger_char then return false end
		if admission == nil then return true end
		local called, admitted = pcall(admission)
		return called and admitted == true and edit.path == _info_path
			and edit.generation == _info_generation and edit.trigger == _trigger_char
	end
	if not current() then return false end

	local keys = {}
	for key, value in pairs(values) do
		if type(key) ~= "string" or not edit.keys[key] then
			Logger.error(LOG, "Personal-info save refused an unknown field '%s'.", tostring(key))
			return false
		end
		if type(value) ~= "string" then
			Logger.error(LOG, "Personal-info field '%s' must be a string.", key)
			return false
		end
		keys[#keys + 1] = key
	end
	table.sort(keys)

	local updates = {}
	for _, key in ipairs(keys) do
		updates[#updates + 1] = { section = "info", key = key, value = values[key] }
	end
	local written, write_err, committed_content = TomlWriter.batch_write(edit.path, updates, nil, edit.source, nil, current)
	if written ~= true then
		Logger.error(LOG, "Personal-info publication failed: %s.", tostring(write_err))
		return false
	end

	local was_enabled = M.is_enabled()
	local refreshed = M.init({ trigger_char = _trigger_char, personal_info_path = _info_path })
	if refreshed ~= true then
		Logger.error(LOG, "Personal-info source committed but live rule refresh failed.")
		return false
	end
	if not was_enabled then M.set_enabled(false) end
	local next_receipt
	local allowed = admission == nil
	if admission ~= nil then local called, accepted = pcall(admission);allowed = called and accepted == true end
	if allowed and type(committed_content) == "string" then
		local captured = M.capture_info_edit()
		local following = captured and _info_edits[captured]
		if following and following.path == edit.path and following.source.content == committed_content then
			next_receipt = captured
		end
	end
	Logger.info(LOG, "Personal information saved and live rules refreshed.")
	return true, next_receipt
end




-- =========================================
-- =========================================
-- ======= 6/ Per-rule switches ============
-- =========================================
-- =========================================

--- The rule families the manifest declares, in the order Windows and macOS
--- render them (`_DYNAMIC_HOTSTRINGS_ORDER` in tray_menu.ahk, `_sections` in
--- macos/hotstrings/engine/dynamic/rules_engine.lua — the two already agree).
---
--- `id` is the manifest id under `hotstrings.dynamic`; `section` is what the
--- shared engine registers the rule under, and the two differ because the locale
--- catalogue folds underscores away. `common/settings/data/features/manifest.toml`
--- and `common/core/i18n/data/locales/*.json` are those two spellings' sources.
---
--- Windows and macOS offer one toggle per family; Linux offered only the
--- category gate, and the plan recorded the blocker as "the shared engine
--- registers the date rules as a batch with no identifier". That was wrong —
--- `add_rule(suffix, section, resolver)` has carried a section all along, and
--- `match_buffer` has always taken a predicate to filter on it. The gap was that
--- this driver passed nil for it.
---
--- The three prefix families are not dynamic RULES: a prefix has no trigger
--- character, so they are ordinary auto-expanding mappings assembled by
--- prefix_rules.lua and handed to the hotstring matcher. Their switches live
--- here all the same, because a user does not care which matcher answers them —
--- they care that the dynamic-hotstrings submenu has one line per family, as it
--- does on the other two drivers.
local RULE_FAMILIES = require("menu.engine.manifest_menu").get_dynamic_hotstring_families()
for _, family in ipairs(RULE_FAMILIES) do
	if not family.separator then family.section = family.linux_section or family.section end
end

-- Each family's canonical leaf is `hotstrings.dynamic.<id>.enabled`, the path
-- its manifest row declares. Only a departure from the neutral leaf is stored.
local function family_path(family_id)
	return "hotstrings.dynamic." .. family_id .. ".enabled"
end

M.RULE_FAMILIES = RULE_FAMILIES

--- Resolves one family's menu label, with today's date substituted in.
--- @param family table An entry of RULE_FAMILIES.
--- @return string
local function _family_label(family)
	local key = family.i18n
	local ok_i18n, i18n = pcall(require, "core.i18n.engine.i18n")
	local label = ok_i18n and i18n and i18n.get(key) or key

	-- The published date field names the same engine value the rule inserts.
	local field = family.date_field
	if not field or not label:find("{date}", 1, true) then return label end

	local ok_eng, Engine = pcall(require, "hotstrings.engine.dynamic.core")
	if not ok_eng or not Engine then return label end
	local today = Engine.today_date_strings(local_day)
	local value = today and today[field]
	if type(value) ~= "string" then return label end

	-- "%" is the escape in a gsub REPLACEMENT. No date format in use produces
	-- one, but a future format that did would corrupt the label rather than fail.
	return (label:gsub("{date}", (value:gsub("%%", "%%%%"))))
end

--- The families, for a menu, in render order.
---
--- A prefix family carries its `count`, which the other two drivers show beside
--- the label and which is 0 until the user fills in that field of
--- personal_info.toml — a switch with nothing behind it, and the count is the
--- only thing that says so.
--- @return table Array of { id, section, enabled, label, count? } and { separator = true }.
function M.rule_families()
	local counts = nil
	local out = {}
	for _, family in ipairs(RULE_FAMILIES) do
		if family.separator then
			out[#out + 1] = { separator = true }
		else
			local entry = {
				id      = family.id,
				section = family.section,
				enabled = M.is_rule_enabled(nil, family.section),
				label   = _family_label(family),
			}
			if family.is_prefix then
				-- Resolved once for the whole list rather than per family: the shared
				-- helper answers all three at a time.
				if not counts then
					local ok, Prefix = pcall(require, "hotstrings.engine.dynamic.prefix_rules")
					counts = (ok and Prefix) and Prefix.counts(_info) or {}
				end
				entry.count = counts[family.section] or 0
			end
			out[#out + 1] = entry
		end
	end
	return out
end

--- The prefix expansions the user's data and their toggles currently allow.
---
--- Handed to `hotstrings_config.set_extra_mappings_provider` by the daemon, and
--- called again on every load — which is what makes a toggle take effect, since
--- the ordinary matcher these mappings live in has no notion of a dynamic family
--- to filter on.
--- @return table Array of mapping tables.
function M.prefix_mappings()
	if not M.is_enabled() then return {} end
	local ok, Prefix = pcall(require, "hotstrings.engine.dynamic.prefix_rules")
	if not ok or not Prefix then
		Logger.error(LOG, "prefix_rules module unavailable — no prefix expansion is registered.")
		return {}
	end
	return Prefix.build(_info, M.is_rule_enabled, _trigger_char)
end

--- Whether one engine section may fire.
---
--- Shaped as the predicate `match_buffer` expects — (group, section) — so it can
--- be handed straight to the shared engine rather than wrapped at each call site.
--- @param _group string|nil Unused: this driver has a single dynamic group.
--- @param section string
--- @return boolean
function M.is_rule_enabled(_group, section)
	local family_id = nil
	for _, family in ipairs(RULE_FAMILIES) do
		if family.section == section then family_id = family.id; break end
	end
	if not family_id then return false end
	return Preferences.get(family_path(family_id)) == true
end

--- Turns one family on or off, persisting the choice.
--- @param section string
--- @param enabled boolean
--- @return boolean True when the choice was recorded.
function M.set_rule_enabled(section, enabled)
	local family_id = nil
	for _, family in ipairs(RULE_FAMILIES) do
		if family.section == section then family_id = family.id ; break end
	end
	if not family_id or type(enabled) ~= "boolean" then
		Logger.error(LOG, "set_rule_enabled(): '%s' is not a rule family.", tostring(section))
		return false
	end

	if not Preferences.set(family_path(family_id), enabled) then
		Logger.error(LOG, "set_rule_enabled(): could not persist '%s'.", section)
		return false
	end
	Logger.debug(LOG, "Dynamic rule family %s: %s.", section, enabled and "on" or "off")
	return true
end

return M
