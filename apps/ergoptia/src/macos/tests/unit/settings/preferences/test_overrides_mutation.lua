--- tests/unit/settings/preferences/test_overrides_mutation.lua

--- ==============================================================================
--- MODULE: Config Overrides, Every Value And Refusal
--- DESCRIPTION:
--- Runs the loader over the real manifest, codec, projection and outdated-entry
--- owner, with only the file and the settings store doubled, and pins the
--- stored values, the marked source paths and every log line.
--- ==============================================================================

local helpers = require("tests.helpers")

local TARGET = "settings.engine.overrides"
local OWNED = {
	TARGET, "core.logger.engine.logger", "core.fs.adapters.storage", "core.fs.adapters.file_system",
	"settings.engine.migration.outdated",
}
local PATH = "/cfg/hammerspoon/config.toml"
local LOG = " config_overrides "

--- Runs one case over a scripted reader and a recorded settings store.
local function with_overrides(body)
	helpers.with_fresh_modules(OWNED, function()
		local f = { lines = {}, stored = {}, order = {}, cells = {} }
		local logger = helpers.make_logger_stub()
		for _, level in ipairs({ "debug", "start", "success", "warn", "error" }) do
			logger[level] = function(tag, message, ...)
				f.lines[#f.lines + 1] = level .. " " .. tag .. " " .. string.format(message, ...)
			end
		end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.fs.adapters.storage"] = {
			set = function(key, value)
				f.order[#f.order + 1] = key
				if f.refuse == key then return f.refusal end
				f.stored[key] = value
				return true
			end,
			get = function(key) return f.cells[key] end,
		}
		package.loaded["core.fs.adapters.file_system"] = { read_with_status = function(path, on_error)
			helpers.assert_eq(path, PATH)
			return f.reader(on_error)
		end }
		f.overrides = require(TARGET)
		function f.source(text) f.reader = function() return text, "ok" end end
		--- Applies with a fresh observation.
		function f.apply()
			f.lines, f.stored, f.order = {}, {}, {}
			return f.overrides.apply(PATH)
		end
		body(f)
	end)
end

helpers.describe("config overrides scalar corpus", function()
	helpers.it("coerces exactly the spellings of the shared override dialect", function()
		with_overrides(function(f)
			local coerce = f.overrides.coerce
			for raw, expected in pairs({
				[" True "] = true, FALSE = false, ["12"] = 12, ["-12"] = -12, ["1.5"] = 1.5, ["-1.5"] = -1.5,
				['"text"'] = "text", ['""'] = "", ['"a\\\\b"'] = "a\\b", ['"a\\"b"'] = 'a"b', ['"a\\nb"'] = "a\nb",
				['"a\\tb"'] = "a\tb", bare = "bare", ["1.5.2"] = "1.5.2", ["x1"] = "x1", ["1x"] = "1x", [".5"] = ".5",
				['"open'] = '"open', ['open"'] = 'open"', ["1."] = "1.", ["true1"] = "true1",
			}) do
				helpers.assert_eq(coerce(raw), expected, raw)
			end
			helpers.assert_eq(select("#", coerce('"text"')), 1, "no substitution count leaks")
		end)
	end)
end)

local function register_loader_writes()
	helpers.it("stores each scalar row in key order and brackets the pass with its count", function()
		with_overrides(function(f)
			f.source('[script]\nlog_level = "DEBUG"\nalpha = 1\nnested = [1]\nzeta = false\n[other]\nkey = 2\n')
			helpers.assert_eq(f.apply(), 3)
			helpers.assert_eq(f.stored, { alpha = 1, log_level = "DEBUG", zeta = false })
			helpers.assert_eq(f.order, { "alpha", "log_level", "zeta" })
			helpers.assert_eq(f.lines, {
				"start" .. LOG .. "Applying user overrides from '" .. PATH .. "'…",
				"debug" .. LOG .. "Override [script].alpha = 1.",
				"debug" .. LOG .. "Override [script].log_level = DEBUG.",
				"warn" .. LOG .. "Ignoring non-scalar override in [script].",
				"debug" .. LOG .. "Override [script].zeta = false.",
				"success" .. LOG .. "User overrides applied (3 value(s)).",
			})
		end)
	end)

	helpers.it("counts only acknowledged writes and names the refused one", function()
		for _, refusal in ipairs({ false, "stored" }) do
			with_overrides(function(f)
				f.refuse, f.refusal = "alpha", refusal
				f.source("[script]\nalpha = 1\nbeta = 2\n")
				helpers.assert_eq(f.apply(), 1)
				helpers.assert_eq(f.stored, { beta = 2 })
				helpers.assert_eq(f.lines[2], "error" .. LOG .. "Override [script].alpha could not be persisted.")
				helpers.assert_eq(f.lines[4], "success" .. LOG .. "User overrides applied (1 value(s)).")
			end)
		end
	end)

	helpers.it("reads nothing without a path", function()
		with_overrides(function(f)
			for _, path in ipairs({ "", 7, false }) do helpers.assert_eq(f.overrides.apply(path), 0) end
			helpers.assert_eq(f.lines, {})
		end)
	end)
end

local function register_loader_refusals()
	helpers.it("treats a proven absence as no override and every other read as an error", function()
		with_overrides(function(f)
			f.reader = function() return nil, "absent" end
			helpers.assert_eq(f.apply(), 0)
			helpers.assert_eq(f.lines, { "debug" .. LOG .. "config.toml not found at '" .. PATH .. "' — skipping overrides." })
			local valid = "[script]\nalpha = 1\n"
			for _, case in ipairs({
				{ function() error("adapter raised") end, "classified reader raised" },
				{ function(on_error) on_error("close"); return valid, "ok" end, "classified close failure" },
				{ function(on_error) on_error(7); return valid, "ok" end, "classified invalid diagnostic receipt failure" },
				{ function(on_error) on_error("open"); return nil, "absent" end, "classified open failure" },
				{ function() return valid, "absent" end, "classified read did not commit" },
				{ function() return valid, "error" end, "classified read did not commit" },
				{ function() return nil, "ok" end, "classified read did not commit" },
				{ function() return nil, "error" end, "classified read did not commit" },
			}) do
				f.reader = case[1]
				helpers.assert_eq(f.apply(), 0)
				helpers.assert_eq(f.lines, { "error" .. LOG .. "config.toml read did not commit for '" .. PATH .. "': " .. case[2] .. "." })
				helpers.assert_eq(f.order, {})
			end
		end)
	end)

	helpers.it("applies nothing from a document that is not a table of settings", function()
		with_overrides(function(f)
			local invalid = "error" .. LOG .. "config.toml is invalid; no overrides were applied from '" .. PATH .. "'."
			f.source("script = [broken")
			helpers.assert_eq(f.apply(), 0)
			helpers.assert_eq(f.lines, { invalid })
			local Codec, Projection = require("core.text.engine.toml.codec"), require("settings.engine.scope.script_override_projection")
			local decode, prepare = Codec.decode, Projection.prepare
			local ok, err = pcall(function()
				f.source("[script]\nalpha = 1\n")
				for _, answer in ipairs({ function() error("codec raised") end, function() return "text" end }) do
					Codec.decode = answer
					helpers.assert_eq(f.apply(), 0)
					helpers.assert_eq(f.lines, { invalid })
				end
				Codec.decode = decode
				Projection.prepare = function() return nil, "no projection" end
				helpers.assert_eq(f.apply(), 0)
				helpers.assert_eq(f.lines, {
					"error" .. LOG .. "config.toml overrides cannot be projected; none was applied: no projection.",
				})
				f.overrides.mark_config_reads({}, function() error("no row to mark") end)
			end)
			Codec.decode, Projection.prepare = decode, prepare
			if not ok then error(err, 0) end
		end)
	end)
end

helpers.describe("config overrides loader", function()
	register_loader_writes()
	register_loader_refusals()
end)

local function register_admitted_rows()
	helpers.it("reports an undeclared log level by its source path and stores the rest", function()
		with_overrides(function(f)
			f.source('[script]\nlog_level = "LOUD"\nzeta = 1\n')
			helpers.assert_eq(f.apply(), 1)
			helpers.assert_eq(f.stored, { zeta = 1 })
			helpers.assert_contains(f.lines[2],
				"Outdated configuration entry 'script.log_level' ignored (the value is not a declared log level)")
			helpers.assert_eq(#f.lines, 4)
		end)
	end)

	helpers.it("marks only the rows the projection consumes", function()
		with_overrides(function(f)
			local marks = {}
			f.overrides.mark_config_reads({ script = { log_level = "LOUD", alpha = 1, nested = {} }, other = { key = 1 } },
				function(...) marks[#marks + 1] = { ... } end)
			helpers.assert_eq(marks, { { "script", "alpha" } })
			helpers.assert_eq(#f.lines, 1, "the refused level is reported once")
			f.overrides.mark_config_reads({ script = { log_level = "INFO" } }, function(...) marks[#marks + 1] = { ... } end)
			helpers.assert_eq(marks[2], { "script", "log_level" })
			f.overrides.mark_config_reads("not a document", function() error("nothing to mark") end)
		end)
	end)

	helpers.it("admits a row of another section or key without a catalogue", function()
		with_overrides(function(f)
			local Projection = require("settings.engine.scope.script_override_projection")
			local prepare = Projection.prepare
			-- The projection owns every [script] scalar; a later section or a
			-- positional key must not reach the log-level catalogue.
			Projection.prepare = function()
				return {
					{ section = "other", key = "log_level", path = { "log_level" }, value = "LOUD", accepted = true },
					{ section = "script", key = 1, path = { 1 }, value = "LOUD", accepted = true },
				}
			end
			local ok, err = pcall(function()
				f.source("[script]\n")
				helpers.assert_eq(f.apply(), 2)
				helpers.assert_eq(f.stored, { log_level = "LOUD", [1] = "LOUD" })
			end)
			Projection.prepare = prepare
			if not ok then error(err, 0) end
		end)
	end)
end

local function register_native_reads()
	helpers.it("reads a declared native setting only while its value fits", function()
		with_overrides(function(f)
			local path = require("settings._generated.keys").KEY.LLM_ENABLED
			helpers.assert_nil(f.overrides.read_native_value(path))
			for _, value in ipairs({ true, false }) do
				f.cells[path] = value
				helpers.assert_eq(f.overrides.read_native_value(path), value)
			end
			helpers.assert_eq(f.lines, {})
			f.cells[path] = "on"
			helpers.assert_nil(f.overrides.read_native_value(path))
			helpers.assert_eq(#f.lines, 1)
			helpers.assert_contains(f.lines[1], "Outdated entry '\"" .. path .. "\"' in 'hs.settings' ignored (the value is not a boolean)")
			local ok, err = pcall(f.overrides.read_native_value, "no.such.setting")
			helpers.assert_eq(ok, false)
			helpers.assert_contains(err, "native setting has no published declaration: no.such.setting")
		end)
	end)

	helpers.it("reads the declaration as this driver's own", function()
		with_overrides(function(f)
			local Manifest = require("menu.engine.manifest_reader")
			local find = Manifest.find_declared_entry_by_path
			local ok, err = pcall(function()
				f.cells.probe = 1
				Manifest.find_declared_entry_by_path = function() return { type = "number", platforms = { "ahk", "hs" } } end
				helpers.assert_eq(f.overrides.read_native_value("probe"), 1)
				Manifest.find_declared_entry_by_path = function() return { type = "number", platforms = { "ahk" } } end
				helpers.assert_nil(f.overrides.read_native_value("probe"))
				helpers.assert_contains(f.lines[1], "this driver has no such setting")
			end)
			Manifest.find_declared_entry_by_path = find
			if not ok then error(err, 0) end
		end)
	end)
end

helpers.describe("config overrides catalogue admission", function()
	register_admitted_rows()
	register_native_reads()
end)
