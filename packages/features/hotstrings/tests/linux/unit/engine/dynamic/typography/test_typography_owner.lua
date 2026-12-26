--- tests/unit/hotstrings/engine/dynamic/typography/test_typography_owner.lua

--- ==============================================================================
--- MODULE: Typography Settings Ownership (Linux)
--- DESCRIPTION:
--- Reading, refusing and writing config.toml's typography leaves in a private
--- folder: the diagnostics, what stays in force when the file cannot be read,
--- the layer's one start and the answers of each operation.
--- ==============================================================================

local helpers = require("tests.helpers")
local Seams = require("tests.support.hotstrings.seams")
local Paths = require("settings.engine.paths")
local Manifest = require("menu.engine.manifest_reader")
local Outdated = require("settings.engine.migration.outdated")
local Layer = require("hotstrings.engine.dynamic.typography.layer")
local Settings = require("hotstrings.engine.dynamic.typography.typography_settings")

local DEFAULTS = { active = false, apostrophe = true, quotes = true, spaces = true, ellipsis = true,
	dashes = true, language = "fr" }

--- Runs `body(path)` with config.toml in a private folder and fresh settings.
--- @param text string|nil Content; nil for no file.
local function with_config(text, body)
	local uv = require("luv")
	local directory = assert(uv.fs_mkdtemp(uv.os_tmpdir() .. "/typography-XXXXXX"))
	local path = directory .. "/config.toml"
	if text then
		local handle = assert(io.open(path, "wb"))
		handle:write(text)
		handle:close()
	end
	local original = Paths.config
	Paths.config = function(name) return directory .. "/" .. name end
	Settings._reset_for_tests()
	local ok, failure = pcall(body, path, directory)
	Settings._reset_for_tests()
	Paths.config = original
	os.execute("rm -rf '" .. directory .. "'")
	if not ok then error(failure, 0) end
end

