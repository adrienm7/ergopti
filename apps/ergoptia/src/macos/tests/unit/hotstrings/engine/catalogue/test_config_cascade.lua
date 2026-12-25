--- tests/unit/hotstrings/engine/catalogue/test_config_cascade.lua

--- ==============================================================================
--- MODULE: Hotstrings Config, What a Category Resolves To
--- DESCRIPTION:
--- The delay, color, preview and priority each caller is given, from the user's
--- override file, the category files and the shared defaults, with the refusals
--- and failures of each question.
--- ==============================================================================

local helpers = require("tests.helpers")

local NAME = "hotstrings.engine.catalogue.config"
local BASE, BASE_MS = 0.75, 750

--- Runs a case over an override file and in-memory category files.
local function with_config(world, callback)
	world.path = os.tmpname()
	if world.overrides then
		local handle = assert(io.open(world.path, "w"))
		handle:write(world.overrides)
		handle:close()
	else
		os.remove(world.path)
	end
	world.reads, world.errors, world.warnings = {}, {}, {}
	local ok, detail = pcall(helpers.with_fresh_modules, { NAME, "core.text.engine.toml.reader",
		"core.fs.adapters.file_system", "core.logger.engine.logger" }, function()
		local function collect(list)
			return function(_, message, ...) list[#list + 1] = string.format(message, ...) end
		end
		package.loaded["core.logger.engine.logger"] = setmetatable({ error = collect(world.errors),
			warn = collect(world.warnings) }, { __index = function() return function() end end })
		local real = require("core.text.engine.toml.reader")
		package.loaded["core.text.engine.toml.reader"] = setmetatable({ parse = function(path, ...)
			local data = (world.files or {})[path]
			if data == nil then return real.parse(path, ...) end
			world.reads[path] = (world.reads[path] or 0) + 1
			if data == "throw" then error("broken") end
			if data == "uncommitted" then return { meta = {}, sections = {} }, false end
			if data == "nothing" then return nil, true end
			return data, true
		end }, { __index = real })
		package.loaded["core.fs.adapters.file_system"] = require("tests.support.file_system_write_stub")
		local Config = require(NAME)
		world.init = function()
			return Config.init({ override_path = world.path, base_delay = world.base_delay,
				section_sources_resolver = world.sources, toml_resolver = world.resolver or function(category)
					return "/cat/" .. category
				end })
		end
		callback(Config, world)
	end)
	os.remove(world.path)
	if not ok then error(detail, 0) end
end

local function file(meta, extra)
	local out = { meta = meta or {}, sections = {}, sections_order = {} }
	for key, value in pairs(extra or {}) do out[key] = value end
	return out
end

local function assert_defaults(answer, priority, color)
	helpers.assert_eq(answer, { delay = BASE, color = color, show_tooltip = true, priority = priority,
		has_override = false })
end

helpers.describe("hotstrings config before its initialization", function()
	helpers.it("answers the shared defaults and refuses everything else", function()
		with_config({}, function(Config)
			assert_defaults(Config.resolve("rolls"), 10)
			assert_defaults(Config.resolve("personal", "s"), 50)
			local ext = Config.resolve_ext("demo", "/x")
			assert_defaults(ext, 30, ext.color)
			helpers.assert_eq(ext.color, "#1e88e5")
			helpers.assert_eq(Config.get_sections("rolls"), {})
			helpers.assert_eq(Config.get_toml_defaults("rolls"), { delay = BASE })
			helpers.assert_nil(Config.get_user_override("rolls"))
			helpers.assert_eq(Config.prewarm_meta({ "rolls" }), false)
			helpers.assert_eq(Config.set_override("rolls", nil, "delay", 1), false)
			helpers.assert_eq(Config.clear_override("rolls"), false)
			helpers.assert_eq(Config.reload(), false)
			helpers.assert_eq(Config.forget_categories({ "rolls" }), false)
			helpers.assert_eq(Config.acquire({}), false)
			helpers.assert_eq(Config.release({}), false)
			helpers.assert_nil(Config.capture_scope_owner({}))
			helpers.assert_nil(Config.scope_snapshot())
			helpers.assert_nil(Config.prepare_personal_metadata({}, {}, nil, "delay", 1))
			helpers.assert_nil(Config.personal_catalogue_effective({}, nil))
			helpers.assert_eq(Config.adopt_scope_source({}, { status = "absent" }, function() return true end), false)
			helpers.assert_eq(Config.refresh_delays(), true)
			helpers.assert_eq(Config.publication_pending(), false)
			helpers.assert_eq(Config.has_pending_publication(), false)
			helpers.assert_eq(Config.terminal_admission_blocked(), false)
			helpers.assert_nil(Config.common_autocorrection_admitted())
			helpers.assert_nil(Config.get_override_path())
			helpers.assert_eq(Config.get_global_default_delay_ms(), BASE_MS)
		end)
	end)

	helpers.it("refuses an incomplete or mistyped set of options", function()
		with_config({}, function(Config, world)
			local function resolver() end
			local bad = { false, {}, { override_path = "", toml_resolver = resolver },
				{ override_path = 1, toml_resolver = resolver }, { override_path = "/x" },
				{ override_path = "/x", toml_resolver = "r" },
				{ override_path = "/x", toml_resolver = resolver, delay_transaction = 1 },
				{ override_path = "/x", toml_resolver = resolver, section_sources_resolver = 1 },
				{ override_path = "/x", toml_resolver = resolver, current_override_path = 1 },
				{ override_path = "/x", toml_resolver = resolver, base_delay = 1 } }
			for index, options in ipairs(bad) do
				helpers.assert_nil(Config.init(options or nil), "case " .. index)
				helpers.assert_nil(Config.get_override_path(), "case " .. index)
			end
			helpers.assert_eq(#world.errors, #bad)
			helpers.assert_eq(world.init(), true)
			helpers.assert_eq(Config.get_override_path(), world.path)
			helpers.assert_eq(Config.common_autocorrection_admitted(), true)
			helpers.assert_nil(Config.init({ override_path = "/other", toml_resolver = resolver }))
			helpers.assert_eq(Config.get_override_path(), world.path)
			helpers.assert_eq(#world.warnings, 1)
		end)
	end)

	helpers.it("stays read-only over an override file that is not TOML", function()
		with_config({ overrides = "[rolls\n" }, function(Config, world)
			helpers.assert_eq(world.init(), false)
			helpers.assert_eq(Config.set_override("rolls", nil, "priority", 3), false)
			helpers.assert_eq(Config.clear_override("rolls"), false)
			helpers.assert_nil(Config.scope_snapshot())
			helpers.assert_eq(Config.common_autocorrection_admitted(), false)
		end)
	end)
end)

local COLORS = "#1e88e5"

helpers.describe("hotstrings config: the cascade", function()
	local function cascade_world(overrides)
		return { overrides = overrides, files = { ["/cat/abc"] = file({ delay = 2, color = "#aaaaaa",
			show_tooltip = false, priority = 11, sections = {
				Sec = { delay = 3, color = "#bbbbbb", show_tooltip = true, priority = 12 },
				bare = {} } }) } }
	end

	helpers.it("takes the section's file values, then the category's", function()
		with_config(cascade_world(), function(Config, world)
			world.init()
			local top = Config.resolve("abc")
			helpers.assert_eq({ top.delay, top.color, top.show_tooltip, top.priority, top.has_override },
				{ 2, "#aaaaaa", false, 11, false })
			local nested = Config.resolve("ABC", "Sec")
			helpers.assert_eq({ nested.delay, nested.color, nested.show_tooltip, nested.priority },
				{ 3, "#bbbbbb", true, 12 })
			helpers.assert_eq(Config.resolve("abc", "bare").delay, 2)
			helpers.assert_eq(Config.resolve("abc", "sec").delay, 2, "a file names its sections exactly")
		end)
	end)

	helpers.it("lets the user's rungs win, the section over the category", function()
		with_config(cascade_world('[abc]\ncolor = "#111111"\npriority = 21\nshow_tooltip = true\n'
			.. '[abc.sec]\ncolor = "#222222"\ndelay_offset = 0.250\n'), function(Config, world)
			world.init()
			local nested = Config.resolve("abc", "Sec")
			helpers.assert_eq({ nested.color, nested.delay, nested.priority, nested.show_tooltip, nested.has_override },
				{ "#222222", 1.0, 21, true, true })
			local top = Config.resolve("abc")
			helpers.assert_eq({ top.color, top.delay, top.priority, top.show_tooltip }, { "#111111", 2, 21, true })
		end)
	end)

	helpers.it("ignores a file delay or priority that is not usable", function()
		with_config({ files = { ["/cat/abc"] = file({ delay = -1, priority = "9", color = "#aaaaaa" }) } },
			function(Config, world)
				world.init()
				local answer = Config.resolve("abc")
				helpers.assert_eq({ answer.delay, answer.priority, answer.color }, { BASE, 10, "#aaaaaa" })
			end)
	end)

	helpers.it("falls back to the declared, then the shared defaults", function()
		with_config({ files = { ["/cat/rolls"] = file({ delay = 9 }), ["/cat/abc"] = file() } },
			function(Config, world)
				world.init()
				helpers.assert_eq(Config.resolve("rolls", "ct").delay, 0.5, "the section's declared delay")
				helpers.assert_eq(Config.resolve("rolls", "CT").delay, 0.5)
				helpers.assert_eq(Config.resolve("rolls").delay, 9)
				local bare = Config.resolve("abc")
				helpers.assert_eq({ bare.delay, bare.color, bare.glyph, bare.glyph_name_key },
					{ BASE, COLORS, "•", "hs_config.cat_other" })
				local personal = Config.resolve("personal")
				helpers.assert_eq({ personal.color, personal.glyph, personal.glyph_name_key, personal.priority },
					{ "#6e6e73", "✎", "hs_config.cat_personal", 50 })
			end)
	end)

	helpers.it("follows the user's base delay and ignores an unusable one", function()
		local base = 2.0004
		with_config({ base_delay = function() return base end, files = { ["/cat/abc"] = file(),
			["/cat/def"] = file() } }, function(Config, world)
			world.init()
			helpers.assert_eq(Config.get_global_default_delay_ms(), 2000)
			helpers.assert_eq(Config.resolve("abc").delay, base)
			for _, bad in ipairs({ -1, 0 / 0, math.huge, "3" }) do
				base = bad
				helpers.assert_eq(Config.get_global_default_delay_ms(), BASE_MS, tostring(bad))
			end
			base = nil
			helpers.assert_eq(Config.get_global_default_delay_ms(), BASE_MS)
			base = 0
			helpers.assert_eq(Config.get_global_default_delay_ms(), 0)
			base = 1.0006
			helpers.assert_eq(Config.get_global_default_delay_ms(), 1001)
		end)
	end)

	helpers.it("refuses an identifier no file could carry", function()
		with_config({ files = {} }, function(Config, world)
			world.init()
			for _, case in ipairs({ { "a b" }, { "" }, { "abc", "a b" }, { "abc", 7 } }) do
				assert_defaults(Config.resolve(case[1], case[2]), Config.resolve(case[1], case[2]).priority)
				helpers.assert_eq(Config.get_toml_defaults(case[1], case[2]), { delay = BASE })
				helpers.assert_nil(Config.get_user_override(case[1], case[2]))
			end
			helpers.assert_eq(#world.errors, 8)
			helpers.assert_eq(world.reads, {})
		end)
	end)

	helpers.it("reads a category file once, and retries only a read that failed", function()
		for _, mode in ipairs({ "throw", "uncommitted", "nothing" }) do
			with_config({ files = { ["/cat/abc"] = mode } }, function(Config, world)
				world.init()
				helpers.assert_eq(Config.resolve("abc").delay, BASE, mode)
				helpers.assert_eq(#world.errors, 1)
				world.files["/cat/abc"] = file({ delay = 4 })
				helpers.assert_eq(Config.get_toml_defaults("abc").delay, 4)
				world.files["/cat/abc"] = file({ delay = 5 })
				helpers.assert_eq(Config.get_toml_defaults("abc").delay, 4)
				helpers.assert_eq(world.reads["/cat/abc"], 2)
			end)
		end
	end)

	helpers.it("remembers a category that has no file without asking again", function()
		for _, answer in ipairs({ "", 5 }) do
			local asked = 0
			with_config({ resolver = function() asked = asked + 1; return answer end }, function(Config, world)
				world.init()
				Config.resolve("abc")
				helpers.assert_eq(Config.resolve("abc", "s").delay, BASE)
				helpers.assert_eq(asked, 1)
				helpers.assert_eq(#world.errors, 0)
			end)
		end
	end)

	helpers.it("forgets the named categories only", function()
		with_config({ files = { ["/cat/abc"] = file({ delay = 4 }), ["/cat/def"] = file({ delay = 6 }) } },
			function(Config, world)
				world.init()
				local kept = Config.resolve("def")
				Config.resolve("abc")
				world.files["/cat/abc"], world.files["/cat/def"] = file({ delay = 5 }), file({ delay = 7 })
				helpers.assert_eq(Config.forget_categories({ "abc" }), true)
				helpers.assert_eq(Config.resolve("abc").delay, 5)
				local again = Config.resolve("def")
				helpers.assert_eq(again.delay, 6)
				helpers.assert_true(again ~= kept, "the memo of answers is emptied")
			end)
	end)

	helpers.it("takes a bound section's values from the file that supplies it", function()
		local sources = function(category, path)
			if category ~= "abc" or path ~= "/cat/abc" then return "nope" end
			return { { path = "/bad", sections = { "x" } }, { path = "/uncommitted", sections = { "y" } },
				{ path = "/nil", sections = { "z" } }, { path = "/bound", sections = { "rep", "plain" } },
				{ path = "/meta-less", sections = { "gone" } } }
		end
		with_config({ sources = sources, files = {
			["/cat/abc"] = file({ sections = { rep = { delay = 9 }, gone = { delay = 8 } } }),
			["/bad"] = "throw", ["/uncommitted"] = "uncommitted", ["/nil"] = "nothing",
			["/bound"] = file({ sections = { rep = { delay = 4 } } }, { sections = { rep = {}, plain = {} } }),
			["/meta-less"] = {},
		} }, function(Config, world)
			world.init()
			helpers.assert_eq(Config.resolve("abc", "rep").delay, 4)
			helpers.assert_eq(Config.resolve("abc", "gone").delay, BASE, "the bound file is the only owner")
			helpers.assert_eq(#world.errors, 3)
			helpers.assert_contains(world.errors[1], "/bad")
		end)
	end)

	helpers.it("reports a glyph the file declares and that is not one symbol", function()
		with_config({ files = { ["/cat/abc"] = file({ glyph = "long" }) } }, function(Config, world)
			world.init()
			helpers.assert_eq(Config.resolve("abc").glyph, "•")
			helpers.assert_eq(#world.warnings, 1)
			helpers.assert_contains(world.warnings[1], "Category 'abc' declares glyph = 'long'")
		end)
	end)
end)

helpers.describe("hotstrings config: extension packs", function()
	local function ext_world(extra)
		local world = { files = { ["/pack/p.toml"] = file({ delay = 2, color = "#aaaaaa", show_tooltip = false,
			priority = 33, glyph = "§", sections = { Sec = { delay = 3 } } }) },
			resolver = function(category) if category == "ext:demo:p" then return "/pack/p.toml" end end }
		for key, value in pairs(extra or {}) do world[key] = value end
		return world
	end

	helpers.it("reads the pack's own file once and the ext owner's overrides", function()
		with_config(ext_world({ overrides = '[ext.demo.sec]\npriority = 7\n' }), function(Config, world)
			world.init()
			local top = Config.resolve("ext:demo:p")
			helpers.assert_eq({ top.delay, top.color, top.show_tooltip, top.priority, top.glyph, top.has_override },
				{ 2, "#aaaaaa", false, 33, "§", false })
			local nested = Config.resolve("ext:demo:p", "Sec")
			helpers.assert_eq({ nested.delay, nested.priority, nested.has_override }, { 3, 7, true })
			helpers.assert_eq(world.reads["/pack/p.toml"], 1)
		end)
	end)

	helpers.it("gives a pack without metadata the package defaults", function()
		with_config(ext_world({ files = { ["/pack/p.toml"] = {} } }), function(Config, world)
			world.init()
			local answer = Config.resolve("ext:demo:p", "s")
			helpers.assert_eq({ answer.delay, answer.color, answer.priority, answer.glyph, answer.glyph_name_key },
				{ BASE, COLORS, 30, "•", "hs_config.cat_other" })
		end)
	end)

	helpers.it("answers defaults for a pack it cannot read or name", function()
		for _, mode in ipairs({ "throw", "uncommitted", "nothing" }) do
			with_config(ext_world({ files = { ["/pack/p.toml"] = mode } }), function(Config, world)
				world.init()
				assert_defaults(Config.resolve_ext("demo", "/pack/p.toml"), 30, COLORS)
				helpers.assert_eq(#world.errors, 1)
			end)
		end
		with_config(ext_world(), function(Config, world)
			world.init()
			assert_defaults(Config.resolve_ext("a b", "/pack/p.toml"),
				Config.resolve_ext("a b", "/pack/p.toml").priority, COLORS)
			assert_defaults(Config.resolve_ext(nil, "/pack/p.toml"),
				Config.resolve_ext(nil, "/pack/p.toml").priority, COLORS)
			assert_defaults(Config.resolve_ext("demo", "/pack/p.toml", "a b"), 30, COLORS)
			helpers.assert_eq(world.reads, {})
		end)
	end)

	helpers.it("refuses a pack group whose file cannot be named", function()
		for _, resolver in ipairs({ function() error("gone") end, function() return "" end,
			function() return 4 end }) do
			with_config({ resolver = resolver }, function(Config, world)
				world.init()
				local answer = Config.resolve("ext:demo:p")
				helpers.assert_eq(answer.delay, BASE)
				helpers.assert_nil(answer.color)
				helpers.assert_eq(#world.errors, 1)
			end)
		end
	end)

	helpers.it("reports a refused glyph under the pack's owner", function()
		with_config(ext_world({ files = { ["/pack/p.toml"] = file({ glyph = "long" }) } }), function(Config, world)
			world.init()
			Config.resolve("ext:demo:p")
			helpers.assert_contains(world.warnings[1], "Category 'ext.demo'")
		end)
	end)
end)
