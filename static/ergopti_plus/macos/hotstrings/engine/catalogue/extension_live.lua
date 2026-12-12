--- hotstrings/engine/catalogue/extension_live.lua

--- ==============================================================================
--- MODULE: Live Extension Generation (macOS)
--- DESCRIPTION:
--- Applies a layout extension installed or removed without a driver reload: a
--- new extension generation is scanned, compared with the committed one, and
--- the keymap, the boot's hotstring lists and the menu follow it in place.
---
--- FEATURES & RATIONALE:
--- 1. One generation at a time: the candidate is committed to every catalogue
---    reader (extension_packs.commit) before the keymap loads it, so the
---    metadata resolver reads the new packs' files, and the previous one is
---    committed back when the registry refuses.
--- 2. One registry transaction: the removed packs' groups are unregistered, the
---    new ones loaded, the bundled categories a pack binds moved to their new
---    file and section sources, then the canonical preference projection runs
---    over the posture held before. A refusal at any step restores the corpus.
--- 3. Priority, not load order: a group loaded late gets the last group_order,
---    which only breaks ties between triggers of equal priority and length. The
---    tiers (personal, extension packs, bundled) are numeric priorities the
---    registry sorts on first (registry.sort_mappings), so they hold live.
--- 4. Installing is not enabling: a new group gets the manifest's default, off
---    for a pack, exactly as the boot projection gives it; every other group
---    keeps the posture it had.
--- 5. Fail visibly: a refusal is logged and answered false; the caller
---    (ui/layout_manager._reload_extensions) then reloads the driver, whose boot
---    reads the packs already on disk.
--- ==============================================================================

local M = {}

local Logger     = require("core.logger.engine.logger")
local Extensions = require("hotstrings.engine.extensions")

local LOG = "extension_live"

local KEYMAP_METHODS = {
	"load_toml", "reroute_toml", "unregister_group", "registry_transaction", "list_groups",
	"get_sections", "is_section_enabled", "apply_hotstring_preferences",
}

-- The boot's collaborators, set once by init().
local _deps = nil





-- =================================
-- =================================
-- ======= 1/ Initialization =======
-- =================================
-- =================================

--- Binds the boot's keymap, hotstring lists and bundled sources, once.
--- @param deps table { keymap, hotfiles, hotfile_paths, bundled_source,
---   is_personal_group, config, packs }: bundled_source(category) returns the
---   driver's own file of a category (or nil) and whether it is the user's copy;
---   is_personal_group names the personal tier's groups; config is the
---   hotstrings metadata owner; packs the extension_packs module.
--- @return boolean initialized
function M.init(deps)
	if _deps ~= nil then error("extension_live was already initialized", 2) end
	if type(deps) ~= "table" or type(deps.keymap) ~= "table" then
		error("extension_live.init needs the keymap", 2)
	end
	for _, name in ipairs(KEYMAP_METHODS) do
		if type(deps.keymap[name]) ~= "function" then
			error("extension_live.init: the keymap lacks " .. name, 2)
		end
	end
	if type(deps.hotfiles) ~= "table" or type(deps.hotfile_paths) ~= "table" then
		error("extension_live.init needs the boot's hotstring lists", 2)
	end
	if type(deps.bundled_source) ~= "function" or type(deps.is_personal_group) ~= "function" then
		error("extension_live.init needs the bundled source and personal group resolvers", 2)
	end
	if type(deps.config) ~= "table" or type(deps.config.forget_categories) ~= "function" then
		error("extension_live.init needs the hotstrings metadata owner", 2)
	end
	if type(deps.packs) ~= "table" then error("extension_live.init needs the extension catalogue", 2) end
	_deps = deps
	return true
end





-- ===========================
-- ===========================
-- ======= 2/ Planning =======
-- ===========================
-- ===========================

--- Every namespaced pack group of a generation and its file.
--- @param packs table Shared extension records.
--- @return table Map of category key to { path, pack, file }.
local function pack_groups(packs)
	local out = {}
	for _, pack in ipairs(packs) do
		for _, file in ipairs(pack.toml_files) do
			out[Extensions.category_key(pack.id, file.stem)] = { path = file.path, pack = pack, file = file }
		end
	end
	return out
end

--- Whether two section source lists name the same files and sections.
--- @param a table|nil Array of { path, sections }.
--- @param b table|nil Array of { path, sections }.
--- @return boolean
local function same_sources(a, b)
	if a == nil or b == nil then return a == b end
	if #a ~= #b then return false end
	for index, source in ipairs(a) do
		local other = b[index]
		if source.path ~= other.path or #source.sections ~= #other.sections then return false end
		for at, name in ipairs(source.sections) do
			if other.sections[at] ~= name then return false end
		end
	end
	return true
