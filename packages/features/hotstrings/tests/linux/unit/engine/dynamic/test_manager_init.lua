--- tests/unit/hotstrings/engine/dynamic/test_manager_init.lua

--- ==============================================================================
--- MODULE: Dynamic Manager Start (Linux)
--- DESCRIPTION:
--- What starting the manager reads, writes and registers: the magic key it
--- accepts, the personal file it creates or reads, the refused values and
--- aliases it names, and the rules each alias gives.
--- ==============================================================================

local helpers = require("tests.helpers")
local Seams = require("tests.support.hotstrings.seams")
local World = require("tests.support.hotstrings.dynamic_manager_world")
local Codec = require("core.text.engine.toml_codec")
local Engine = require("hotstrings.engine.dynamic.core")
local Shell = require("core.process.adapters.shell_runner")
local SystemCommands = require("core.process.engine.system_commands")
local FileSystem = require("core.fs.adapters.file_system")
local Outdated = require("settings.engine.migration.outdated")

--- Replaces one field of a module for the length of `body`.
local function with_field(owner, name, value, body)
	local original = owner[name]
	owner[name] = value
	local ok, failure = pcall(body)
	owner[name] = original
	if not ok then error(failure, 0) end
end

--- The registered rules as suffix -> resolved value.
local function rules()
	local found = {}
	for _, rule in ipairs(Engine.get_rules()) do
		if rule.section == "personal_info" then found[rule.suffix] = rule.resolver() end
	end
	return found
end

--- Initializes and returns the answer with the error lines.
local function init(manager, options)
	local answer
	local lines = Seams.logs(function() answer = manager.init(options) end)
	return answer, Seams.level(lines, "error"), lines
end

local ONE_CODEPOINT = "Dynamic hotstring trigger must be exactly one valid UTF-8 codepoint."

helpers.describe("dynamic manager start", function()
	helpers.it("refuses a magic key that is not one character, and stops expanding", function()
		for _, key in ipairs({ "**", "", 5, "\255" }) do
			World.ready({}, function(manager, world)
				helpers.assert_eq(manager.is_enabled(), true)
				local answer, errors = init(manager, { trigger_char = key, personal_info_path = world.path })
				helpers.assert_eq(answer, false, tostring(key))
				helpers.assert_eq(errors, { ONE_CODEPOINT })
				helpers.assert_eq(manager.is_enabled(), false)
				helpers.assert_eq(manager.get_trigger_char(), "*")
			end)
		end
	end)

	helpers.it("refuses a declared magic key that is not one character", function()
		local Manifest = require("menu.engine.manifest_reader")
		local key = require("settings._generated.keys").KEY.HOTSTRINGS_TRIGGER_CHAR
		local declared = Manifest.default_for
		with_field(Manifest, "default_for", function(path) return path == key and "xx" or declared(path) end, function()
			World.with({ user_enabled = true, user_count = 1, user_accepts = true }, function(manager, world)
				local answer, errors = init(manager, { personal_info_path = world.path })
				helpers.assert_eq(answer, false)
				helpers.assert_eq(errors, { ONE_CODEPOINT })
				-- With the master on, the programmable hotstrings keep the module
				-- enabled: every reader still has to refuse the unusable key.
				manager.set_enabled(true)
				helpers.assert_eq(manager.is_enabled(), true)
				Engine.add_rule("ab", "date", function() return "r" end)
				helpers.assert_eq(manager.on_trigger("abxx", "xx", true, World.destination(), World.in_time(world)), false)
				helpers.assert_eq(manager.claims("abxx", true), false)
				helpers.assert_eq(manager.preview("abxx", true), nil)
				helpers.assert_eq(World.user_calls(world, "request"), {})
			end)
		end)
	end)

	helpers.it("refuses to start while a programmable cancellation is pending", function()
		World.with({}, function(manager, world)
			world.user_answers.invalidate = false
			local answer, errors = init(manager, { personal_info_path = world.path })
			helpers.assert_eq(answer, false)
			helpers.assert_eq(errors,
				{ "Dynamic initialization refused while programmable cancellation remains pending." })
			helpers.assert_eq(World.user_calls(world, "invalidate"), { { "dynamic initialization" } })
			helpers.assert_eq(World.read(world.path), nil)
		end)
	end)

	helpers.it("reads the configuration folder's personal file when no path is given", function()
		World.with({}, function(manager, world)
			World.write(world.path, World.PERSONAL)
			helpers.assert_eq(manager.init("not options"), true)
			helpers.assert_eq(manager.get_info().first_name, "Ada")
			helpers.assert_eq(manager.get_letters().n, "last_name")
			manager.get_info().first_name, manager.get_letters().n = "changed", "changed"
			helpers.assert_eq(manager.get_info().first_name, "Ada", "a copy is handed out")
			helpers.assert_eq(manager.get_letters().n, "last_name")
		end)
	end)
end)

