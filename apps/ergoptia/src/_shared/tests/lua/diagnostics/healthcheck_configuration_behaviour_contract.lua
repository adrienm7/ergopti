--- _shared/tests/lua/diagnostics/healthcheck_configuration_behaviour_contract.lua

--- ==============================================================================
--- TEST: Diagnostics configuration reducer, boundaries
--- DESCRIPTION:
--- What a setting value becomes in the report (never its free text), how each
--- configuration file is stated, and the probe's deadline.
--- ==============================================================================

-- Set by the entry point below, before any case is registered.
local helpers

local Configuration = require("diagnostics.engine.healthcheck.configuration")

--- One manifest entry on every platform.
local function feature(path, default, enum_values)
	return { path = path, default = default, enum_values = enum_values, platforms = { "ahk", "hs", "linux" } }
end

--- The single row a value produces against a default.
local function row(value, default, enum_values)
	return Configuration.rows({ feature("a.b", default, enum_values) }, { a = { b = value } }, "linux", 10)[1]
end

--- Registers cases of "diagnostics configuration: rows".
local function value_rendering_cases()
	helpers.it("renders booleans, numbers, enums, text lengths and list counts", function()
		helpers.assert_eq(row(true, false), { setting = "a.b", type = "boolean", value = "true" })
		helpers.assert_eq(row(false, true), { setting = "a.b", type = "boolean", value = "false" })
		helpers.assert_eq(row(12, 0).value, "12")
		helpers.assert_eq(row(-3, 0), { setting = "a.b", type = "number", value = "-3" })
		helpers.assert_eq(row(0.5, 0).value, "0.5")
		helpers.assert_eq(row(1 / 3, 0).value, "0.33333333333333")
		helpers.assert_eq(row(1e15, 0).value, "1e+15")
		helpers.assert_eq(row(999999999999999, 0).value, "999999999999999")
		helpers.assert_eq(row("on", "off", { "on", "off" }), { setting = "a.b", type = "enum", value = "on" })
		helpers.assert_eq(row("On", "off", { "on", "off" }), { setting = "a.b", type = "text", value = "2" })
		helpers.assert_eq(row("true", "x", { true, "x" }).type, "text")
		helpers.assert_eq(row("héllo€", ""), { setting = "a.b", type = "text", value = "6" })
		helpers.assert_eq(row({ "x", "y" }, {}), { setting = "a.b", type = "list", value = "2" })
		helpers.assert_eq(row({}, { "x" }).value, "0")
	end)

	helpers.it("reports no row for NaN, infinities, keyed tables or an absent key", function()
		helpers.assert_eq(row(0 / 0, 0), nil)
		helpers.assert_eq(row(math.huge, 0), nil)
		helpers.assert_eq(row(-math.huge, 0), nil)
		helpers.assert_eq(row({ k = 1 }, {}), nil)
		helpers.assert_eq(row(nil, 1), nil)
		helpers.assert_eq(row({ 1, x = 2 }, {}), nil)
	end)

	helpers.it("drops a value equal to its default, and only an equal one", function()
		helpers.assert_eq(row(true, true), nil)
		helpers.assert_eq(row(2, 2), nil)
		helpers.assert_eq(row("s", "s"), nil)
		helpers.assert_eq(row({ "a", "b" }, { "a", "b" }), nil)
		helpers.assert_eq(row({}, {}), nil)
		helpers.assert_eq(row({ "b", "a" }, { "a", "b" }).value, "2")
		helpers.assert_eq(row({ "a" }, { "a", "b" }).value, "1")
		helpers.assert_eq(row({ "a", "b", "c" }, { "a", "b" }).value, "3")
		local nested = { {} }
		helpers.assert_eq(row(nested, nested).value, "1")
		helpers.assert_eq(row("2", 2).type, "text")
	end)
end