end

--- Sorted keys of a set-like table.
--- @param set table
--- @return table
local function sorted_keys(set)
	local out = {}
	for key in pairs(set) do out[#out + 1] = key end
	table.sort(out)
	return out
end

--- Lists what moves from one generation to the next.
--- @param old table Committed generation { packs, routes }.
--- @param new table Candidate generation { packs, routes }.
--- @param registered table Map of registered group name to enabled.
--- @param deps table { packs, bundled_source }.
--- @return table plan { remove, reroute, load }: names to unregister,
---   { name, path, section_sources } to move, { name, path, section_sources,
---   pack, file } to load.
function M.plan(old, new, registered, deps)
	local plan = { remove = {}, reroute = {}, load = {} }
	local before, after = pack_groups(old.packs), pack_groups(new.packs)
	for _, name in ipairs(sorted_keys(before)) do
		if after[name] == nil and registered[name] ~= nil then plan.remove[#plan.remove + 1] = name end
	end
	for _, name in ipairs(sorted_keys(after)) do
		local group = after[name]
		if registered[name] == nil then
			plan.load[#plan.load + 1] = { name = name, path = group.path, pack = group.pack, file = group.file }
		elseif before[name] == nil or before[name].path ~= group.path then
			plan.reroute[#plan.reroute + 1] = { name = name, path = group.path }
		end
	end
	-- The bundled categories either generation binds: each loads from wherever
	-- the new generation routes it, the boot's rule for the common files (init.lua).
	local categories = {}
	for category in pairs(old.routes) do categories[category] = true end
	for category in pairs(new.routes) do categories[category] = true end
	for _, category in ipairs(sorted_keys(categories)) do
		local own, user_copy = deps.bundled_source(category)
		local old_path, old_sources = deps.packs.route_in(old, category, own, user_copy)
		local path, sources = deps.packs.route_in(new, category, own, user_copy)
		if path ~= old_path or not same_sources(sources, old_sources) or registered[category] == nil then
			if path == nil then
				if sources ~= nil then
					Logger.error(LOG, "An extension binds sections of '%s', a category this driver does not carry.",
						category)
				end
				if registered[category] ~= nil then plan.remove[#plan.remove + 1] = category end
			elseif registered[category] ~= nil then
				plan.reroute[#plan.reroute + 1] = { name = category, path = path, section_sources = sources }
			else
				plan.load[#plan.load + 1] = { name = category, path = path, section_sources = sources }
			end
		end
	end
	return plan
end





-- ===========================
-- ===========================
-- ======= 3/ Applying =======
-- ===========================
-- ===========================

--- The group and section posture in force, as the preference projection reads it.
--- @param keymap table
--- @return table { hotstrings, section_states }
local function current_posture(keymap)
	local posture = { hotstrings = {}, section_states = {} }
	for name, enabled in pairs(keymap.list_groups()) do
		posture.hotstrings[name] = enabled
		local sections = {}
		for _, section in ipairs(keymap.get_sections(name) or {}) do
			if type(section) == "table" and type(section.name) == "string" then
				sections[section.name] = keymap.is_section_enabled(name, section.name) == true
			end
		end
		posture.section_states[name] = sections
	end
	return posture
end

--- Registers, moves and removes the plan's groups, then projects the posture.
--- @param keymap table
--- @param plan table From M.plan.
--- @param posture table From current_posture, before any change.
--- @return table loaded Names the keymap admitted, in plan order.
--- @return boolean committed
local function run_plan(keymap, plan, posture)
	local loaded = {}
	local committed = keymap.registry_transaction("extension generation", function()
		for _, name in ipairs(plan.remove) do
			if keymap.unregister_group(name) ~= true then
				Logger.error(LOG, "The removed extension group '%s' could not be unloaded.", name)
				return false
			end
			posture.hotstrings[name], posture.section_states[name] = nil, nil
		end
		for _, move in ipairs(plan.reroute) do
			if keymap.reroute_toml(move.name, move.path, move.section_sources) ~= true then
				Logger.error(LOG, "Hotstring group '%s' could not move to '%s'.", move.name, move.path)
				return false
			end
		end
		for _, entry in ipairs(plan.load) do
			local ok, admitted = pcall(keymap.load_toml, entry.name, entry.path, entry.section_sources)
			if ok and admitted == true then
				loaded[#loaded + 1] = entry
			else
				-- The boot's rule (extension_packs.load, CommonHotstringsBoot): a
				-- refused file is left out and named, the other groups still load.
				Logger.error(LOG, "Hotstring file '%s' could not be registered and is left out: %s.",
					entry.name, ok and entry.path or tostring(admitted))
			end
		end
		return keymap.apply_hotstring_preferences(posture) == true
	end)
	return loaded, committed == true
end

--- Drops from a generation's packs the files the keymap refused, so the menu
--- offers only groups the keymap holds (the boot's rule).
--- @param new table Candidate generation.
--- @param plan table From M.plan.
--- @param loaded table Admitted plan entries.
local function drop_refused_files(new, plan, loaded)
	local admitted = {}
	for _, entry in ipairs(loaded) do admitted[entry.name] = true end
	local refused = {}
	for _, entry in ipairs(plan.load) do
		if entry.file and not admitted[entry.name] then refused[entry.file] = true end
	end
	for _, pack in ipairs(new.packs) do
		local kept = {}
		for _, file in ipairs(pack.toml_files) do
			if not refused[file] then kept[#kept + 1] = file end
		end
		pack.toml_files = kept
	end
end

--- Index after which a new pack group joins the boot's list: after the last
--- personal or pack group, where the boot registers the package tier.
--- @param hotfiles table
--- @return integer
local function pack_insert_index(hotfiles)
	local index = 0
	for at, name in ipairs(hotfiles) do
		if Extensions.parse_category_key(name) ~= nil or _deps.is_personal_group(name) then index = at end
	end
	return index
end

--- Brings the boot's hotstring lists to the applied plan.
--- @param plan table From M.plan.
--- @param loaded table Admitted plan entries.
local function update_lists(plan, loaded)
	local hotfiles, paths = _deps.hotfiles, _deps.hotfile_paths
	local removed = {}
	for _, name in ipairs(plan.remove) do removed[name] = true; paths[name] = nil end
	for index = #hotfiles, 1, -1 do
		if removed[hotfiles[index]] then table.remove(hotfiles, index) end
	end
	for _, move in ipairs(plan.reroute) do paths[move.name] = move.path end
	for _, entry in ipairs(loaded) do
		if entry.file then
			table.insert(hotfiles, pack_insert_index(hotfiles) + 1, entry.name)
		else
			hotfiles[#hotfiles + 1] = entry.name
		end
		paths[entry.name] = entry.path
	end
end

--- Scans the extension roots again and applies what changed in place.
--- @param observer function|nil observer(change) after a commit, where change is
---   { packs, removed, loaded }: the committed catalogue, the names unloaded and
---   the names registered. The menu rebuilds itself from it.
--- @return boolean applied True when the keymap holds the packs found on disk.
function M.apply(observer)
	if _deps == nil then
		Logger.error(LOG, "The live extension applier ran before its initialization.")
		return false
	end
	local Packs, keymap = _deps.packs, _deps.keymap
	local old, new = Packs.committed(), Packs.rescan()
	if Packs.same(old, new) then
		Logger.info(LOG, "The extension packs on disk are the committed ones; nothing to apply.")
		return true
	end
	Logger.start(LOG, "Applying the new extension generation…")
	local plan = M.plan(old, new, keymap.list_groups(), _deps)
	local touched = {}
	for _, name in ipairs(plan.remove) do touched[#touched + 1] = name end
	for _, move in ipairs(plan.reroute) do touched[#touched + 1] = move.name end
	for _, entry in ipairs(plan.load) do touched[#touched + 1] = entry.name end
	local posture = current_posture(keymap)
	local previous = Packs.commit(new)
	_deps.config.forget_categories(touched)
	local loaded, committed = run_plan(keymap, plan, posture)
	if not committed then
		Packs.commit(previous)
		_deps.config.forget_categories(touched)
		Logger.error(LOG, "The new extension generation was refused; the previous packs stay registered.")
		return false
	end
	drop_refused_files(new, plan, loaded)
	update_lists(plan, loaded)
	local names = {}
	for _, entry in ipairs(loaded) do names[#names + 1] = entry.name end
	Logger.success(LOG, "Extension generation applied: %d group(s) unloaded, %d moved, %d loaded.",
		#plan.remove, #plan.reroute, #names)
	if observer then observer({ packs = new.packs, removed = plan.remove, loaded = names }) end
	return true
end

--- Test seam: forgets the boot's collaborators.
function M._reset()
	_deps = nil
end

return M
