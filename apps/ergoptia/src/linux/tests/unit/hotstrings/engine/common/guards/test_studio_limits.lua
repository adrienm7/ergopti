--- tests/unit/hotstrings/engine/common/guards/test_studio_limits.lua

--- ==============================================================================
--- MODULE: Studio Hotstrings Limits
--- DESCRIPTION:
--- The bound a Studio request is held to comes from one shared file: an
--- unreadable or nonsensical bound stops the answer, and the file is closed.
--- ==============================================================================

local helpers = require("tests.helpers")
local Studio = require("hotstrings.engine.studio_hotstrings")

local PATHS = "core.fs.engine.paths"

--- Reads with the limits file replaced by `content`; nil makes it unreadable.
--- @return boolean called, any first, any second, table file What the file saw.
local function read_with(content, candidates, ports)
	local Json = require("core.text.engine.json")
	local paths, open, decode = package.loaded[PATHS], io.open, Json.decode_shared
	local file = { closed = 0 }
	package.loaded[PATHS] = { shared = function() return "limits-double.json" end }
	io.open = function(path, mode)
		if path ~= "limits-double.json" then return open(path, mode) end
		if content == nil then return nil, "no such file" end
		return { read = function() return content end, close = function() file.closed = file.closed + 1 end }
	end
	Json.decode_shared = function(_, raw) return Json.decode(raw) end
	local called, first, second = pcall(Studio.read, candidates, ports or {})
	package.loaded[PATHS], io.open, Json.decode_shared = paths, open, decode
	return called, first, second, file
end

helpers.describe("common studio hotstrings: the request bound", function()
	helpers.it("holds a request to the declared bound and closes the file", function()
		local called, ok, code, file = read_with('{"max_sections":1}', { "a.b", "a.c" })
		helpers.assert_eq({ called, ok, code, file.closed }, { true, false, "hotstrings_request_invalid", 1 })
		called, ok, code = read_with('{"max_sections":1}', { "a.b" }, {
			section_enabled = function() return false end, personal_sources = function() return {} end,
			cascade_max_arrows = function() return 0 end,
			terminators = { defs = function() return {} end } })
		helpers.assert_eq({ called, ok }, { true, true })
	end)

	helpers.it("says that the limits file is unreadable", function()
		local called, err = read_with(nil, {})
		helpers.assert_eq(called, false)
		helpers.assert_contains(tostring(err), "the Studio hotstrings limits are unreadable: limits-double.json")
	end)

	helpers.it("refuses a bound that is not a positive whole number", function()
		for _, bound in ipairs({ "0", "-1", "1.5", '"3"', "null" }) do
			local called, err = read_with('{"max_sections":' .. bound .. "}", {})
			helpers.assert_eq(called, false, bound)
			helpers.assert_contains(tostring(err), "the Studio hotstrings bound is not a whole number")
		end
	end)
end)

helpers.describe("common studio hotstrings: refusal details", function()
	--- Ports with every collaborator answering emptily, one replaced.
	local function ports(overrides)
		local value = { section_enabled = function() return true end, personal_sources = function() return {} end,
			cascade_max_arrows = function() return 0 end,
			terminators = { defs = function() return {} end } }
		for key, field in pairs(overrides) do value[key] = field end
		return value
	end

	helpers.it("says that the section ids are invalid", function()
		helpers.assert_eq({ Studio.read(1, ports({})) },
			{ false, "hotstrings_request_invalid", "the section ids are invalid" })
	end)

	helpers.it("names the end character that has none", function()
		local terminators = { defs = function() return { { key = "tab", chars = {} } } end,
			enabled = function() return true end }
		helpers.assert_eq({ Studio.read({}, ports({ terminators = terminators })) },
			{ false, "hotstrings_unreadable", "the end character tab has no character" })
	end)

	helpers.it("answers unreadable when a driver reader raises a table without a code", function()
		local ok, code, detail = Studio.read({}, ports({ personal_sources = function() error({}) end }))
		helpers.assert_eq({ ok, code }, { false, "hotstrings_unreadable" })
		helpers.assert_contains(detail, "table")
	end)
end)
