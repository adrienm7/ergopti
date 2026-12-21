--- hotstrings/engine/catalogue/scope.lua

--- ==============================================================================
--- MODULE: Hotstrings Scope Transaction (Linux)
--- DESCRIPTION:
--- Restores the recommended hotstring settings, or clears them to the neutral
--- state, across both files that hold them: config.toml (category and section
--- choices, the scalar leaves, the word delimiters) and the override file
--- (delays, colours, previews and priorities). One user command is one
--- transaction with one inverse.
---
--- FEATURES & RATIONALE:
--- 1. Runtime first, then files. The engine, the scalar owners and the preview
---    renderer adopt the candidates before either file is published, so a
---    catalogue the engine refuses never reaches the disk.
--- 2. Exact inverses. Both files are backed up and read back before any change,
---    publish only while they still hold the bytes the plan was prepared from,
---    and the previous runtime and override bytes are restored when a later step
---    is refused. A refused restoration is retained and retried, and every
---    ordinary hotstring setter waits for it.
--- 3. Recommended delays are measured, not assumed: the shared planner writes an
---    explicit delay wherever the corpus inheritance differs from the manifest.
--- 4. Only this driver's readers are written. A manifest row no Linux reader
---    consumes (a Windows feature row) is removed by both modes, never set.
--- 5. Shipped word delimiters return to their catalogue defaults in both modes,
---    as the delimiter submenu's own « restore recommended » does. The user's
---    own delimiters and their states are user data and are kept; a state for
---    an unknown key is left for the config cleanup.
--- ==============================================================================

local M = {}
local Manifest = require("menu.engine.manifest_reader")
local Transaction = require("settings.engine.scope.transaction")
local FencedTransaction = require("settings.engine.scope.fenced_transaction")
local Writer = require("core.text.engine.toml_codec.writer")
local LeafRows = require("core.text.engine.toml_codec.leaf_rows")
local KeyPath = require("core.text.engine.toml_codec.key_path")
local Codec = require("core.text.engine.toml_codec")
local Planner = require("hotstrings.engine.scope_overrides")
local PersonalFiles = require("hotstrings.engine.catalogue.personal_files")

-- The category personal.toml loads as (hotstrings/ui/hotstring_editor/bridge.lua).
local PERSONAL_CATEGORY = "personal"
--- The category personal.toml loads as, for the readers of its group.
M.PERSONAL_CATEGORY = PERSONAL_CATEGORY
local ScopeFile = require("settings.engine.scope.file")
local Shell = require("core.process.adapters.shell_runner")
local Logger = require("core.logger.engine.shim")
local ConfigKeys = require("settings.engine.keys")

local LOG = "hotstrings.engine.catalogue.scope"
local REPEAT_PATH = ConfigKeys.KEY.HOTSTRINGS_REPEAT_KEY_ENABLED
local BASE_DELAY_PATH = require("settings.engine.keys").KEY.HOTSTRINGS_EXPANSION_DELAY
local NativePath = require("core.fs.engine.native_path")
local TableUtil = require("core.text.engine.table_util")
local SystemCommands = require("core.process.engine.system_commands")
local _owner, _sequence = nil, 0
require("settings.engine.scope.registry").register("hotstrings_scope", function() return _owner ~= nil and _owner.pending() == true end)

--- Whether a category or section identity can be named by a canonical path.
--- @param id string
--- @return boolean
local function addressable(id)
	return type(id) == "string" and id ~= "" and not id:find(".", 1, true)
end