helpers.describe("dynamic manager personal file creation", function()
	helpers.it("keeps running without the shared rule engine", function()
		World.with({ modules = { ["hotstrings.engine.dynamic.core"] = false } }, function(manager, world)
			local answer, _, lines = init(manager, { personal_info_path = world.path })
			helpers.assert_eq(answer, nil)
			helpers.assert_eq(Seams.level(lines, "warn"),
				{ "Shared dynamic_hotstrings engine not available — disabled." })
			helpers.assert_eq(manager.is_enabled(), false)
		end)
	end)

	helpers.it("writes the first-boot placeholders into a missing folder", function()
		World.with({}, function(manager, world)
			local path = world.directory .. "/new/personal_info.toml"
			local commands, run = {}, Shell.run
			local lines
			with_field(Shell, "run", function(command) commands[#commands + 1] = command; return run(command) end, function()
				local _, _, seen = init(manager, { personal_info_path = path })
				lines = seen
			end)
			helpers.assert_eq(commands,
				{ SystemCommands.path("mkdir") .. " -p -- " .. Shell.quote(world.directory .. "/new") .. " 2>/dev/null" })
			helpers.assert_eq(Seams.level(lines, "info")[1], "Writing default personal_info.toml at '" .. path .. "'…")
			local content = World.read(path)
			helpers.assert_eq(content:sub(1, 158), ("# personal_info.toml — Personal information\n"
				.. "# Auto-managed by the personal information editor.\n"
				.. "# Do not edit manually unless you know what you are doing.\n"
				.. "\n[info]\nbic = "):sub(1, 158))
			helpers.assert_contains(content, "\n\n[letters]\na = \"street_address\"\nb = \"bic\"\n")
			local Defaults = require("hotstrings.engine.personal_info.defaults")
			helpers.assert_eq(Codec.decode(content), { info = Defaults.info, letters = Defaults.letters })
			helpers.assert_eq(content:sub(-1), "\n")
		end)
	end)

	helpers.it("escapes the placeholders it writes", function()
		local defaults = { info = { first_name = 'say "hi" \\ bye' }, letters = { p = "first_name" } }
		World.with({ modules = { ["hotstrings.engine.personal_info.defaults"] = defaults } }, function(manager, world)
			init(manager, { personal_info_path = world.path })
			helpers.assert_eq(manager.get_info().first_name, 'say "hi" \\ bye')
		end)
	end)

	helpers.it("leaves an existing personal file as it is", function()
		World.with({}, function(manager, world)
			World.write(world.path, '[info]\nfirst_name = "Mine"\n')
			with_field(Shell, "run", function() error("nothing is to be created") end, function()
				helpers.assert_eq(manager.init({ personal_info_path = world.path }), true)
			end)
			helpers.assert_eq(World.read(world.path), '[info]\nfirst_name = "Mine"\n')
		end)
	end)

	helpers.it("says why the personal file could not be created", function()
		local folder = "Could not create the configuration folder for personal_info.toml — the editor has no source."
		World.with({}, function(manager, world)
			with_field(Shell, "run", function() return false end, function()
				local _, errors = init(manager, { personal_info_path = world.path })
				helpers.assert_eq(errors, { folder })
			end)
			helpers.assert_eq(World.read(world.path), nil)
			with_field(Shell, "run", function() return true end, function()
				local _, errors = init(manager, { personal_info_path = "no-folder-in-this-name.toml" })
				helpers.assert_eq(errors, { folder })
			end)
			for _, errno in ipairs({ "EEXIST", 17 }) do
				with_field(FileSystem, "write_new", function() return false, errno end, function()
					local _, errors = init(manager, { personal_info_path = world.path })
					helpers.assert_eq(errors, {}, "a concurrent writer is no failure")
				end)
			end
			with_field(FileSystem, "write_new", function() return false, "EROFS" end, function()
				local _, errors = init(manager, { personal_info_path = world.path })
				helpers.assert_eq(errors,
					{ "Could not create the default personal_info.toml (EROFS) — the editor has no source." })
			end)
		end)
	end)
end)

helpers.describe("dynamic manager personal file reading", function()
	helpers.it("disables the tags of a file it cannot read or parse, and says which", function()
		World.with({}, function(manager, world)
			local answer, errors = init(manager, { personal_info_path = world.directory })
			helpers.assert_eq(answer, true, "the dates still expand")
			local _, _, detail = require("core.text.engine.toml_codec.writer").read_classified(world.directory)
			helpers.assert_eq(errors[#errors], "personal_info.toml at '" .. world.directory .. "' is unreadable ("
				.. tostring(detail) .. ") — @-tag shortcuts disabled.")
			helpers.assert_eq(manager.get_rules_count(), 3)
			World.write(world.path, "[info\n")
			answer, errors = init(manager, { personal_info_path = world.path })
			helpers.assert_eq(errors,
				{ "personal_info.toml at '" .. world.path .. "' is malformed — @-tag shortcuts disabled." })
			helpers.assert_eq(manager.get_rules_count(), 3)
		end)
	end)

	helpers.it("reads sections that are no table as empty", function()
		World.with({}, function(manager, world)
			World.write(world.path, 'info = 3\nletters = "p"\n')
			helpers.assert_eq(manager.init({ personal_info_path = world.path }), true)
			helpers.assert_eq(manager.get_info(), {})
			helpers.assert_eq(manager.get_letters(), {})
		end)
	end)

	helpers.it("names the values its declaration refuses, by path and never by value", function()
		World.with({}, function(manager, world)
			World.write(world.path, '[info]\nfirst_name = 4\nlast_name = "B"\n[letters]\np = true\n')
			local reports = {}
			with_field(Outdated, "report_in_file", function(file, segments, detail)
				reports[#reports + 1] = { file, table.concat(segments, "."), detail }
				return true
			end, function() manager.init({ personal_info_path = world.path }) end)
			table.sort(reports, function(a, b) return a[2] < b[2] end)
			helpers.assert_eq(#reports, 2)
			helpers.assert_eq({ reports[1][1], reports[1][2], reports[2][2] },
				{ world.path, "info.first_name", "letters.p" })
			local ValueCheck = require("settings.engine.value_check")
			local refused = ValueCheck.check_value(ValueCheck.declaration(ValueCheck.KEY.PERSONAL_INFO_INFO_ANY), 4)
			helpers.assert_eq(reports[1][3], "the value is refused by its shared declaration (" .. refused.reason .. ")")
		end)
	end)

	helpers.it("registers each alias in both cases, each case setting the value's", function()
		World.ready({ personal = '[info]\nfirst_name = "Ada"\nlast_name = "byron"\ncity = "Lyon"\nzip = "a1"\n'
			.. '[letters]\np = "first_name"\nn = "last_name"\n"N" = "city"\n"1" = "zip"\n"é" = "city"\nx = "missing"\n' },
			function(manager)
				helpers.assert_eq(rules(), { ["@p"] = "Ada", ["@P"] = "ADA", ["@n"] = "byron", ["@N"] = "LYON",
					["@1"] = "a1", ["@é"] = "Lyon", ["@É"] = "LYON" })
				helpers.assert_eq(#Engine.get_rules(), 10)
				helpers.assert_eq(manager.get_rules_count(), 10)
			end)
	end)

	helpers.it("says nothing of an alias whose field is not stored", function()
		World.with({}, function(manager, world)
			World.write(world.path, '[letters]\nx = "missing"\n')
			local _, errors = init(manager, { personal_info_path = world.path })
			helpers.assert_eq(errors, {})
		end)
	end)

	helpers.it("is off until it is started", function()
		World.with({}, function(manager)
			helpers.assert_eq(manager.is_enabled(), false)
		end)
	end)
end)

helpers.describe("dynamic manager rule registration", function()
	helpers.it("stops expanding when a restart cannot register its rules", function()
		World.ready({}, function(manager, world)
			Seams.with_modules({ ["hotstrings.engine.dynamic.core"] = false }, function()
				init(manager, { personal_info_path = world.path })
			end)
			helpers.assert_eq(manager.is_enabled(), false)
		end)
		World.ready({}, function(manager, world)
			with_field(Engine, "get_rules", function() return nil end, function()
				init(manager, { personal_info_path = world.path })
			end)
			helpers.assert_eq(manager.is_enabled(), false)
		end)
	end)

	helpers.it("registers no case that is not one character", function()
		World.ready({ personal = '[info]\ncity = "Lyon"\n[letters]\n"İ" = "city"\n' }, function()
			helpers.assert_eq(rules(), { ["@İ"] = "LYON" })
		end)
	end)

	helpers.it("refuses an alias that is not one character and says why", function()
		World.with({}, function(manager, world)
			World.write(world.path, "x = 1\n")
			local decoded = { info = { city = "Lyon" }, letters = { ab = "city", [""] = "city", ["\255"] = "city" } }
			with_field(Codec, "decode", function() return decoded end, function()
				local _, errors = init(manager, { personal_info_path = world.path })
				table.sort(errors)
				helpers.assert_eq(errors, {
					"Personal alias rejected: key is not valid UTF-8.",
					"Personal alias rejected: key must be exactly one codepoint; normalization is not applied (got 0).",
					"Personal alias rejected: key must be exactly one codepoint; normalization is not applied (got 2).",
				})
			end)
			helpers.assert_eq(rules(), {})
		end)
	end)

	helpers.it("does not accumulate rules from one start to the next", function()
		World.ready({}, function(manager, world)
			local count = manager.get_rules_count()
			manager.init({ personal_info_path = world.path })
			helpers.assert_eq(manager.get_rules_count(), count)
			helpers.assert_eq(#Engine.get_rules(), count)
		end)
	end)

	helpers.it("refuses a rule set it cannot read back", function()
		World.with({}, function(manager, world)
			with_field(Engine, "get_rules", function() return nil end, function()
				local answer, errors = init(manager, { personal_info_path = world.path })
				helpers.assert_eq(answer, false)
				helpers.assert_eq(errors, { "Dynamic rule registration returned no readable rule set." })
			end)
			helpers.assert_eq(manager.is_enabled(), false)
			helpers.assert_eq(manager.get_rules_count(), 0)
		end)
	end)

	helpers.it("reports what it registered and follows the stored master", function()
		World.with({ prefs = { [World.MASTER] = false } }, function(manager, world)
			World.write(world.path, '[info]\na = "1"\nb = "2"\n')
			local answer, _, lines = init(manager, { trigger_char = "★", personal_info_path = world.path })
			helpers.assert_eq(answer, true)
			helpers.assert_eq(manager.is_enabled(), false)
			helpers.assert_eq(manager.get_trigger_char(), "★")
			helpers.assert_contains(table.concat(Seams.level(lines, "info"), "\n"),
				"Dynamic hotstrings initialised: 3 rule(s), trigger='★', info=2 field(s).")
		end)
	end)
end)
