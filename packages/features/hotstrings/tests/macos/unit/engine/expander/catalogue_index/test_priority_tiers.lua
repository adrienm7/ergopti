--- tests/unit/hotstrings/engine/expander/catalogue_index/test_priority_tiers.lua

--- ==============================================================================
--- MODULE: Registry Priority Tiers At Load
--- DESCRIPTION:
--- The three source tiers the registry reads from the shared priority file when
--- it loads: what a good file gives, and what a missing, unreadable or malformed
--- one leaves in place.
--- ==============================================================================

local helpers = require("tests.helpers")

-- The tiers the drivers agree on: common 10, extension 30, personal 50.
local SHIPPED = { 10, 30, 50 }

local MODULES = { "hotstrings.engine.expander.registry", "core.fs.engine.paths",
	"core.logger.engine.logger" }

--- Loads a fresh registry while the priority file answers as scripted.
--- @param options table { path = string|false, text = string|false }
--- @return table registry, table lines, table handle
local function load_with(options)
	local lines, handle = {}, { opened = 0, closed = 0 }
	local registry
	local open = io.open
	helpers.with_fresh_modules(MODULES, function()
		local logger = helpers.make_logger_stub()
		for _, level in ipairs({ "error", "debug" }) do
			logger[level] = function(log, message, ...)
				if log == "keymap.registry" then
					lines[#lines + 1] = level .. " " .. string.format(message, ...)
				end
			end
		end
		package.loaded["core.logger.engine.logger"] = logger
		local paths = require("core.fs.engine.paths")
		local shared = paths.shared
		package.loaded["core.fs.engine.paths"] = setmetatable({ shared = function(relative)
			if not relative:find("priority%.json$") then return shared(relative) end
			return options.path
		end }, { __index = paths })
		io.open = function(path, mode)
			if path ~= options.path then return open(path, mode) end
			if not options.text then return nil, "no such file" end
			handle.opened = handle.opened + 1
			return { read = function() return options.text end,
				close = function() handle.closed = handle.closed + 1 return true end }
		end
		local ok, loaded = pcall(require, "hotstrings.engine.expander.registry")
		io.open = open
		assert(ok, loaded)
		registry = loaded
	end)
	return registry, lines, handle
end

--- The three tiers, as published and as applied to a category.
local function tiers(registry)
	local published = { registry.PRIORITY_COMMON, registry.PRIORITY_PACKAGE, registry.PRIORITY_PERSONAL }
	helpers.assert_eq({ registry.source_priority("rolls"), registry.source_priority("ext.demo"),
		registry.source_priority("personal") }, published)
	return published
end

--- Asserts a load that kept the shipped tiers and logged one error holding text.
local function assert_fallback(options, fragment)
	local registry, lines = load_with(options)
	helpers.assert_eq(tiers(registry), SHIPPED)
	helpers.assert_eq(#lines, 1, table.concat(lines, " | "))
	helpers.assert_contains(lines[1], "error priority.json: ")
	helpers.assert_contains(lines[1], fragment)
end

helpers.describe("priority tiers from the shared file", function()
	helpers.it("uses every tier the file gives, closes it and says which", function()
		local registry, lines, handle = load_with({ path = "/shared/priority.json",
			text = '{"common":1,"package":2,"personal":3}' })
		helpers.assert_eq(tiers(registry), { 1, 2, 3 })
		helpers.assert_eq(registry.resolve_priority(nil, nil, nil, "custom"), 3)
		helpers.assert_eq(lines, { "debug priority.json loaded: common=1, package=2, personal=3." })
		helpers.assert_eq({ handle.opened, handle.closed }, { 1, 1 })
	end)

	helpers.it("keeps the shipped tier for each value the file does not give as a number", function()
		local registry = load_with({ path = "/shared/priority.json",
			text = '{"common":"1","package":"2","personal":"3"}' })
		helpers.assert_eq(tiers(registry), SHIPPED)
		registry = load_with({ path = "/shared/priority.json", text = "{}" })
		helpers.assert_eq(tiers(registry), SHIPPED)
	end)

	helpers.it("keeps the shipped tiers when the shared folder cannot be located", function()
		assert_fallback({ path = nil, text = false }, "Paths.shared returned nil")
	end)

	helpers.it("keeps the shipped tiers and gives the reason when the file cannot be opened", function()
		assert_fallback({ path = "/shared/priority.json", text = false }, "no such file")
	end)

	helpers.it("keeps the shipped tiers when the file is not JSON", function()
		assert_fallback({ path = "/shared/priority.json", text = "{not json" }, "JSON parse failed")
	end)

	helpers.it("keeps the shipped tiers when the file holds a bare number", function()
		assert_fallback({ path = "/shared/priority.json", text = "7" }, "JSON parse failed")
	end)
end)
