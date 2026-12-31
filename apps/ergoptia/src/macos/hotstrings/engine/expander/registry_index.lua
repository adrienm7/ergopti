--- hotstrings/engine/expander/registry_index.lua

--- ==============================================================================
--- MODULE: Keymap Registry Index
--- DESCRIPTION:
--- Group-lifecycle forwarding layer and section-management surface for the keymap
--- registry. Provides the public API for loading/enabling/disabling hotstring
--- groups and sections, delegating group operations to registry_groups.lua.
--- Sub-module of modules.keymap.registry — merged at load time via
--- `for k, v in pairs(sub) do M[k] = v end`.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.logger")
local InitGuard = require("core.lifecycle.engine.init_guard")
local Storage = require("core.fs.adapters.storage")
local Groups = require("hotstrings.engine.expander.registry_groups")
local i18n   = require("core.i18n.engine.i18n")
local ManifestReader = require("menu.engine.manifest_reader")
local Languages = require("hotstrings.engine.languages")
local PersonalFiles = require("hotstrings.engine.catalogue.personal_files")
local ConfigKeys = require("settings._generated.keys")
local SectionKeys = require("hotstrings.engine.expander.section_keys")
local LOG    = "keymap.registry"

local _state = nil
local _section_owner = nil
local _section_serial = 0
local _repeat_enabled = ManifestReader.default_for(ConfigKeys.KEY.HOTSTRINGS_REPEAT_KEY_ENABLED)

--- Guard: verifies that M.setup() was called before any state-dependent public
--- function. Mirrors registry_groups.lua's require_state verbatim (section 5.8).
--- @param func_name string Name of the calling function (for error messages).
--- @return boolean True if _state is ready, false otherwise.
local function require_state(func_name)
	return InitGuard.ready(Logger, LOG, _state, func_name, "M.setup()", "shared state not initialized")
end

--- Injects the shared CoreState so state-dependent functions become live.
--- Called once from registry.lua's M.init() after the main state is wired up.
--- @param core_state table The shared CoreState from keymap/init.lua.
--- @return boolean committed True only when the requested binding is active.
function M.setup(core_state)
	if type(core_state) ~= "table" then
		Logger.error(LOG, "M.setup(): core_state must be a table — initialization refused.")
		return false
	end
	if _state then
		if _state == core_state then
			Logger.warn(LOG, "M.setup() called more than once with the active state — ignoring duplicate call.")
			return true
		end
		Logger.error(LOG, "M.setup(): a different state is already active — replacement refused.")
		return false
	end
	_state = core_state
	return true
end





-- ===========================================
-- ===========================================
-- ======= 1/ Group Loaders (forwards) =======
-- ===========================================
-- ===========================================

-- All group-loading and group-lifecycle logic lives in registry_groups.lua.
-- The public surface below is a thin forward layer so callers of registry.lua
-- keep an identical API without modification.

--- Loads mappings from a Lua file via dofile and records the group.
--- @param name string Group identifier used as the key in _state.groups.
--- @param path string Absolute path to the Lua hotstring file.
function M.load_file(name, path)
	return Groups.load_file(name, path)
end

--- Loads and parses mappings from a TOML configuration file.
--- Respects per-section enable/disable state stored in hs.settings.
--- @param name string Group identifier used as the key in _state.groups.
--- @param path string Absolute path to the TOML file.
--- @param section_sources table|nil Sections a layout extension's files supply.
function M.load_toml(name, path, section_sources, personal_source)
	return Groups.load_toml(name, path, section_sources, personal_source)
end

--- Replaces a registered native personal source inside its existing journal.
--- @param name string
--- @param path string
--- @param candidate string
--- @param publish function
--- @return boolean committed
function M.replace_personal_source(name, path, candidate, publish, resolution)
	return Groups.replace_personal_source(name, path, candidate, publish, resolution)
end

--- Atomically replaces one enabled TOML group while preserving a deliberately
--- disabled group and rolling the live corpus back on loader failure.
--- @param name string Existing group identifier.
--- @param path string Absolute TOML path.
--- @return boolean committed
function M.reload_toml(name, path)
	return Groups.reload_toml(name, path)
end

--- Moves one TOML group to another file and section sources (a layout
--- extension installed or removed), with reload_toml's rollback.
--- @param name string Existing group identifier.
--- @param path string Absolute TOML path.
--- @param section_sources table|nil Sections other files supply, as { path, sections }.
--- @return boolean committed
function M.reroute_toml(name, path, section_sources)
	return Groups.reroute_toml(name, path, section_sources)
