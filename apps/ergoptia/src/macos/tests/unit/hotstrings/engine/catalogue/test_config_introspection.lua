--- tests/unit/hotstrings/engine/catalogue/test_config_introspection.lua

--- ==============================================================================
--- MODULE: Hotstrings Config, What the Settings Window Reads
--- DESCRIPTION:
--- The section list of a category, its file defaults, the user's own values and
--- the prewarming of the category files, one per turn.
--- ==============================================================================

local helpers = require("tests.helpers")

local NAME = "hotstrings.engine.catalogue.config"

local function with_config(world, callback)
	world.path = os.tmpname()
	local handle = assert(io.open(world.path, "w"))
	handle:write(world.overrides or "")
	handle:close()
	world.reads, world.errors, world.success, world.turns, world.admit = {}, {}, {}, {}, true
	local ok, detail = pcall(helpers.with_fresh_modules, { NAME, "core.text.engine.toml.reader",
		"core.fs.adapters.file_system", "core.logger.engine.logger", "core.timing.engine.deferred_work" }, function()
		local function collect(list)
			return function(_, message, ...) list[#list + 1] = string.format(message, ...) end
		end
		package.loaded["core.logger.engine.logger"] = setmetatable({ error = collect(world.errors),
			success = collect(world.success) }, { __index = function() return function() end end })
		local real = require("core.text.engine.toml.reader")
		package.loaded["core.text.engine.toml.reader"] = setmetatable({ parse = function(path, ...)
			local data = world.files[path]
			if data == nil then return real.parse(path, ...) end
			world.reads[path] = (world.reads[path] or 0) + 1
			if data == "throw" then error("broken") end
			if data == "uncommitted" then return { meta = {}, sections = {} }, false end
			if data == "nothing" then return nil, true end
			return data, true
		end }, { __index = real })
		package.loaded["core.fs.adapters.file_system"] = require("tests.support.file_system_write_stub")
		package.loaded["core.timing.engine.deferred_work"] = { after = function(delay, fn, label)
			if not world.admit then return false end
			world.turns[#world.turns + 1] = { delay = delay, fn = fn, label = label }
			return true
		end }
		helpers.provide_timings()
		local Config = require(NAME)
		world.init = function()
			return Config.init({ override_path = world.path, section_sources_resolver = world.sources,
				toml_resolver = world.resolver or function(category) return "/cat/" .. category end })
		end
		callback(Config, world)
	end)
	os.remove(world.path)
	if not ok then error(detail, 0) end
end

helpers.describe("hotstrings config: the section list", function()
	local files = {
		["/cat/abc"] = {
			meta = { sections_order = { "b", "-", "rep", "ghost", "a", "b" } },
			sections_order = { "a", "c", "-" },
			sections = { a = { description = "A" }, b = {}, c = { description = "C" } },
		},
		["/bound"] = { meta = {}, sections = { rep = { description = "Repeat" }, last = {}, b = { description = "B2" } } },
	}
	local sources = function() return { { path = "/bound", sections = { "rep", "b", "last", "void" } } } end

	helpers.it("follows the declared order, then the file's, then the bound ones", function()
		with_config({ files = files, sources = sources }, function(Config, world)
			world.init()
			helpers.assert_eq(Config.get_sections("abc"), {
				{ name = "b", description = "B2" }, { name = "rep", description = "Repeat" },
				{ name = "a", description = "A" }, { name = "c", description = "C" },
				{ name = "last", description = "last" }, { name = "void", description = "void" },
			})
		end)
	end)

	helpers.it("lists the file's order when it declares none", function()
		with_config({ files = { ["/cat/abc"] = { meta = {}, sections_order = { "z", "a" },
			sections = { a = {}, z = {} } } } }, function(Config, world)
			world.init()
			helpers.assert_eq(Config.get_sections("abc"),
				{ { name = "z", description = "z" }, { name = "a", description = "a" } })
		end)
		with_config({ files = { ["/cat/abc"] = { sections = {} } } }, function(Config, world)
			world.init()
			helpers.assert_eq(Config.get_sections("abc"), {})
		end)
	end)

	helpers.it("lists nothing for a category without a readable file", function()
		for _, mode in ipairs({ "throw", "uncommitted", "nothing" }) do
			with_config({ files = { ["/cat/abc"] = mode } }, function(Config, world)
				world.init()
				helpers.assert_eq(Config.get_sections("abc"), {})
				helpers.assert_eq(#world.errors, 1, mode)
			end)
		end
		for _, answer in ipairs({ "", 3 }) do
			with_config({ files = {}, resolver = function() return answer end }, function(Config, world)
				world.init()
				helpers.assert_eq(Config.get_sections("abc"), {})
				helpers.assert_eq(#world.errors, 0)
			end)
		end
	end)
end)

helpers.describe("hotstrings config: file defaults and the user's values", function()
	local files = { ["/cat/abc"] = { sections = {}, meta = { delay = 2, color = "#aaaaaa", priority = 11,
		sections = { s = { delay = 3, color = "#bbbbbb", priority = 12 }, t = {} } } },
		["/cat/def"] = { meta = {}, sections = {} } }

	helpers.it("answers the section's file values, then the category's, then the base", function()
		with_config({ files = files, overrides = "[abc]\npriority = 99\n" }, function(Config, world)
			world.init()
			helpers.assert_eq(Config.get_toml_defaults("abc", "s"), { delay = 3, color = "#bbbbbb", priority = 12 })
			helpers.assert_eq(Config.get_toml_defaults("abc", "t"), { delay = 2, color = "#aaaaaa", priority = 11 })
			helpers.assert_eq(Config.get_toml_defaults("ABC"), { delay = 2, color = "#aaaaaa", priority = 11 })
			helpers.assert_eq(Config.get_toml_defaults("def", "nope"), { delay = 0.75 })
		end)
	end)

	helpers.it("answers only what the user set, each value on its own", function()
		with_config({ files = files, overrides = '[abc]\ndelay_unlimited = true\n[abc.s]\ncolor = "#123456"\n'
			.. '[abc.t]\nshow_tooltip = false\n[abc.u]\npriority = 5\n[abc.v]\ndelay_offset = 0.250\n' },
			function(Config, world)
				world.init()
				helpers.assert_eq(Config.get_user_override("Abc"), { delay = 0 })
				helpers.assert_eq(Config.get_user_override("abc", "S"), { color = "#123456" })
				helpers.assert_eq(Config.get_user_override("abc", "t"), { show_tooltip = false })
				helpers.assert_eq(Config.get_user_override("abc", "u"), { priority = 5 })
				helpers.assert_eq(Config.get_user_override("abc", "v"), { delay = 1.0 })
				helpers.assert_nil(Config.get_user_override("def"))
				helpers.assert_nil(Config.get_user_override("def", "s"))
			end)
	end)

	helpers.it("answers nothing for a rung that holds only sections", function()
		with_config({ files = files, overrides = "[abc.s]\npriority = 5\n" }, function(Config, world)
			world.init()
			helpers.assert_nil(Config.get_user_override("abc"))
		end)
	end)
end)

helpers.describe("hotstrings config: prewarming", function()
	local function run(world)
		local ran = 0
		while world.turns[ran + 1] do
			ran = ran + 1
			world.turns[ran].fn()
		end
		return ran
	end

	helpers.it("reads one category file per turn, skipping what needs no read", function()
		local files = { ["/cat/abc"] = { meta = {}, sections = {} }, ["/cat/def"] = { meta = {}, sections = {} },
			["/pack"] = { meta = {}, sections = {} } }
		with_config({ files = files, resolver = function(category)
			if category == "ext:demo:p" or category == "ext:demo:q" then return "/pack" end
			if category == "ext:demo:none" then return "" end
			if category == "ext:demo:bad" then error("gone") end
			if category == "ext:demo:odd" then return 4 end
			return "/cat/" .. category
		end }, function(Config, world)
			world.init()
			helpers.assert_eq(Config.prewarm_meta({ "abc", 4, "", "ABC", "a b", "ext:demo:p", "ext:demo:q",
				"ext:demo:none", "ext:demo:bad", "ext:demo:odd", "def" }), true)
			helpers.assert_eq(#world.turns, 1)
			helpers.assert_eq(world.reads, {})
			helpers.assert_eq(world.turns[1].label, "hotstrings_config.prewarm_meta")
			helpers.assert_true(world.turns[1].delay >= 0)
			world.turns[1].fn()
			helpers.assert_eq(world.reads, { ["/cat/abc"] = 1 })
			helpers.assert_eq(#world.turns, 2)
			helpers.assert_eq(run(world), 10)
			helpers.assert_eq(world.reads, { ["/cat/abc"] = 1, ["/cat/def"] = 1, ["/pack"] = 1 })
			helpers.assert_eq(world.success[#world.success],
				"Category metadata prewarmed: 3 file(s) read for 9 category(ies).")
		end)
	end)

	helpers.it("refuses what is not a list and reports a refused turn", function()
		with_config({ files = {} }, function(Config, world)
			world.init()
			helpers.assert_eq(Config.prewarm_meta("abc"), false)
			helpers.assert_eq(#world.errors, 1)
			world.admit = false
			helpers.assert_eq(Config.prewarm_meta({ "abc" }), false)
			helpers.assert_eq(#world.errors, 2)
			world.admit = true
			helpers.assert_eq(Config.prewarm_meta({ "abc", "def" }), true)
			world.admit = false
			world.files["/cat/abc"] = { meta = {}, sections = {} }
			world.turns[1].fn()
			helpers.assert_contains(world.errors[3], "stopped after 1 of 2")
		end)
	end)
end)