--- Registers cases of "diagnostics configuration: rows".
local function row_selection_cases()
	helpers.it("expands a keyed default into its own settings", function()
		local rows = Configuration.rows({ feature("m", { one = 1, two = "x" }) },
			{ m = { one = 2, two = "x", other = 5 } }, "linux", 10)
		helpers.assert_eq(rows, { { setting = "m.one", type = "number", value = "2" } })
	end)

	helpers.it("reports a list where the default is a table of names, an empty one included", function()
		local features = { feature("m", { one = { deep = true } }) }
		for size, list in pairs({ [0] = {}, [2] = { "a", "b" } }) do
			helpers.assert_eq(Configuration.rows(features, { m = { one = list } }, "linux", 10),
				{ { setting = "m.one", type = "list", value = tostring(size) } })
		end
	end)

	helpers.it("keeps only this driver's platform token, sorted by setting and cut at the limit", function()
		local features = {
			{ path = "z", default = 0, platforms = { "linux" } },
			{ path = "a", default = 0, platforms = { "hs" } },
			{ path = "m", default = 0, platforms = { "ahk", "linux" } },
			{ path = "b", default = 0 },
			{ path = "c", default = 0, platforms = { "linux" } },
		}
		local document = { z = 1, a = 1, m = 1, b = 1, c = 1 }
		local function names(driver, limit)
			local out = {}
			for _, item in ipairs(Configuration.rows(features, document, driver, limit)) do out[#out + 1] = item.setting end
			return out
		end
		helpers.assert_eq(names("linux", 9), { "c", "m", "z" })
		helpers.assert_eq(names("linux", 2), { "c", "m" })
		helpers.assert_eq(names("linux", 0), {})
		helpers.assert_eq(names("macos", 9), { "a" })
		helpers.assert_eq(names("windows", 9), { "m" })
		local err = helpers.assert_throws(function() Configuration.rows(features, document, "bsd", 1) end)
		helpers.assert_eq(tostring(err):sub(-26), "unknown diagnostics driver")
		helpers.assert_eq(Configuration.rows(features, nil, "linux", 9), {})
	end)
end

--- Registers the "diagnostics configuration: rows" cases.
local function describe_rows()
	helpers.describe("diagnostics configuration: rows", function()
		value_rendering_cases()
		row_selection_cases()
	end)
end

--- A file opener over a table of id → { content | code | read_error }.
local function opener(files, log)
	return function(path, mode)
		log[#log + 1] = path .. ":" .. mode
		local file = files[path]
		if not file then return nil, "missing", 2 end
		if file.code then return nil, "denied", file.code end
		return {
			read = function(_, what)
				log[#log + 1] = "read " .. what
				if file.read_error then error("boom") end
				return file.content
			end,
			close = function() log[#log + 1] = "close " .. path end,
		}
	end
end

local function path_of(id) return "/c/" .. id end

--- Registers the "diagnostics configuration: files" cases.
local function describe_files()
	helpers.describe("diagnostics configuration: files", function()
		helpers.it("states each file in order and never opens the defaults", function()
			local log = {}
			local items, document = Configuration.read_files(
				{ "defaults", "config", "layers", "tap_hold", "gone", "noread" }, path_of,
				function(text) return { raw = text } end,
				opener({ ["/c/config"] = { content = "c" }, ["/c/layers"] = { code = 13 },
					["/c/tap_hold"] = { read_error = true }, ["/c/noread"] = {} }, log))
			helpers.assert_eq(items, {
				{ id = "defaults", state = "ok" }, { id = "config", state = "ok" }, { id = "layers", state = "unreadable" },
				{ id = "tap_hold", state = "unreadable" }, { id = "gone", state = "missing" },
				{ id = "noread", state = "unreadable" },
			})
			helpers.assert_eq(document, { raw = "c" })
			helpers.assert_eq(log, { "/c/config:rb", "read *a", "close /c/config", "/c/layers:rb", "/c/tap_hold:rb",
				"read *a", "close /c/tap_hold", "/c/gone:rb", "/c/noread:rb", "read *a", "close /c/noread" })
		end)

		helpers.it("calls a config that does not decode to a table invalid, and decodes only config", function()
			for _, decode in ipairs({ function() error("syntax") end, function() return "text" end }) do
				local items, document = Configuration.read_files({ "config" }, path_of, decode,
					opener({ ["/c/config"] = { content = "x" } }, {}))
				helpers.assert_eq(items, { { id = "config", state = "invalid" } })
				helpers.assert_eq(document, nil)
			end
			local items, document = Configuration.read_files({ "layers" }, path_of, function() error("never") end,
				opener({ ["/c/layers"] = { content = "x" } }, {}))
			helpers.assert_eq(items, { { id = "layers", state = "ok" } })
			helpers.assert_eq(document, nil)
		end)
	end)
end

local SCHEMA = { configuration = { files = { linux = { "defaults", "config" } }, max_rows = 1 },
	probes = { configuration = { timeout_ms = 100 } } }

--- A probe context whose clock answers the given instants.
local function context(instants, features)
	local index = 0
	return {
		schema = SCHEMA, driver = "linux", path_of = path_of,
		features = function() return features or { feature("x", 0), feature("y", 0) } end,
		decode = function() return { x = 1, y = 1 } end,
		open_fn = opener({ ["/c/config"] = { content = "c" } }, {}),
		clock = function() index = index + 1; return instants[index] end,
	}
end

--- Registers the "diagnostics configuration: collect, probe and complete" cases.
local function describe_collection()
	helpers.describe("diagnostics configuration: collect, probe and complete", function()
		helpers.it("collects both sections from the driver's files with the row cap", function()
			local c = context({})
			local got = Configuration.collect(SCHEMA, "linux", c.features(), path_of, c.decode, c.open_fn)
			helpers.assert_eq(got, {
				files = { items = { { id = "defaults", state = "ok" }, { id = "config", state = "ok" } } },
				settings = { items = { { setting = "x", type = "number", value = "1" } } },
			})
			local empty = Configuration.collect(SCHEMA, "linux", c.features(), path_of, c.decode, opener({}, {}))
			helpers.assert_eq(empty.settings, { items = {} })
		end)

		helpers.it("answers ok at the deadline and times out just past it, with rounded ms", function()
			local result, sections = Configuration.probe(context({ 1000, 1100 }))
			helpers.assert_eq(result, { state = "ok", cleanup = "settled", ms = 100 })
			helpers.assert_eq(sections.configuration, { items = { { setting = "x", type = "number", value = "1" } } })
			helpers.assert_eq(#sections.configuration_files.items, 2)
			result, sections = Configuration.probe(context({ 0, 100.5 }))
			helpers.assert_eq(result, { state = "timeout", detail = "deadline_expired", cleanup = "settled", ms = 101 })
			helpers.assert_eq(sections, nil)
			helpers.assert_eq(Configuration.probe(context({ 0, 2.4 })).ms, 2)
			helpers.assert_eq(Configuration.probe(context({ 0, 2.5 })).ms, 3)
		end)

		helpers.it("completes a snapshot, keeping it empty on a timeout or a raise", function()
			local snapshot = { probes = {}, sections = { other = 1 } }
			helpers.assert_eq(Configuration.complete(snapshot, context({ 0, 1 })), nil)
			helpers.assert_eq(snapshot.probes.configuration, { state = "ok", cleanup = "settled", ms = 1 })
			helpers.assert_eq(snapshot.sections.other, 1)
			helpers.assert_eq(#snapshot.sections.configuration.items, 1)
			helpers.assert_eq(#snapshot.sections.configuration_files.items, 2)

			snapshot = { probes = {}, sections = {} }
			helpers.assert_eq(Configuration.complete(snapshot, context({ 0, 500 })), nil)
			helpers.assert_eq(snapshot.probes.configuration.state, "timeout")
			helpers.assert_eq(snapshot.sections, {})

			snapshot = { probes = {}, sections = {} }
			local c = context({ 0, 1 })
			c.features = function() error("manifest broken") end
			local err = Configuration.complete(snapshot, c)
			helpers.assert_contains(err, "manifest broken")
			helpers.assert_eq(snapshot.probes.configuration, { state = "error", cleanup = "settled", ms = 0 })
			helpers.assert_eq(snapshot.sections, {})
		end)
	end)
end

--- Registers the "diagnostics configuration: real files" cases.
local function describe_real_files()
	helpers.describe("diagnostics configuration: real files", function()
		helpers.it("opens with io.open when no opener is injected", function()
			local path = os.tmpname()
			local fh = assert(io.open(path, "wb"))
			fh:write("content")
			fh:close()
			local items, document = Configuration.read_files({ "config", "layers" },
				function(id) return id == "config" and path or "/nonexistent/x" end,
				function(text) return { raw = text } end)
			os.remove(path)
			helpers.assert_eq(items, { { id = "config", state = "ok" }, { id = "layers", state = "missing" } })
			helpers.assert_eq(document, { raw = "content" })
		end)
	end)
end

return function(contract_helpers)
	helpers = contract_helpers
	describe_rows()
	describe_files()
	describe_collection()
	describe_real_files()
end