end

--- Manually sets the current group context used by M.add() to tag new entries.
--- Must be reset to nil after the relevant block of M.add() calls.
--- @param name string|nil Group name.
function M.set_group_context(name)
	Groups.set_group_context(name)
end

--- Registers a callback invoked after a group is enabled or re-loaded.
--- @param name string Group identifier.
--- @param f function The post-load hook.
function M.set_post_load_hook(name, f)
	Groups.set_post_load_hook(name, f)
end

--- Disables a group: removes its mappings from the live database.
--- No-op when the group is already disabled or unknown.
--- @param name string Group identifier.
function M.disable_group(name)
	return Groups.disable_group(name)
end

--- Removes a group whose source is gone, mappings and registration together.
--- @param name string Group identifier.
--- @return boolean committed
function M.unregister_group(name)
	return Groups.unregister_group(name)
end

--- Returns true when the named group exists and is currently enabled.
--- @param name string Group identifier.
--- @return boolean
function M.is_group_enabled(name)
	return Groups.is_group_enabled(name)
end

--- Returns a flat table of {name → enabled} for all registered groups.
--- @return table
function M.list_groups()
	return Groups.list_groups()
end

--- The enabled groups a TOML file declares, sorted by name.
--- @return table Array of group names.
function M.list_toml_groups()
	return Groups.list_toml_groups()
end

--- Registers a programmatic (non-file) group with an optional metadata block.
--- Used by Lua modules that call M.add() directly instead of loading a file.
--- @param name string Group identifier.
--- @param meta_description string|nil Prose description for the menu.
--- @param sections table|nil Array of section descriptor tables.
function M.register_lua_group(name, meta_description, sections)
	Groups.register_lua_group(name, meta_description, sections)
end

--- Runs a caller-owned multi-step registry mutation against one snapshot.
--- @param label string Stable diagnostic label.
--- @param mutation function Callback that must return exact true to commit.
--- @return boolean committed
function M.registry_transaction(label, mutation)
	return Groups.transaction(label, mutation)
end

--- Commits the canonical delay projection and its conditional source publication.
--- @param resolve function Pure resolver using the candidate override source.
--- @param publish function Exact conditional publication callback.
--- @return boolean committed
function M.with_hotstring_delays(resolve, publish)
	return Groups.with_hotstring_delays(resolve, publish)
end

--- Returns every registered TOML group's sections and corpus delay metadata.
--- @return table|nil inventory Detached copies keyed by group name.
function M.hotstring_delay_inventory()
	return Groups.hotstring_delay_inventory()
end

--- Captures the current native owner used by file-labelled scope callbacks.
--- @param name string Registered group identity.
--- @return table|nil binding Detached metadata and an exact owner predicate.
function M.personal_file_scope_binding(name)
	return Groups.personal_file_scope_binding(name)
end

--- Captures the private native journal of one admitted personal publisher.
--- @return table|nil owner Bound publication and inverse acknowledgements.
function M.capture_publication_owner()
	return Groups.capture_publication_owner()
end

--- Enables a previously disabled group by reloading its file (or re-running its hook).
--- No-op when the group is already enabled.
--- @param name string Group identifier.
function M.enable_group(name)
	return Groups.enable_group(name)
end





-- =====================================
-- =====================================
-- ======= 2/ Section Management =======
-- =====================================
-- =====================================

--- Returns the section's effective enable state.
--- hs.settings caches the user's explicit choice (`true` or `false`). The
--- canonical preferences are projected before the input tap starts. A section
--- the user never touched takes the feature manifest's shipped default — every
--- bundled section ships disabled — and a section the manifest does not declare
--- (personal and extension packs) is the user's own and stays enabled.
--- @param group_name string
--- @param section_name string
--- @return boolean
function M.is_section_enabled(group_name, section_name)
	local key = M.section_setting_key(group_name, section_name)
	local owner = _section_owner
	local previous = owner and owner.keep == false and not owner.released and owner.cells and owner.cells[key]
	local stored
	if previous then
		if previous.present then stored = previous.value end
	else stored = Storage.get(key) end
	-- An underscore inside either component makes the old concatenation
	-- ambiguous. Only the canonical preference projection can resolve it.
	if stored == nil and not tostring(group_name):find("_", 1, true)
		and not tostring(section_name):find("_", 1, true) then
		stored = Storage.get(M.legacy_section_setting_key(group_name, section_name))
	end
	if stored ~= nil then return stored ~= false end
	local shipped = Languages.section_default(ManifestReader.features(), group_name, section_name)
	if shipped == nil then return true end
	return shipped
