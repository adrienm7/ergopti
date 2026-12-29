--- tests/unit/hotstrings/engine/catalogue/test_config_writes.lua

--- ==============================================================================
--- MODULE: Hotstrings Config, What a Change Writes
--- DESCRIPTION:
--- The bytes a setting leaves in the override file, what stays untouched, which
--- files are refused, the migration of old delays and the registry's delays.
--- ==============================================================================

local helpers = require("tests.helpers")

local NAME = "hotstrings.engine.catalogue.config"

local function read(path)
	local handle = io.open(path, "r")
	if not handle then return nil end
	local content = handle:read("*a")
	handle:close()
	return content
end

local function put(path, content)
	local handle = assert(io.open(path, "w"))
	handle:write(content)
	handle:close()
end

local function with_config(world, callback)
	world.path = os.tmpname()
	if world.overrides then put(world.path, world.overrides) else os.remove(world.path) end
	world.errors, world.warnings, world.writes, world.projections = {}, {}, 0, {}
	local ok, detail = pcall(helpers.with_fresh_modules, { NAME, "core.fs.adapters.file_system",
		"core.logger.engine.logger" }, function()
		local function collect(list)
			return function(_, message, ...) list[#list + 1] = string.format(message, ...) end
		end
		package.loaded["core.logger.engine.logger"] = setmetatable({ error = collect(world.errors),
			warn = collect(world.warnings) }, { __index = function() return function() end end })
		local stub = require("tests.support.file_system_write_stub")
		package.loaded["core.fs.adapters.file_system"] = {
			read_with_status = function(path)
				if world.unreadable then return nil, "error", "denied" end
				return stub.read_with_status(path)
			end,
			write_if_unchanged = function(path, content, expected)
				world.writes = world.writes + 1
				if world.before_write then world.before_write() end
				if world.refuse_write then return false end
				return stub.write_if_unchanged(path, content, expected)
			end,
		}
		local Config = require(NAME)
		local options = { override_path = world.path, toml_resolver = function() return nil end,
			base_delay = function() return world.base or 0.75 end }
		if world.project then
			options.delay_transaction = function(resolve, publish)
				world.projections[#world.projections + 1] = resolve
				if world.project == "refuse" then return false end
				if world.project == "throw" then error("registry") end
				if world.during then world.during(Config) end
				return publish()
			end
		end
		world.options = options
		world.init = function() return Config.init(options) end
		callback(Config, world)
	end)
	os.remove(world.path)
	if not ok then error(detail, 0) end
end

local HEADER = "# mine\n[__global__]\nwords = [\n  \"[rolls]\",\n]\n\n"

local unowned = {
	"[ rolls ]\n", "[Rolls]\n", 'rolls.color = "#000"\n', 'rolls = { color = "#000" }\n',
	'[rolls]\n"color" = "#000"\n', "[[rolls]]\n", "[rolls.color]\nx = 1\n", '[rolls]\nColor = "#000"\n',
	'[rolls]\ncolor.x = 1\n',
}

helpers.describe("hotstrings config: changes that once blocked the file", function()
	helpers.it("refuses a tooltip choice that is no truth value, and still saves the next change", function()
		with_config({}, function(Config, world)
			world.init()
			helpers.assert_eq(Config.set_override("rolls", nil, "show_tooltip", true), true)
			local before = read(world.path)
			for _, value in ipairs({ "[", "a\nb", "true", 1, {} }) do
				helpers.assert_eq(Config.set_override("rolls", nil, "show_tooltip", value), false, tostring(value))
				helpers.assert_eq(read(world.path), before, "nothing is written")
			end
			helpers.assert_eq(Config.get_user_override("rolls", nil), { show_tooltip = true })
			helpers.assert_eq(Config.set_override("rolls", nil, "color", "#111111"), true, "the file still takes a change")
		end)
	end)

	helpers.it("changes a category whose header carries a note, and keeps the note", function()
		for _, header in ipairs({ "[rolls] # mine", "[rolls]# mine", '[rolls.ct]  # a "note" [x]' }) do
			with_config({ overrides = header .. '\ncolor = "#111111"\n' }, function(Config, world)
				world.init()
				local section = header:find("rolls.ct", 1, true) and "ct" or nil
				helpers.assert_eq(Config.set_override("rolls", section, "color", "#222222"), true, header)
				helpers.assert_eq(read(world.path), header .. '\ncolor = "#222222"\n')
				helpers.assert_eq(Config.clear_override("rolls", section, "color"), true, header)
			end)
		end
	end)
end)

helpers.describe("hotstrings config: what a change writes", function()
	helpers.it("writes each field in its stored form under its own table", function()
		with_config({}, function(Config, world)
			world.init()
			helpers.assert_eq(Config.set_override("Rolls", "CT", "delay", 1), true)
			helpers.assert_eq(Config.set_override("rolls", nil, "delay", 0), true)
			helpers.assert_eq(Config.set_override("rolls", nil, "color", "#aBc"), true)
			helpers.assert_eq(Config.set_override("rolls", nil, "show_tooltip", false), true)
			helpers.assert_eq(Config.set_override("rolls", nil, "priority", 80), true)
			local content = read(world.path)
			local section, category = content:match("%[rolls%.ct%]\n(.-)\n\n"), content:match("%[rolls%]\n(.*)$") .. "\n"
			helpers.assert_eq(section, "delay_offset = 0.250")
			helpers.assert_contains(category, "delay_unlimited = true\n")
			helpers.assert_contains(category, 'color = "#aBc"\n')
			helpers.assert_contains(category, "show_tooltip = false\n")
			helpers.assert_contains(category, "priority = 80\n")
			helpers.assert_eq(Config.get_user_override("rolls", nil),
				{ delay = 0, color = "#aBc", show_tooltip = false, priority = 80 })
			helpers.assert_eq(Config.get_user_override("rolls", "ct"), { delay = 1.0 })
		end)
	end)

	helpers.it("replaces one delay form with the other and keeps foreign bytes", function()
		local foreign = HEADER .. "[rolls]\n# note\nunknown = 4\ndelay_offset = 0.100\n\n[other]\nkeep = 1\n"
		with_config({ overrides = foreign }, function(Config, world)
			world.init()
			helpers.assert_eq(Config.set_override("rolls", nil, "delay", 0), true)
			local content = read(world.path)
			helpers.assert_contains(content, HEADER)
			helpers.assert_contains(content, "# note\nunknown = 4\n")
			helpers.assert_contains(content, "[other]\nkeep = 1\n")
			helpers.assert_contains(content, "delay_unlimited = true")
			helpers.assert_true(not content:find("delay_offset", 1, true))
			helpers.assert_eq(Config.set_override("rolls", nil, "delay", 0.5), true)
			content = read(world.path)
			helpers.assert_contains(content, "delay_offset = -0.250")
			helpers.assert_true(not content:find("delay_unlimited", 1, true))
		end)
	end)

	helpers.it("removes a table left empty by a clear, and only the cleared field", function()
		with_config({}, function(Config, world)
			world.init()
			Config.set_override("rolls", "ct", "color", "#111111")
			Config.set_override("rolls", "ct", "priority", 3)
			Config.set_override("rolls", "ct", "delay", 1)
			Config.set_override("rolls", "ct", "show_tooltip", true)
			helpers.assert_eq(Config.clear_override("rolls", "CT", "color"), true)
			helpers.assert_eq(Config.get_user_override("rolls", "ct"),
				{ delay = 1.0, priority = 3, show_tooltip = true })
			helpers.assert_eq(Config.clear_override("rolls", "ct"), true)
			helpers.assert_nil(Config.get_user_override("rolls", "ct"))
			helpers.assert_true(not read(world.path):find("[rolls.ct]", 1, true))
		end)
	end)

	helpers.it("has nothing to write when there is nothing to clear", function()
		with_config({}, function(Config, world)
			world.init()
			helpers.assert_eq(Config.clear_override("rolls", nil, "color"), true)
			helpers.assert_eq(Config.clear_override("rolls", "ct"), true)
			helpers.assert_eq(world.writes, 0)
			helpers.assert_nil(read(world.path))
		end)
	end)

	helpers.it("removes a priority or preview by setting nothing", function()
		with_config({}, function(Config, world)
			world.init()
			Config.set_override("rolls", nil, "priority", 3)
			helpers.assert_eq(Config.set_override("rolls", nil, "priority", nil), true)
			helpers.assert_nil(Config.get_user_override("rolls"))
		end)
	end)
end)

helpers.describe("hotstrings config: what a change writes, part 2", function()
	helpers.it("refuses a field, identifier or value the file cannot hold", function()
		with_config({}, function(Config, world)
			world.init()
			local refused = { { "rolls", nil, "glyph", "x" }, { "a b", nil, "color", "#111" },
				{ "rolls", "a b", "color", "#111" }, { "rolls", nil, "color", "red" }, { "rolls", nil, "color", nil },
				{ "rolls", nil, "delay", -1 }, { "rolls", nil, "delay", nil }, { "rolls", nil, "priority", 101 },
				{ "rolls", nil, "priority", -1 }, { "rolls", nil, "priority", 1.5 } }
			for index, case in ipairs(refused) do
				helpers.assert_eq(Config.set_override(case[1], case[2], case[3], case[4]), false, "case " .. index)
			end
			helpers.assert_eq(#world.errors, #refused)
			helpers.assert_eq(Config.clear_override("a b"), false)
			helpers.assert_eq(Config.clear_override("rolls", "a b"), false)
			helpers.assert_eq(#world.errors, #refused + 2)
			helpers.assert_eq(world.writes, 0)
		end)
	end)

	for index, source in ipairs(unowned) do
		helpers.it("leaves alone a file whose rung it does not own, form " .. index, function()
			with_config({ overrides = source }, function(Config, world)
				helpers.assert_eq(world.init(), true)
				local before = Config.get_user_override("rolls", nil)
				helpers.assert_eq(Config.set_override("rolls", nil, "color", "#111111"), false)
				helpers.assert_eq(read(world.path), source)
				helpers.assert_eq(Config.get_user_override("rolls", nil), before)
				helpers.assert_eq(world.writes, 0)
				helpers.assert_contains(world.errors[#world.errors], "Override source preparation refused")
			end)
		end)
	end

	helpers.it("keeps the file and the memory when the write is refused", function()
		with_config({}, function(Config, world)
			world.init()
			world.refuse_write = true
			helpers.assert_eq(Config.set_override("rolls", nil, "color", "#111111"), false)
			helpers.assert_nil(Config.get_user_override("rolls"))
			helpers.assert_nil(read(world.path))
			world.refuse_write = false
			helpers.assert_eq(Config.reload(), true)
			helpers.assert_eq(Config.set_override("rolls", nil, "color", "#111111"), true)
			world.refuse_write = true
			helpers.assert_eq(Config.clear_override("rolls"), false)
			helpers.assert_eq(Config.get_user_override("rolls"), { color = "#111111" })
			helpers.assert_eq(Config.publication_pending(), false)
		end)
	end)

	helpers.it("takes over what another writer put there, and projects it", function()
		with_config({ project = true }, function(Config, world)
			world.init()
			world.before_write = function() put(world.path, "[sfb]\npriority = 9\n") end
			helpers.assert_eq(Config.set_override("rolls", nil, "color", "#111111"), false)
			helpers.assert_eq(Config.get_user_override("sfb"), { priority = 9 })
			helpers.assert_nil(Config.get_user_override("rolls"))
			helpers.assert_eq(read(world.path), "[sfb]\npriority = 9\n")
			world.before_write = nil
			helpers.assert_eq(Config.set_override("rolls", nil, "color", "#111111"), true)
			helpers.assert_contains(read(world.path), "priority = 9")
		end)
	end)

	helpers.it("accepts the next change after one write that failed on an unchanged file", function()
		with_config({ overrides = "[sfb]\npriority = 9\n" }, function(Config, world)
			world.init()
			world.refuse_write = true
			helpers.assert_eq(Config.set_override("rolls", nil, "color", "#111111"), false)
			helpers.assert_eq(read(world.path), "[sfb]\npriority = 9\n")
			world.refuse_write = false
			helpers.assert_eq(Config.common_autocorrection_admitted(), true)
			helpers.assert_eq(Config.set_override("rolls", nil, "color", "#111111"), true)
			helpers.assert_eq(Config.clear_override("sfb", nil, "priority"), true)
			helpers.assert_contains(read(world.path), 'color = "#111111"')
		end)
	end)
end)

helpers.describe("hotstrings config: what a change writes, part 3", function()
	helpers.it("keeps the category's values when a section without any is reset", function()
		with_config({}, function(Config, world)
			world.init()
			helpers.assert_eq(Config.set_override("rolls", nil, "color", "#111111"), true)
			helpers.assert_eq(Config.set_override("rolls", nil, "delay", 1), true)
			local before, writes = read(world.path), world.writes
			helpers.assert_nil(Config.get_user_override("rolls", "ct"))
			helpers.assert_eq(Config.clear_override("rolls", "ct", "color"), true)
			helpers.assert_eq(Config.clear_override("rolls", "ct"), true)
			helpers.assert_eq(read(world.path), before)
			helpers.assert_eq(world.writes, writes)
			helpers.assert_eq(Config.get_user_override("rolls"), { color = "#111111", delay = 1.0 })
		end)
	end)

	helpers.it("blocks later writes when what is there cannot be read or projected", function()
		for _, mode in ipairs({ "unreadable", "broken", "projection" }) do
			with_config({ project = true }, function(Config, world)
				world.init()
				world.before_write = function()
					put(world.path, mode == "broken" and "[sfb\n" or "[sfb]\npriority = 9\n")
					if mode == "unreadable" then world.unreadable = true end
					if mode == "projection" then world.project = "refuse" end
				end
				helpers.assert_eq(Config.set_override("rolls", nil, "color", "#111111"), false, mode)
				world.before_write, world.unreadable, world.project = nil, false, true
				local writes = world.writes
				helpers.assert_eq(Config.set_override("rolls", nil, "color", "#111111"), false, mode)
				helpers.assert_eq(world.writes, writes, mode)
				helpers.assert_eq(Config.common_autocorrection_admitted(), false, mode)
				helpers.assert_nil(Config.get_user_override("sfb"))
				if mode == "unreadable" then return end
				if mode == "broken" then
					helpers.assert_eq(Config.reload(), false)
					put(world.path, "[sfb]\npriority = 9\n")
				end
				helpers.assert_eq(Config.reload(), true)
				helpers.assert_eq(Config.common_autocorrection_admitted(), true)
				helpers.assert_eq(Config.set_override("rolls", nil, "color", "#111111"), true)
			end)
		end
	end)
end)

helpers.describe("hotstrings config: the registry's delays", function()
	local META = { delay = 3, sections = { s = { delay = 4 } } }

	helpers.it("projects every rung of the candidate before publishing it", function()
		with_config({ project = true }, function(Config, world)
			world.init()
			world.during = function()
				helpers.assert_nil(read(world.path), "projected before the bytes are written")
			end
			helpers.assert_eq(Config.set_override("abc", "s", "delay", 2), true)
			local resolve = world.projections[#world.projections]
			helpers.assert_eq(resolve("abc", "s", META), 2)
			helpers.assert_eq(resolve("abc", "t", META), 3)
			helpers.assert_eq(Config.common_autocorrection_admitted(), true)
		end)
	end)

	helpers.it("reads section delays, defaults and extension owners", function()
		with_config({}, function(Config, world)
			world.init()
			local resolve = Config.delay_projection({ ["ext.demo"] = { delay_offset = 0.25 },
				abc = { delay_unlimited = true }, def = { sections = { s = { legacy_delay = 7 } } } }, 1)
			helpers.assert_eq(resolve("ext:demo:p", "s", META), 1.25)
			helpers.assert_eq(resolve("abc", "s", META), 0)
			helpers.assert_eq(resolve("def", "s", META), 7)
			helpers.assert_eq(resolve("ghi", "s", META), 4)
			helpers.assert_eq(resolve("ghi", "u", { section_delays = { u = 6 } }), 6)
			helpers.assert_eq(resolve("ghi", "u", { delay = 5, sections = { u = "x" }, section_delays = { u = 6 } }), 6)
			helpers.assert_eq(resolve("ghi", "u", { delay = 5, sections = { u = {} }, section_delays = { u = 6 } }), 5)
			helpers.assert_eq(resolve("ghi", "u", { delay = -1 }), 1)
			helpers.assert_eq(resolve("rolls", "ct", META), 0.5)
			helpers.assert_eq(resolve("ext:rolls:p", "ct", META), 3, "a pack declares no bundled delay")
			helpers.assert_eq(Config.delay_projection({})("ghi", nil, {}), 0.75)
			helpers.assert_eq(Config.effective_delay({ delay_offset = 0.5 }, 1), 1.5)
			helpers.assert_eq(pcall(Config.delay_projection, nil), false)
			helpers.assert_eq(pcall(Config.parse_override_content, nil), false)
			helpers.assert_eq(Config.parse_override_content("[Abc]\npriority = 4\n").abc.priority, 4)
		end)
	end)

	helpers.it("refuses a change or a start the registry refuses", function()
		with_config({ project = "refuse" }, function(Config, world)
			helpers.assert_eq(world.init(), false)
			helpers.assert_eq(Config.set_override("rolls", nil, "color", "#111111"), false)
			helpers.assert_eq(world.writes, 0)
		end)
		for _, mode in ipairs({ "refuse", "throw" }) do
			with_config({ project = true }, function(Config, world)
				world.init()
				world.project = mode
				helpers.assert_eq(Config.set_override("rolls", nil, "color", "#111111"), false, mode)
				helpers.assert_nil(read(world.path))
				helpers.assert_nil(Config.get_user_override("rolls"))
				helpers.assert_eq(Config.publication_pending(), false)
			end)
		end
	end)

	helpers.it("admits no second change while one is being published", function()
		with_config({ project = true }, function(Config, world)
			world.init()
			local seen = {}
			world.during = function()
				world.during = nil
				seen = { pending = Config.publication_pending(), blocked = Config.terminal_admission_blocked(),
					set = Config.set_override("sfb", nil, "color", "#222222"), reload = Config.reload(),
					clear = Config.clear_override("rolls"), acquire = Config.acquire({}),
					init = Config.init(world.options), terminal = Config.capture_terminal_admission() }
			end
			helpers.assert_eq(Config.set_override("rolls", nil, "color", "#111111"), true)
			helpers.assert_eq(seen, { pending = true, blocked = true, set = false, reload = false, clear = false,
				acquire = false, init = false })
			helpers.assert_true(not read(world.path):find("sfb", 1, true))
		end)
	end)
end)

helpers.describe("hotstrings config: delays of earlier builds", function()
	local OLD = "[_global]\ndelay = 0.5\n[abc]\ndelay = 0.9\n[abc.s]\ndelay = 0\n"

	helpers.it("rewrites them as offsets once the base is known, dropping the old default", function()
		with_config({ overrides = OLD, project = true, base = 1 }, function(Config, world)
			world.init()
			helpers.assert_eq(Config.get_user_override("abc"), { delay = 0.9 })
			local before = Config.resolve("abc")
			helpers.assert_eq(Config.refresh_delays(), true)
			local content = read(world.path)
			helpers.assert_contains(content, "delay_offset = -0.100")
			helpers.assert_contains(content, "delay_unlimited = true")
			helpers.assert_true(not content:find("_global", 1, true))
			helpers.assert_eq(#world.warnings, 1)
			helpers.assert_contains(world.warnings[1], "(0.500 s)")
			helpers.assert_eq(Config.get_user_override("abc"), { delay = 0.9 })
			helpers.assert_eq(Config.get_user_override("abc", "s"), { delay = 0 })
			helpers.assert_true(Config.resolve("abc") ~= before)
			local writes = world.writes
			helpers.assert_eq(Config.refresh_delays(), true)
			helpers.assert_eq(world.writes, writes, "nothing left to migrate")
			world.base = 2
			helpers.assert_eq(Config.get_user_override("abc"), { delay = 1.9 })
		end)
	end)

	helpers.it("drops an old default that is the only old record", function()
		with_config({ overrides = "[_global]\ndelay = 0.5\n" }, function(Config, world)
			world.init()
			Config.refresh_delays()
			helpers.assert_eq(world.writes, 1)
			helpers.assert_true(not read(world.path):find("_global", 1, true))
		end)
	end)

	helpers.it("keeps them as they were when the rewrite is refused", function()
		with_config({ overrides = OLD, refuse_write = true }, function(Config, world)
			world.init()
			helpers.assert_eq(Config.refresh_delays(), true)
			helpers.assert_eq(read(world.path), OLD)
			helpers.assert_eq(Config.get_user_override("abc"), { delay = 0.9 })
			helpers.assert_contains(world.errors[#world.errors], "could not be rewritten")
		end)
	end)

	helpers.it("waits while the file is held, and reports a registry that refuses", function()
		with_config({ overrides = OLD }, function(Config, world)
			world.init()
			local owner = {}
			helpers.assert_eq(Config.acquire(owner), true)
			helpers.assert_eq(Config.refresh_delays(), true)
			helpers.assert_eq(world.writes, 0)
		end)
		with_config({ overrides = OLD, project = true }, function(Config, world)
			world.init()
			world.project = "refuse"
			helpers.assert_eq(Config.refresh_delays(), false)
			helpers.assert_eq(world.writes, 0)
		end)
		with_config({ overrides = OLD, project = true }, function(Config, world)
			world.init()
			local seen = Config.resolve("abc")
			local token = Config.capture_terminal_admission()
			local projections = #world.projections
			helpers.assert_eq(Config.refresh_delays(), true)
			helpers.assert_eq({ #world.projections, world.writes }, { projections, 0 })
			helpers.assert_true(Config.resolve("abc") == seen)
			helpers.assert_true(token.abort())
		end)
	end)
end)