--- The entries reported as outdated while `body` runs.
local function reports(body)
	local original, seen = Outdated.report, {}
	Outdated.report = function(segments, detail)
		seen[#seen + 1] = { table.concat(segments, "."), detail }
		return true
	end
	local ok, failure = pcall(body)
	Outdated.report = original
	if not ok then error(failure, 0) end
	return seen
end

local function write(path, text)
	local handle = assert(io.open(path, "wb"))
	handle:write(text)
	handle:close()
end

helpers.describe("typography settings ownership", function()
	helpers.it("lists the manifest's languages and fails without them", function()
		helpers.assert_eq(Settings.languages(),
			Manifest.find_entry_by_path("hotstrings.typography.language").enum_values)
		local original = Manifest.find_entry_by_path
		Manifest.find_entry_by_path = function() return nil end
		local ok, failure = pcall(Settings.languages)
		Manifest.find_entry_by_path = original
		helpers.assert_eq(ok, false)
		helpers.assert_contains(failure, ": the manifest lacks the typography language")
	end)

	helpers.it("reads each stored leaf, a language included", function()
		with_config('[hotstrings.typography]\nactive = true\napostrophe = false\nquotes = false\n'
			.. 'spaces = false\nellipsis = false\ndashes = false\nlanguage = "en"\n', function()
			local seen = reports(function()
				helpers.assert_eq(Settings.current(), { active = true, apostrophe = false, quotes = false,
					spaces = false, ellipsis = false, dashes = false, language = "en" })
			end)
			helpers.assert_eq(seen, {})
		end)
	end)

	helpers.it("names each leaf it refuses", function()
		with_config('[hotstrings.typography]\nactive = 1\nlanguage = true\n', function()
			local seen = reports(function() helpers.assert_eq(Settings.current(), DEFAULTS) end)
			helpers.assert_eq(seen, {
				{ "hotstrings.typography.active", Outdated.REFUSED },
				{ "hotstrings.typography.language", Outdated.REFUSED },
			})
		end)
	end)

	helpers.it("names a section that is no table", function()
		for source, path in pairs({ ["hotstrings = 3\n"] = "hotstrings",
			["[hotstrings]\ntypography = \"on\"\n"] = "hotstrings.typography" }) do
			with_config(source, function()
				local seen = reports(function() helpers.assert_eq(Settings.current(), DEFAULTS) end)
				helpers.assert_eq(seen[1][1], path)
				helpers.assert_eq(#seen, 1)
			end)
		end
	end)

	helpers.it("marks for the cleanup only the leaves it keeps", function()
		local marked = {}
		reports(function()
			Settings.mark_config_reads({ hotstrings = { typography = { active = false, quotes = 4 } } }, function(...)
				marked[#marked + 1] = table.concat({ ... }, ".")
			end)
		end)
		helpers.assert_eq(marked, { "hotstrings.typography.active" })
	end)

	helpers.it("can be started as soon as it is loaded", function()
		with_config(nil, function()
			local name = "hotstrings.engine.dynamic.typography.typography_settings"
			local previous = package.loaded[name]
			package.loaded[name] = nil
			local ok, started = pcall(function() return require(name).start() end)
			package.loaded[name] = previous
			helpers.assert_true(ok, tostring(started))
			helpers.assert_eq(started, true)
		end)
	end)
end)

helpers.describe("typography settings refresh and layer", function()
	helpers.it("logs under its own name", function()
		with_config("[broken\n", function()
			local tags = Seams.tags(function() Settings.refresh("tag") end)
			local found = false
			for _, tag in ipairs(tags) do found = found or tag == "hotstrings.typography_settings" end
			helpers.assert_true(found, table.concat(tags, ", "))
		end)
	end)

	helpers.it("keeps the settings in force when the file becomes unreadable or malformed", function()
		with_config('[hotstrings.typography]\nactive = true\n', function(path)
			helpers.assert_eq(Settings.current().active, true)
			write(path, "[broken\n")
			local lines = Seams.logs(function() helpers.assert_eq(Settings.refresh("test"), false) end)
			local errors = Seams.level(lines, "error")
			helpers.assert_eq(errors[#errors]:find("Typography settings refresh (test) refused: ", 1, true), 1)
			helpers.assert_contains(errors[#errors], ": typography configuration is malformed")
			helpers.assert_eq(Settings.current().active, true)
			os.remove(path)
			os.execute("mkdir '" .. path .. "'")
			lines = Seams.logs(function() helpers.assert_eq(Settings.refresh("again"), false) end)
			errors = Seams.level(lines, "error")
			helpers.assert_contains(errors[#errors], ": typography configuration is unreadable: ")
			helpers.assert_eq(Settings.current().active, true)
		end)
	end)

	helpers.it("falls back to the defaults when the first read fails", function()
		with_config("[broken\n", function(path)
			local current
			local lines = Seams.logs(function() current = Settings.current() end)
			helpers.assert_eq(Seams.level(lines, "error")[1]:find("Typography settings refresh (first read) refused: ", 1, true), 1)
			helpers.assert_eq(current, DEFAULTS)
			write(path, '[hotstrings.typography]\nactive = true\n')
			helpers.assert_eq(Settings.current().active, false, "kept until a refresh")
			helpers.assert_eq(Settings.refresh("menu"), true)
			helpers.assert_eq(Settings.current().active, true)
		end)
	end)

	helpers.it("does not configure the layer before it is started", function()
		with_config('[hotstrings.typography]\nactive = true\n', function()
			local original, configured = Layer.configure, 0
			Layer.configure = function() configured = configured + 1; return false end
			local ok, answer = pcall(Settings.refresh, "early")
			Layer.configure = original
			helpers.assert_true(ok, tostring(answer))
			helpers.assert_eq({ answer, configured }, { true, 0 })
		end)
	end)

	helpers.it("starts the layer once on this platform and reports what it could not load", function()
		with_config('[hotstrings.typography]\nactive = true\n', function()
			local platform
			local init = Layer.init
			Layer.init = function(ports) platform = ports.platform; return init(ports) end
			local ok, started = pcall(Settings.start)
			Layer.init = init
			helpers.assert_true(ok, tostring(started))
			helpers.assert_eq(started, true)
			helpers.assert_eq(platform, "linux")
			helpers.assert_eq(Layer.is_on(), true, "the shared rules were read")
			local again, failure = pcall(function() Settings.start() end)
			helpers.assert_eq(again, false)
			helpers.assert_contains(failure, ": the typography layer is already started")
			helpers.assert_contains(failure, "test_typography_owner", "the caller is named")
			local original = Layer.configure
			Layer.configure = function() return false end
			local answered, applied = pcall(Settings.refresh, "later")
			Layer.configure = original
			helpers.assert_true(answered, tostring(applied))
			helpers.assert_eq(applied, false, "a started layer answers for the refresh")
		end)
	end)
end)

helpers.describe("typography settings writes", function()
	helpers.it("starts from the loop without stopping it", function()
		with_config(nil, function()
			local quiet = Seams.logs(function() Settings.start_or_report() end)
			helpers.assert_eq(Seams.level(quiet, "error"), {})
			local lines = Seams.logs(function() Settings.start_or_report() end)
			local errors = Seams.level(lines, "error")
			helpers.assert_eq(#errors, 1)
			helpers.assert_eq(errors[1]:find("The typography layer was not started: ", 1, true), 1)
			helpers.assert_contains(errors[1], "already started")
		end)
	end)

	helpers.it("writes a choice and applies it", function()
		with_config("", function(path)
			local refresh, reason = Settings.refresh, nil
			Settings.refresh = function(why) reason = why; return refresh(why) end
			local ok, committed = pcall(Settings.set, "dashes", false)
			Settings.refresh = refresh
			helpers.assert_true(ok, tostring(committed))
			helpers.assert_eq({ committed, reason }, { true, "menu" })
			helpers.assert_eq(Settings.current().dashes, false)
			local handle = assert(io.open(path, "rb"))
			helpers.assert_contains(handle:read("*a"), "dashes = false")
			handle:close()
		end)
	end)

	helpers.it("refuses a value the leaf cannot hold and a write that fails", function()
		with_config(nil, function()
			for name, value in pairs({ active = "yes", language = "tlh" }) do
				local ok, failure = pcall(function() Settings.set(name, value) end)
				helpers.assert_eq(ok, false, name)
				helpers.assert_contains(failure, ": typography setting " .. name .. " refuses that value")
				helpers.assert_contains(failure, "test_typography_owner")
			end
		end)
		with_config("[broken\n", function()
			local refreshes, answer = 0, nil
			local original = Settings.refresh
			Settings.refresh = function() refreshes = refreshes + 1; return true end
			local ok, failure = pcall(Seams.logs, function() answer = Settings.set("active", true) end)
			Settings.refresh = original
			helpers.assert_true(ok, tostring(failure))
			helpers.assert_eq({ answer, refreshes }, { false, 0 })
		end)
	end)
end)