end

--- Returns true when the magic-key repeat engine is enabled.
--- The repeat feature is now handled by the hotstring engine directly (not by a
--- TOML section), so the gate is a standalone hs.settings key. Defaults to true
--- when the setting has never been written (opt-out, not opt-in).
--- @return boolean
function M.is_repeat_feature_enabled()
	return _repeat_enabled
end

--- Enable or disable the magic-key repeat engine and persist the choice.
--- @param enabled boolean
function M.set_repeat_feature_enabled(enabled)
	if type(enabled) ~= "boolean" then
		Logger.error(LOG, "Magic-key repeat state must be a boolean.")
		return false
	end
	Groups.note_registry_mutation()
	_repeat_enabled = enabled
	-- A user-facing feature toggle with no log line leaves the repeat engine's
	-- state unrecoverable from the logs, which is where every other setting's
	-- applied value can be read back.
	Logger.debug(LOG, "Magic-key repeat engine: %s.", enabled and "on" or "off")
	return true
end

--- Builds the persistent settings key for one section.
--- @param group_name string
--- @param section_name string
--- @return string
M.legacy_section_setting_key = SectionKeys.legacy

--- Builds an injective identity for one section, separate from legacy keys.
--- @param group_name string
--- @param section_name string
--- @return string
M.section_setting_key = SectionKeys.current

local section_setting_key = M.section_setting_key

--- Settles one retained native cohort and its exact receipt.
--- The backup stays on disk because its pathname does not prove inode ownership.
--- A committed transaction keeps its publication even if cleanup must retry.
local function settle_section_owner(owner)
	if not rawequal(package.loaded["core.fs.adapters.storage"], Storage) then return false end
	for name, method in pairs(owner.storage_methods) do
		if not rawequal(Storage[name], method) then return false end
	end
	if owner.receipt and owner.keep == false and not owner.restored then
		if Storage.restore_owned(owner.token, owner.receipt) ~= true then return false end
		owner.restored = true
	end
	-- The conditional writer cannot prove the current path is still its inode.
	-- Preserve the durable backup, even after success, rather than unlink an
	-- equal-byte replacement installed by another owner.
	if not owner.released then
		if Storage.release_owned(owner.token) ~= true then return false end
		owner.released = true
	end
	if owner.receipt and not owner.forgotten then
		if Storage.forget_owned(owner.token, owner.receipt) ~= true then return false end
		owner.forgotten = true
	end
	if _section_owner == owner then _section_owner = nil end
	return true
end

local function settle_sections()
	if not _section_owner then return true end
	if _section_owner.keep == nil then return false end
	local ok, settled = pcall(settle_section_owner, _section_owner)
	if not ok or settled ~= true then
		Logger.error(LOG, "Section settings transaction cleanup remains pending: %s.", tostring(settled))
		return false
	end
	return true
end

--- Acquires exact native aliases and publishes their complete requested cells.
--- expected is the read-back used by the caller to plan registry reloads.
local function publish_section_cells(keys, expected, updates)
	if #keys == 0 then return true end
	local owner = { token = {}, keep = nil, storage_methods = {}, cells = {} }
	for _, key in ipairs(keys) do
		local before = expected[key]
		if type(before) ~= "table" then return false end
		owner.cells[key] = { present = before.value ~= nil, value = before.value }
	end
	for _, name in ipairs({ "acquire_owned", "capture_owned", "validate_owned_capture", "publish_owned", "restore_owned", "release_owned", "forget_owned" }) do
		if type(Storage[name]) ~= "function" then return false end
		owner.storage_methods[name] = Storage[name]
	end
	if owner.storage_methods.acquire_owned(owner.token, keys) ~= true then return false end
	_section_owner = owner
	local captured, receipt, cells = pcall(owner.storage_methods.capture_owned, owner.token)
	if captured and type(receipt) == "table" then owner.receipt = receipt end
	local verified, admitted = false, false
	if owner.receipt then
		verified, admitted = pcall(owner.storage_methods.validate_owned_capture, owner.token, owner.receipt)
	end
	local planned = captured and type(receipt) == "table" and type(cells) == "table"
		and verified and admitted == true
	if planned then
		for _, key in ipairs(keys) do
			local cell, before = cells[key], expected[key]
			if type(cell) ~= "table" or type(before) ~= "table"
				or cell.present ~= (before.value ~= nil)
				or (cell.present and cell.value ~= before.value) then planned = false; break end
		end
	end
	-- A read-only cohort still fences reentrant writers during group and TOML
	-- publication, but does not need a backup or a native settings write.
	if planned and next(updates) == nil then return true end
	if planned then
		local ok, path, files = pcall(function()
			local config = require("settings.engine.paths").get("ConfigTomlPath")
			assert(type(config) == "string" and config ~= "", "config path unavailable")
			_section_serial = _section_serial + 1
			local backup = config .. ".section-settings-" .. tostring(hs.timer.absoluteTime())
				.. "-" .. tostring(_section_serial)
			local adapter = require("core.fs.adapters.file_system")
			return backup, adapter
		end)
		if ok then
			owner.backup_path, owner.files = path, files
		else planned = false end
	end
	if planned then
		local ok, accepted = pcall(owner.storage_methods.publish_owned, owner.token, receipt, updates, owner.backup_path, owner.files)
		if ok and accepted == true then return true end
	end
	owner.keep = false
	settle_sections()
	return false