--- Builds one transaction over the real owners.
--- A pause does not refuse it: a pause stops typing, not configuration (EDD-1,
--- maintainer decision 2026-11-12).
--- @param options table path, backup_suffix, and the runtime owners:
---   config, preferences, repeat_key, word_reset, magic_key, terminators, dynamic (optional),
---   preview_settings with preview (optional), files, remove.
--- @return table owner apply(mode), revert(), release(), pending(), retry_restore()
function M.new(options)
	assert(type(options) == "table" and type(options.path) == "string"
		and type(options.backup_suffix) == "string", "hotstrings scope requires its path and backup suffix")
	local Config, Preferences = options.config, options.preferences
	local RepeatKey, MagicKey = options.repeat_key, options.magic_key
	local WordReset = options.word_reset
	local Dynamic, PreviewSettings, preview = options.dynamic, options.preview_settings, options.preview
	local Terminators = options.terminators
	assert(type(Config) == "table" and type(Preferences) == "table" and type(RepeatKey) == "table"
		and type(WordReset) == "table"
		and type(MagicKey) == "table" and type(PreviewSettings) == "table" and type(Terminators) == "table",
		"hotstrings scope owners are incomplete")
	local files = options.files or require("core.fs.adapters.file_system")
	local remove = options.remove or function(target) return os.remove(target) == true end
	local owner, current_mode = {}, nil
	local source, secondary, owned_set = nil, nil, nil
	local active_snapshot

	--- The catalogue identities the loaded runtime owns, as canonical paths.
	local function inventory()
		local bytes, status, detail = Writer.read_classified(options.path, files)
		assert(status == "ok" or status == "absent", "hotstring configuration is unreadable: " .. tostring(detail))
		source = { status = status, content = bytes }
		assert(type(Codec.decode(bytes or "")) == "table", "hotstring configuration is malformed")
		local paths = {}
		for id, category in pairs(Config.get_categories()) do
			if addressable(id) then
				paths[#paths + 1] = "hotstrings.groups." .. id
				for section in pairs(category.sections or {}) do
					if addressable(section) then paths[#paths + 1] = "hotstrings.modules." .. id .. "." .. section end
				end
			end
		end
		local inventory_paths = Manifest.scope_inventory("hotstrings", { catalogue = function() return paths end })
		owned_set = { [REPEAT_PATH] = true }
		for _, path in ipairs(inventory_paths) do owned_set[path] = true end
		for _, path in ipairs(Preferences.paths()) do owned_set[path] = true end
		return inventory_paths
	end

	--- The override rows of the same plan, prepared against the file as it is now.
	--- @param mode string
	--- @return boolean prepared
	--- @return string|nil reason
	local function prepare_overrides(mode)
		local bundled = Config.bundled_categories()
		local groups = {}
		for id, category in pairs(Config.get_categories()) do
			local sections = TableUtil.sorted_keys(category.sections or {})
			-- personal.toml (the "personal" category) and each additional personal file.
			local personal = id == PERSONAL_CATEGORY or PersonalFiles.components(id) ~= nil
			groups[#groups + 1] = { id = id, override = { id }, sections = sections, bundled = bundled[id] == true,
				personal = personal }
		end
		table.sort(groups, function(left, right) return left.id < right.id end)
		-- The base expansion delay is one of the scope's own preferences: after it the
		-- base is the recommended value (restore) or the default (clear), and the
		-- delays below are offsets of THAT base, whatever the user's is today.
		local base_after = mode == "recommended" and Manifest.recommended_for(BASE_DELAY_PATH)
			or Manifest.default_for(BASE_DELAY_PATH)
		local changes = Planner.plan({ mode = mode, features = Manifest.features(), groups = groups,
			inherited = function(group, section) return Config.inherited_delay(group, section, base_after) end,
			extra = { { override = { "dynamichotstrings" }, fields = Planner.FIELDS } } })
		secondary = ScopeFile.new({ path = Config.override_path(),
			backup_path = Config.override_path() .. options.backup_suffix, remove = remove })
		return secondary.prepare(Planner.writer_rows(changes, base_after))
	end

	local function capture()
		local config = Config.configuration_snapshot()
		local preferences = Preferences.snapshot()
		if type(config) ~= "table" or type(preferences) ~= "table" then return nil end
		local programmable = Dynamic and Dynamic.user_code_scope_snapshot and Dynamic.user_code_scope_snapshot()
		if Dynamic and Dynamic.user_code_time_activation and Dynamic.user_code_time_activation() ~= nil
			and type(programmable) ~= "table" then return nil end
		active_snapshot = { config = config, preferences = preferences, programmable = programmable, repeat_enabled = RepeatKey.is_enabled(),
			word_reset = WordReset.snapshot(),
			trigger = MagicKey.get(), terminators = Terminators.snapshot() }
		return active_snapshot
	end

	--- Applies the dynamic owner and the preview renderer to the adopted leaves.
	--- @param trigger string Effective magic key.
	--- @param previous string Magic key before this step.
	--- @return boolean acknowledged
	local function apply_dependents(trigger, previous, programmable, inverse)
		if Dynamic then
			if trigger ~= previous and Dynamic.init({ trigger_char = trigger }) ~= true then return false end
			local acknowledged, reason = Dynamic.refresh(programmable, inverse)
			if acknowledged ~= true and not (reason == "builtin-unavailable" and Dynamic.get_rules_count() == 0) then
				return false
			end
		end
		if preview and PreviewSettings.apply(preview) ~= #PreviewSettings.toggles() then return false end
		return true
	end

	local function restore(snapshot)
		if snapshot.programmable and Dynamic.user_code_scope_current(snapshot.programmable) ~= true then return false end
		if secondary and secondary.restore() ~= true then return false end
		-- Preferences may already have been restored by a previous failed
		-- inverse. Compare the dynamic owner itself when retrying that debt.
		local current = Dynamic and type(Dynamic.get_trigger_char) == "function"
			and Dynamic.get_trigger_char() or MagicKey.get()
		if Preferences.restore(owner, snapshot.preferences) ~= true then return false end
		if RepeatKey.restore_configuration(snapshot.repeat_enabled) ~= true then return false end
		if WordReset.restore_configuration(snapshot.word_reset) ~= true then return false end
		if Terminators.restore_configuration(snapshot.terminators) ~= true then return false end
		if not apply_dependents(snapshot.trigger, current, snapshot.programmable, true) then return false end
		if Config.restore_configuration(owner, snapshot.config) ~= true then return false end
		return true
	end

	local transaction = Transaction.new({
		path = options.path, backup_path = options.path .. options.backup_suffix, files = files,
		manifest = Manifest, owned_paths = inventory, capture = capture, restore = restore,
		prepare_batch = function(path, updates, adapter)
			local operations = {}
			for _, row in ipairs(updates) do
				local segments = KeyPath.parse(row.section, true)
				assert(segments, "scope row has an invalid table path: " .. tostring(row.section))
				segments[#segments + 1] = row.key
				local path_text = row.section .. "." .. row.key
				if row.delete or not owned_set[path_text] then
					operations[#operations + 1] = { path = segments, delete = true }
				else
					operations[#operations + 1] = { path = segments, value = row.value }
				end
			end
			for _, segments in ipairs(Terminators.builtin_state_leaves(Codec.decode(source.content or ""))) do
				operations[#operations + 1] = { path = segments, delete = true }
			end
			local prepared, detail = prepare_overrides(current_mode)
			if prepared ~= true then return false, "override file: " .. tostring(detail) end
			return Writer.prepare_batch(path, LeafRows.prepare(source.content or "", operations), adapter, source)
		end,
		apply = function(decoded)
			local backed, detail = secondary.backup()
			if backed ~= true then
				Logger.error(LOG, "Override backup refused: %s.", tostring(detail))
				return false
			end
			local previous = MagicKey.get()
			if Preferences.adopt(owner, decoded) ~= true then return false end
			if RepeatKey.adopt_configuration(decoded) ~= true then return false end
			if WordReset.adopt_configuration(decoded) ~= true then return false end
			if Terminators.adopt_configuration(decoded) ~= true then return false end
			local trigger = MagicKey.get()
			if trigger ~= previous and Config.set_magic_key(trigger, MagicKey.marker()) ~= true then return false end
			if not apply_dependents(trigger, previous, active_snapshot.programmable) then return false end
			if Config.apply_configuration(owner, decoded, secondary.candidate(), secondary.target()) ~= true then return false end
			-- A first write creates the configuration folder the two files share.
			local directory = NativePath.dirname(options.path)
			if not Shell.run(SystemCommands.path("mkdir") .. " -p " .. Shell.quote(directory) .. " 2>/dev/null") then return false end
			local published, why = secondary.publish()
			if published ~= true then
				Logger.error(LOG, "Override publication refused: %s.", tostring(why))
				return false
			end
			return true
		end,
	})

	-- The primary planner consumes the admitted mode after both exact native
	-- claims are held; refused releases remain part of the public journal.
	local apply_transaction = transaction.apply
	transaction.apply = function(scope, mode)
		current_mode = mode
		return apply_transaction(scope, mode)
	end
	return FencedTransaction.new({ owner = owner, transaction = transaction, scope = "hotstrings",
		fences = { { acquire = Config.acquire, release = Config.release },
			{ acquire = Preferences.acquire, release = Preferences.release } },
		available = function() return true end })
end

--- Builds the single-leaf magic-key transaction on the same fenced owners as
--- the hotstrings scope. The loader and dynamic engine must acknowledge the
--- candidate before its exact-source file publication.
function M.new_magic(options)
	local Config, Preferences, Dynamic, MagicKey = options.config, options.preferences, options.dynamic, options.magic_key
	local owner, snapshot = {}, nil
	local transaction = Transaction.new({
		path = options.path, backup_path = options.backup_path,
		files = options.files or require("core.fs.adapters.file_system"),
		manifest = { scope_plan = function() return { presets = {}, operations = {} } end },
		validate_update = function(scope, row)
			return scope == "magic" and row.section == "hotstrings" and row.key == ConfigKeys.LEAF.TRIGGER_CHAR
				and (row.delete == true or MagicKey.validate(row.value) == true)
		end,
		capture = function()
			local config, preferences = Config.configuration_snapshot(), Preferences.snapshot()
			if type(config) ~= "table" or type(preferences) ~= "table" then return nil end
			local programmable = Dynamic and Dynamic.user_code_scope_snapshot and Dynamic.user_code_scope_snapshot()
			if Dynamic and Dynamic.user_code_time_activation and Dynamic.user_code_time_activation() ~= nil
				and type(programmable) ~= "table" then return nil end
			snapshot = { config = config, preferences = preferences, trigger = MagicKey.get(), programmable = programmable }
			return snapshot
		end,
		apply = function(document)
			if Preferences.adopt(owner, document, { [ConfigKeys.KEY.HOTSTRINGS_TRIGGER_CHAR] = true }) ~= true then return false end
			local trigger = MagicKey.get()
			if Config.set_magic_key(trigger, MagicKey.marker()) ~= true then return false end
			if Dynamic then
				local ready, reason = Dynamic.refresh(snapshot.programmable)
				if ready ~= true and not (reason == "builtin-unavailable" and Dynamic.get_rules_count() == 0) then return false end
				if Dynamic.init({ trigger_char = trigger }) ~= true then return false end
			end
			if options.reload() ~= true then return false end
			local directory = NativePath.dirname(options.path)
			return Shell.run(SystemCommands.path("mkdir") .. " -p " .. Shell.quote(directory) .. " 2>/dev/null") == true
		end,
		restore = function(previous)
			if previous.programmable and Dynamic.user_code_scope_current(previous.programmable) ~= true then return false end
			if Preferences.restore(owner, previous.preferences) ~= true then return false end
			-- The catalogue provider reads dynamic prefix mappings on every load.
			-- Restore their trigger before republishing the old matcher.
			if Dynamic then
				local ready, reason = Dynamic.refresh(previous.programmable, true)
				if ready ~= true and not (reason == "builtin-unavailable" and Dynamic.get_rules_count() == 0) then return false end
				if Dynamic.init({ trigger_char = previous.trigger }) ~= true then return false end
			end
			return Config.restore_configuration(owner, previous.config) == true
		end,
		after_restore = function()
			return options.after_restore == nil or options.after_restore() == true
		end,
	})
	return FencedTransaction.new({ owner = owner, transaction = transaction, scope = "magic",
		fences = { { acquire = Config.acquire, release = Config.release },
			{ acquire = Preferences.acquire, release = Preferences.release } },
		available = options.available or function() return true end })
end

--- Applies one magic-key choice, retaining any refused inverse in the shared
--- hotstrings owner so shutdown and subsequent settings observe the debt.
function M.apply_magic(value, options)
	if type(options) ~= "table" or options.magic_key.validate(value) ~= true then return false end
	if _owner and _owner.pending() and _owner.retry_restore() ~= true then return false end
	_sequence = _sequence + 1
	local path = require("settings.engine.paths").config("config.toml")
	_owner = M.new_magic({ path = path, backup_path = path .. ".magic-" .. os.date("%Y%m%d-%H%M%S") .. "-" .. _sequence .. ".bak",
		config = options.config, preferences = options.preferences, dynamic = options.dynamic,
		magic_key = options.magic_key, reload = options.reload, after_restore = options.after_restore })
	local row = { section = "hotstrings", key = ConfigKeys.LEAF.TRIGGER_CHAR }
	if value == options.magic_key.default() then row.delete = true else row.value = value end
	return _owner.apply_updates({ row })
end

--- Applies a menu request with the daemon's owners, retaining a refused inverse.
--- @param mode string "recommended" or "clear".
--- @param ports table|nil dynamic and preview runtime owners the daemon holds.
--- @return boolean committed
--- @return string|nil reason
function M.apply(mode, ports)
	if mode ~= "recommended" and mode ~= "clear" then return false, "invalid hotstrings scope mode" end
	if _owner and _owner.pending() and _owner.retry_restore() ~= true then return false, "hotstrings rollback is pending" end
	ports = type(ports) == "table" and ports or {}
	_sequence = _sequence + 1
	_owner = M.new({
		path = require("settings.engine.paths").config("config.toml"),
		backup_suffix = ".hotstrings-" .. os.date("%Y%m%d-%H%M%S") .. "-" .. _sequence .. ".bak",
		config = require("hotstrings.engine.catalogue.config"),
		preferences = require("hotstrings.engine.matcher.preferences"),
		repeat_key = require("hotstrings.engine.repeat_key"),
		word_reset = require("hotstrings.engine.word_reset"),
		magic_key = require("hotstrings.engine.magic_key"),
		terminators = require("hotstrings.engine.matcher.terminator_settings"),
		preview_settings = require("hotstrings.engine.preview_settings"),
		dynamic = ports.dynamic, preview = ports.preview,
	})
	Logger.start(LOG, "Hotstrings scope '%s' started.", mode)
	local committed, detail = _owner.apply(mode)
	if committed == true then
		Logger.success(LOG, "Hotstrings scope '%s' completed.", mode)
	else
		Logger.error(LOG, "Hotstrings scope '%s' refused: %s.", mode, tostring(detail))
	end
	return committed == true, detail
end

--- The hotstrings participant of a composed scope, bound to the retained owner.
--- @param ports table|nil dynamic and preview runtime owners the daemon holds.
--- @return table participant See config_scope_composition.
function M.participant(ports)
	return require("settings.engine.scope.participant").synchronous({
		apply = function(mode) return M.apply(mode, ports) end,
		owner = function() return _owner end,
	})
end

return M
