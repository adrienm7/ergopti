--- tests/unit/hotstrings/engine/expander/registry/test_registry_section_owner.lua

--- ==============================================================================
--- MODULE: Section Settings Ownership
--- DESCRIPTION:
--- A section change over a scripted settings store: when it may publish, how a
--- refused release is retried, what names its backup and how a malformed request
--- or projection is refused.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.expander_world")

--- A settings store that records every owned operation.
local function store(s)
	local function count(name) s.done[name] = (s.done[name] or 0) + 1 end
	return {
		read_exact = function(key) return true, s.values[key] end,
		acquire_owned = function() return true end,
		capture_owned = function()
			local cells = {}
			for _, key in ipairs(s.keys) do
				local value = s.values[key]
				if s.moved then value = not value end
				cells[key] = { present = value ~= nil, value = value }
			end
			return {}, cells
		end,
		validate_owned_capture = function() return true end,
		publish_owned = function(_, _, updates, backup)
			s.backups[#s.backups + 1] = backup
			for key, cell in pairs(updates) do s.values[key] = cell.value end
			return true
		end,
		restore_owned = function() count("restore") return true end,
		release_owned = function() count("release") return s.held ~= true end,
		forget_owned = function() count("forget") return true end,
	}
end

--- A registry with one group of one section over that store.
local function with_store(body, modules)
	local s = { values = {}, backups = {}, done = {} }
	local set = { ["core.fs.adapters.storage"] = store(s),
		["settings.engine.paths"] = { get = function() return "/cfg/config.toml" end } }
	for name, module in pairs(modules or {}) do set[name] = module end
	World.with({ modules = set }, function(w)
		local previous = hs.timer.absoluteTime
		hs.timer.absoluteTime = function() return 7 end
		w.registry.register_lua_group("g", "Group", { { name = "one" } })
		s.keys = { w.registry.section_setting_key("g", "one") }
		local ok, failure = xpcall(body, debug.traceback, w, s)
		hs.timer.absoluteTime = previous
		if not ok then error(failure, 0) end
	end)
end

local function switch(w, enabled) return w.registry.set_sections_enabled("g", { "one" }, enabled) end

helpers.describe("section settings ownership", function()
	helpers.it("names each backup apart, even within one instant", function()
		with_store(function(w, s)
			helpers.assert_eq(switch(w, false), true)
			helpers.assert_eq(switch(w, true), true)
			helpers.assert_eq(#s.backups, 2)
			helpers.assert_true(s.backups[1] ~= s.backups[2], s.backups[1])
			helpers.assert_eq(#w.errors, 0, "a settled change reports nothing")
		end)
	end)

	helpers.it("publishes nothing over a store that moved since it was read", function()
		with_store(function(w, s)
			s.moved = true
			helpers.assert_eq(switch(w, false), false)
			helpers.assert_eq(#s.backups, 0)
		end)
	end)

	helpers.it("restores a rolled back change once, however often its release is retried", function()
		with_store(function(w, s)
			s.held = true
			helpers.assert_eq(w.registry.set_groups_sections_enabled({ { name = "g", sections = { "one" } } }, false,
				function() return false end), false)
			s.held = false
			helpers.assert_eq(switch(w, false), true)
			helpers.assert_eq(s.done.restore, 1)
		end)
	end)

	helpers.it("leaves a switched-off group off when its sections change", function()
		with_store(function(w)
			helpers.assert_eq(w.registry.disable_group("g"), true)
			helpers.assert_eq(switch(w, true), true)
			helpers.assert_eq(w.registry.is_group_enabled("g"), false)
		end)
	end)

	helpers.it("refuses lists that are not dense arrays", function()
		with_store(function(w, s)
			helpers.assert_eq(w.registry.set_groups_sections_enabled("g", true), false)
			helpers.assert_eq(w.registry.set_sections_enabled("g", { [2] = "one" }, true), false)
			helpers.assert_eq(#s.backups, 0)
		end)
	end)

	helpers.it("answers false for a projection that cannot be made", function()
		with_store(function(w)
			helpers.assert_eq(w.registry.apply_hotstring_preferences({}), false)
			helpers.assert_contains(w.errors[#w.errors], "Canonical hotstring projection was refused")
		end, { ["settings.engine.preferences.preferences"] = {
			project_hotstring_preferences = function() error("unreadable") end } })
	end)

	helpers.it("does not switch a personal file whose adoption is stale", function()
		with_store(function(w)
			local id = require("hotstrings.engine.catalogue.personal_files").describe({ "mine.toml" }).id
			w.registry.register_lua_group(id, "Mine", { { name = "one" } })
			helpers.assert_eq(w.registry.set_category_scope_enabled({ id }, false), false)
		end, { ["hotstrings.engine.catalogue.personal_hotstrings"] = { adoption = function() return nil end } })
	end)

	helpers.it("names its setup when asked before it", function()
		World.with(nil, function(w)
			package.loaded["hotstrings.engine.expander.registry_index"] = nil
			local bare = require("hotstrings.engine.expander.registry_index")
			helpers.assert_eq(bare.set_groups_sections_enabled({}, true), false)
			helpers.assert_contains(w.errors[#w.errors], "called before M.setup()")
		end)
	end)
end)