end

local function finish_section_cells(committed)
	local owner = _section_owner
	if not owner then return true end
	owner.keep = committed == true
	local settled = settle_sections()
	if not settled then
		Logger.error(LOG, "Section settings %s; exact cleanup is retained.",
			committed and "committed" or "rollback is pending")
	end
	return settled
end

--- Copies only unambiguous historical entries after the complete inventory is
--- registered. Canonical TOML projection still runs afterwards and wins.
--- @return boolean committed
function M.migrate_legacy_section_settings()
	if not require_state("migrate_legacy_section_settings") then return false end
	if not settle_sections() then return false end
	local owners = {}
	for group, entry in pairs(_state.groups) do
		for _, section in ipairs(entry.sections or {}) do
			if type(section.name) == "string" and section.name ~= "" then
				local old = M.legacy_section_setting_key(group, section.name)
				local current = section_setting_key(group, section.name)
				if owners[old] == nil then owners[old] = current
				elseif owners[old] ~= current then owners[old] = false end
			end
		end
	end
	local keys, previous, cells, selected = {}, {}, {}, {}
	for old, current in pairs(owners) do
		if current then
			local old_ok, value = Storage.read_exact(old)
			local new_ok, existing = Storage.read_exact(current)
			if not old_ok or not new_ok then return false end
			if existing == nil and type(value) == "boolean" then
				-- The old key is a read dependency of this migration. Pin it too,
				-- so a new writer cannot change its decision during publication.
				for _, key in ipairs({ old, current }) do
					if not selected[key] then keys[#keys + 1] = key; selected[key] = true end
				end
				previous[old], previous[current] = { value = value }, { value = nil }
				cells[current] = { present = true, value = value }
			end
		end
	end
	if not publish_section_cells(keys, previous, cells) then return false end
	finish_section_cells(true)
	return true
end

--- Rejects holes and non-array keys before ipairs can silently skip work.
--- @param values table Candidate ordered list.
--- @return boolean dense
local function dense_list(values)
	if type(values) ~= "table" then return false end
	local length, count = #values, 0
	for index in pairs(values) do
		if type(index) ~= "number" or index % 1 ~= 0 or index < 1 or index > length then return false end
		count = count + 1
	end
	return count == length
end

--- Persists and applies section changes for one or more groups atomically.
--- Each change is `{ name, sections, enable_group|nil, group_enabled|nil }`.
--- Exact true means all settings and live groups reached their postcondition;
--- every other outcome restores the previous settings and registry snapshot.
--- @param changes table
--- @param enabled boolean
--- @param publish function|nil Exact persistence acknowledgement, inside rollback.
--- @return boolean committed
function M.set_groups_sections_enabled(changes, enabled, publish)
	if not require_state("set_groups_sections_enabled") then return false end
	if not settle_sections() then return false end
	if not dense_list(changes) or type(enabled) ~= "boolean" then
		Logger.error(LOG, "set_groups_sections_enabled: changes table and boolean enabled are required.")
		return false
	end
	if publish ~= nil and type(publish) ~= "function" then return false end
	if #changes == 0 then return true end

	local known_groups = Groups.list_groups()
	local keys = {}
	local seen_keys = {}
	for _, change in ipairs(changes) do
		if type(change) ~= "table" or type(change.name) ~= "string" or change.name == ""
			or not dense_list(change.sections) or known_groups[change.name] == nil
			or (change.group_enabled ~= nil and type(change.group_enabled) ~= "boolean") then
			Logger.error(LOG, "set_groups_sections_enabled: invalid or unknown group change.")
			return false
		end
		for _, section_name in ipairs(change.sections) do
			if type(section_name) ~= "string" or section_name == "" then
				Logger.error(LOG, "set_groups_sections_enabled: section names must be non-empty strings.")
				return false
			end
			local key = section_setting_key(change.name, section_name)
			if not seen_keys[key] then
				seen_keys[key] = true
				keys[#keys + 1] = key
			end
		end
	end

	local previous = {}
	for _, key in ipairs(keys) do
		local read_ok, value = Storage.read_exact(key)
		if not read_ok then
			Logger.error(LOG, "Could not snapshot section setting '%s'.", key)
			return false
		end
		previous[key] = { value = value }
	end

	Logger.debug(LOG, "%s %d section setting(s) across %d group(s).",
		enabled and "Enabling" or "Disabling", #keys, #changes)
	-- Both choices are explicit: an absent key follows the shipped default.
	local cells = {}
	for _, key in ipairs(keys) do
		if previous[key].value ~= enabled then
			cells[key] = { present = true, value = enabled }
		end
	end
	if not publish_section_cells(keys, previous, cells) then return false end
	local ok, committed = xpcall(function()
		return Groups.transaction("set_groups_sections_enabled", function()
			for _, change in ipairs(changes) do
				if change.group_enabled == false then
					if M.disable_group(change.name) ~= true then return false end
				elseif M.is_group_enabled(change.name) then
					if M.disable_group(change.name) ~= true then return false end
					if M.enable_group(change.name) ~= true then return false end
				elseif change.enable_group == true or change.group_enabled == true then
					if M.enable_group(change.name) ~= true then return false end
				end
			end
			if publish then return publish() == true end
			return true
		end)
	end, debug.traceback)

	if not ok or committed ~= true then
		finish_section_cells(false)
		Logger.error(LOG, "Section batch rolled back: %s.", tostring(committed))
		return false
	end
	finish_section_cells(true)
	return true
end

--- Sets selected category gates and all their hotstring sections together.
--- The engine master is owned separately; callers do not start it here.
--- @param targets table Dense category ids from the discovered registry.
--- @param enabled boolean
--- @param publish function|nil Persistence owner callback returning exact true.
--- @param excluded table|nil group -> { section = true } drawn by another
---   submenu (an extension's bound sections), which this scope never switches.
--- @return boolean committed
function M.set_category_scope_enabled(targets, enabled, publish, excluded)
	if not require_state("set_category_scope_enabled") then return false end
	if excluded ~= nil and type(excluded) ~= "table" then
		Logger.error(LOG, "set_category_scope_enabled: excluded sections must be a table.")
		return false
	end
	local inventory = {}
	for id in pairs(Groups.list_groups()) do
		inventory[id] = {}
		local skip = excluded and excluded[id] or {}
		for _, section in ipairs(M.get_sections(id) or {}) do
			if not skip[section.name] and Languages.section_actionable(section) then
				inventory[id][#inventory[id] + 1] = section.name
			end
		end
	end
	local plan, reason = require("hotstrings.engine.catalogue.personal_adoption").plan_selection(inventory, targets, enabled)
	if not plan then
		Logger.error(LOG, "Category selection refused: %s.", reason)
		return false
	end
	for _, id in ipairs(targets) do
		if PersonalFiles.components(id) then
			local record = require("hotstrings.engine.catalogue.personal_hotstrings").adoption(id)
			local native = M.personal_file_scope_binding(id)
			if not record or not native or native.current() ~= true
				or require("hotstrings.engine.catalogue.personal_hotstrings").adoption_current(record) ~= true then return false end
		end
	end
	local personal = false
	for _, id in ipairs(targets) do if PersonalFiles.components(id) then personal = true; break end end
	if personal and require("settings.engine.preferences.preferences").personal_choices_available(plan) ~= true then return false end
	local changes, by_id = {}, {}
	for _, choice in ipairs(plan) do
		if choice.section == nil then
			local change = { name = choice.group, sections = {}, group_enabled = choice.enabled }
			changes[#changes + 1], by_id[choice.group] = change, change
		else
			local sections = by_id[choice.group].sections
			sections[#sections + 1] = choice.section
		end
	end
	return M.set_groups_sections_enabled(changes, enabled, publish)
end

--- Replaces the derived section cache and group posture from canonical preferences.
--- Loading or clearing a sparse file may never recover choices from the derived cache.
--- @param saved table Flat preferences from config.toml, or an ordinary-save snapshot.
--- @return boolean committed Every selected setting and registry group acknowledged.
function M.apply_hotstring_preferences(saved)
	if not require_state("apply_hotstring_preferences") then return false end
	if not settle_sections() then return false end
	local projected, desired = pcall(require("settings.engine.preferences.preferences").project_hotstring_preferences,
		saved, Groups.list_groups(), M.get_sections)
	if not projected then
		Logger.error(LOG, "Canonical hotstring projection was refused: %s.", tostring(desired))
		return false
	end
	local previous, selected, names, changed = {}, {}, {}, {}
	for group, sections in pairs(desired.section_states) do
		names[#names + 1] = group
		for section, enabled in pairs(sections) do
			local key = section_setting_key(group, section)
			local read_ok, value = Storage.read_exact(key)
			if not read_ok then return false end
			assert(selected[key] == nil, "hotstring cache identities are ambiguous")
			previous[key], selected[key] = { value = value }, { enabled = enabled }
			if value ~= enabled then changed[group] = true end
		end
	end
	table.sort(names)
	local keys, cells = {}, {}
	for key, record in pairs(selected) do
		keys[#keys + 1] = key
		if previous[key].value ~= record.enabled then
			cells[key] = { present = true, value = record.enabled }
		end
	end
	if not publish_section_cells(keys, previous, cells) then return false end
	local ok, committed = xpcall(function()
		return Groups.transaction("canonical hotstring preferences", function()
			for _, name in ipairs(names) do
				-- Rebuild changed groups once; a later menu sync must retain a settled corpus.
				if M.is_group_enabled(name) and (changed[name] or not desired.hotstrings[name])
					and M.disable_group(name) ~= true then return false end
				if desired.hotstrings[name] and not M.is_group_enabled(name)
					and M.enable_group(name) ~= true then return false end
				if M.is_group_enabled(name) ~= desired.hotstrings[name] then return false end
			end
			return true
		end)
	end, debug.traceback)
	if not ok or committed ~= true then
		finish_section_cells(false)
		Logger.error(LOG, "Canonical hotstring preferences did not commit: %s.", tostring(committed))
		return false
	end
	finish_section_cells(true)
	return true
end


--- Persists the enabled state of ONE OR MORE sections and rebuilds their group
--- exactly once.
---
--- Separating "record the user's choice" from "rebuild the group" is the whole
--- point. Each rebuild tears down and fully re-registers the group and re-sorts
--- the entire corpus, and the menu's "toggle every section of this group" helper
--- called the single-section API once per section — twenty-four full-corpus
--- rebuilds for one click on the rolls group, twenty-three of them discarded by
--- the next. The TOML snapshot cache absorbs the re-parse; the re-registration,
--- the global sort and the two index rebuilds are paid in full every time.
--- @param gn string Group name.
--- @param section_names table Array of section names.
--- @param enabled boolean The explicit choice persisted for every listed section.
function M.set_sections_enabled(gn, section_names, enabled)
	if not dense_list(section_names) then return false end
	if #section_names == 0 then return true end
	return M.set_groups_sections_enabled({ {
		name = gn,
		sections = section_names,
		enable_group = false,
	} }, enabled)
end

--- Disables a section and reloads its group so the mapping database reflects the change.
--- @param gn string Group name.
--- @param sn string Section name.
function M.disable_section(gn, sn)
	return M.set_sections_enabled(gn, { sn }, false)
end

--- Enables a section (persists an explicit true over the shipped default) and
--- reloads its group so the mapping database reflects the change.
--- @param gn string Group name.
--- @param sn string Section name.
function M.enable_section(gn, sn)
	return M.set_sections_enabled(gn, { sn }, true)
end

--- Returns the sections table for a group, or nil if the group is unknown.
--- @param name string Group identifier.
--- @return table|nil
function M.get_sections(name)
	if not require_state("get_sections") then return nil end
	return _state.groups[name] and _state.groups[name].sections or nil
end

--- Returns the prose description from the TOML [_meta] block, or nil.
--- Resolves the active locale when the stored value is a multilingual table.
--- @param name string Group identifier.
--- @return string|nil
function M.get_meta_description(name)
	if not require_state("get_meta_description") then return nil end
	local raw = _state.groups[name] and _state.groups[name].meta_description or nil
	if type(raw) == "table" then
		local code = i18n.get_locale()
		return raw[code] or raw["fr"] or nil
	end
	return raw
end

return M
