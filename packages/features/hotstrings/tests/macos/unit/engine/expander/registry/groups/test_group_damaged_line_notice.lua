--- tests/unit/hotstrings/engine/expander/registry/groups/test_group_damaged_line_notice.lua

--- ==============================================================================
--- MODULE: The User Is Told a Line Was Left Out (macOS)
--- DESCRIPTION:
--- A damaged line used to be left out with a log line only. The registry now
--- sends one notification naming the file and the line number, never its text,
--- and does not repeat it while the same lines stay damaged.
--- ==============================================================================

local helpers = require("tests.helpers")

local OWNED_MODULES = {
	"hotstrings.engine.expander.registry",
	"hotstrings.engine.expander.registry_groups",
	"hotstrings.engine.expander.registry_index",
	"hotstrings.engine.expander.terminators",
	"hotstrings.engine.expander.state",
	"hotstrings.engine.expander.utils",
	"hotstrings.engine.catalogue.readable_source",
	"core.ui.engine.notifications",
	"core.i18n.engine.i18n",
	"core.text.engine.toml.reader",
	"core.timing.engine.timings",
	"hotstrings.engine.catalogue.config",
	"settings.engine.paths",
}

local function source(damaged)
	return table.concat({ "[_meta]", 'sections_order = ["a"]', "[[a]]",
		'"zzfirst" = { output = "y" }', damaged, '"zzlast" = { output = "y" }', "" }, "\n")
end

local function with_registry(callback)
	return helpers.with_fresh_modules(OWNED_MODULES, function()
		package.loaded["hotstrings.engine.catalogue.config"] = { get_user_override = function() return nil end }
		package.loaded["settings.engine.paths"] = { get_config_dir = function() return "/virtual/config/" end }
		local State = helpers.load_with_stubs("hotstrings.engine.expander.state")
		package.loaded["core.timing.engine.timings"] = { sec = function() return 0.01 end }
		local sent = {}
		package.loaded["core.ui.engine.notifications"] = {
			notify = function(text) sent[#sent + 1] = text; return true end,
		}
		package.loaded["core.i18n.engine.i18n"] = { get = function(key) return key .. "|{1}|{2}" end }
		local ok, problem = pcall(function()
			local Registry = require("hotstrings.engine.expander.registry")
			local state = State.new({ trigger_char = "★", expansion_delay = 0.4 }, {})
			helpers.assert_eq(Registry.init(state), true)
			callback(Registry, sent)
		end)
		if not ok then error(problem, 0) end
	end)
end

local function source(middle)
	return table.concat({ "[_meta]", 'sections_order = ["a"]', "[[a]]",
		'"zzfirst" = { output = "y" }', middle, '"zzlast" = { output = "y" }', "" }, "\n")
end

local function write(path, content)
	local handle = assert(io.open(path, "wb"))
	assert(handle:write(content))
	assert(handle:close())
end

helpers.describe("personal group at load: the notice (personal-damaged-line-notice)", function()
	helpers.it("names the file and the line, once while it stays damaged", function()
		local path = os.tmpname()
		local damaged = source('"secretword" = "bad \\q"')
		local ok, problem = pcall(with_registry, function(Registry, sent)
			write(path, damaged)
			helpers.assert_eq(Registry.load_toml("personal", path), true)
			helpers.assert_eq(Registry.reload_toml("personal", path), true)
			helpers.assert_eq(#sent, 1, "one notice for the same damaged lines")
			helpers.assert_eq(sent[1], "dialog.hotstrings.lines_left_out|" .. path:match("[^/]+$") .. "|5")
			write(path, source("# repaired"))
			helpers.assert_eq(Registry.reload_toml("personal", path), true)
			helpers.assert_eq(#sent, 1, "a repaired file says nothing")
			write(path, damaged)
			helpers.assert_eq(Registry.reload_toml("personal", path), true)
			helpers.assert_eq(#sent, 2, "a new damage is told again")
		end)
		os.remove(path)
		if not ok then error(problem, 0) end
	end)
end)
