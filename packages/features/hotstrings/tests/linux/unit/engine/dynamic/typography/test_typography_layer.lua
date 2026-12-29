--- tests/unit/hotstrings/engine/dynamic/typography/test_typography_layer.lua

--- ==============================================================================
--- MODULE: Typography Layer And Menu Rows
--- DESCRIPTION:
--- The layer's lifecycle, its fail-closed application gate and the rows the
--- menu draws for its switches and languages.
--- ==============================================================================

local helpers = require("tests.helpers")
local Layer = require("hotstrings.engine.dynamic.typography.layer")
local Rows = require("hotstrings.engine.dynamic.typography.rows")

local S = "\194\160"
local reads = {}

local function read_shared(path)
	reads[#reads + 1] = path
	local handle = assert(io.open(helpers.driver_root() .. "/../_shared/" .. path, "rb"))
	local text = handle:read("*a")
	handle:close()
	return text
end

local SETTINGS = { active = true, language = "fr", apostrophe = true, quotes = true, spaces = true,
	ellipsis = true, dashes = true }

--- A fresh layer for one case, released afterwards whatever the case did.
local function case(name, body, platform)
	helpers.it(name, function()
		Layer._reset_for_tests()
		reads = {}
		local ok, failure = pcall(function()
			if platform ~= false then Layer.init({ platform = platform or "linux", read_shared = read_shared }) end
			body()
		end)
		Layer._reset_for_tests()
		if not ok then error(failure, 0) end
	end)
end

--- Types `char` after `before` in the application `app`.
local function typed(char, before, app)
	return Layer.typed(char, { before = function() return before end, before_is_empty = before == "",
		start_known = true, application = function() return app end })
end

local function refusal(action)
	local ok, failure = pcall(action)
	helpers.assert_eq(ok, false)
	return tostring(failure)
end

helpers.describe("typography layer: lifecycle", function()
	case("needs its ports, once", function()
		for _, ports in ipairs({ "x", {}, { platform = "linux" }, { read_shared = read_shared },
			{ platform = 1, read_shared = read_shared }, { platform = "linux", read_shared = "x" } }) do
			helpers.assert_contains(refusal(function() Layer.init(ports) end), "needs its platform")
		end
		helpers.assert_contains(refusal(function() Layer.init(nil) end), "needs its platform")
		helpers.assert_contains(refusal(function() Layer.configure(SETTINGS) end), "configure before init")
		Layer.init({ platform = "linux", read_shared = read_shared })
		helpers.assert_contains(refusal(function()
			Layer.init({ platform = "linux", read_shared = read_shared })
		end), "init called twice")
	end, false)

	case("stays off unless the switch is true, without reading anything", function()
		for _, active in ipairs({ false, "yes" }) do
			helpers.assert_eq(Layer.configure({ active = active, language = "fr" }), true)
			helpers.assert_eq(Layer.is_on(), false)
		end
		helpers.assert_eq(#reads, 0)
		helpers.assert_nil(typed("'", "l", "gedit"))
		Layer.hold("x")
		Layer.undone("x")
		Layer.forget()
	end)

	case("turns on and off, reading the rules once", function()
		helpers.assert_eq(Layer.configure(SETTINGS), true)
		helpers.assert_eq(Layer.is_on(), true)
		helpers.assert_eq(Layer.configure({ active = false }), true)
		helpers.assert_eq(Layer.is_on(), false)
		helpers.assert_nil(typed("'", "l", "gedit"))
		helpers.assert_eq(Layer.configure(SETTINGS), true)
		helpers.assert_eq(#reads, 2)
	end)

	case("stays off when the rules cannot be read or applied", function()
		helpers.assert_eq(Layer.configure(SETTINGS), true)
		helpers.assert_eq(Layer.configure({ active = true, language = "xx" }), false)
		helpers.assert_eq(Layer.is_on(), false)
		Layer._reset_for_tests()
		Layer.init({ platform = "linux", read_shared = function() return nil end })
		helpers.assert_eq(Layer.configure(SETTINGS), false)
		helpers.assert_eq(Layer.is_on(), false)
		Layer._reset_for_tests()
		Layer.init({ platform = "linux", read_shared = function() return "not json" end })
		helpers.assert_eq(Layer.configure(SETTINGS), false)
	end)
end)

helpers.describe("typography layer: typing", function()
	case("answers only in a known application that admits prose", function()
		Layer.configure(SETTINGS)
		helpers.assert_eq(typed("'", "l", "gedit").insert, "’")
		for _, app in ipairs({ "", 3, "org.remmina.Remmina", "gnome-terminal" }) do
			helpers.assert_nil(typed("'", "l", app), tostring(app))
		end
		helpers.assert_nil(typed("'", "l", nil))
		helpers.assert_eq(typed("'", "l", "Terminal").insert, "’", "a macOS name is not a Linux one")
	end)

	case("reads the lists of its own platform", function()
		Layer.configure(SETTINGS)
		helpers.assert_nil(typed("'", "l", "Terminal"))
		helpers.assert_nil(typed("'", "l", "AnyDesk"))
		helpers.assert_eq(typed("'", "l", "gnome-terminal").insert, "’")
	end, "macos")

	case("forgets the text of an application it refuses", function()
		Layer.configure(SETTINGS)
		Layer.hold("« mot")
		helpers.assert_nil(typed('"', "x", "gnome-terminal"))
		helpers.assert_nil(typed('"', "x", "gedit"), "the quotation held is forgotten")
	end)

	case("says when an edit ends on a no-break space", function()
		Layer.configure(SETTINGS)
		local quote = typed('"', "", "gedit")
		helpers.assert_eq(quote.insert, "«" .. S)
		helpers.assert_eq(quote.opens_word, true)
		helpers.assert_eq(typed("'", "l", "gedit").opens_word, false)
		helpers.assert_eq(typed("»", "mot", "gedit").opens_word, false, "the space is not last")
	end)

	case("passes the held text and the undos to the rules", function()
		Layer.configure(SETTINGS)
		Layer.hold("« mot")
		helpers.assert_eq(typed('"', "s", "gedit").insert, S .. "»")
		Layer.forget()
		helpers.assert_nil(typed('"', "s", "gedit"))
		local edit = typed("?", "mot", "gedit")
		Layer.undone(edit.erase)
		helpers.assert_nil(typed("?", "mot", "gedit"))
	end)
end)

helpers.describe("typography menu rows", function()
	local function options(settings, writes)
		return { t = function(key)
				if key == "common.label_value" then return "{1} : {2}" end
				return "T " .. key
			end,
			settings = settings, set = function(name, value) writes[#writes + 1] = { name, value }; return "answer" end,
			languages = { "fr", "en" }, label = function(code) return "L " .. code end,
			name = function(code) return "N " .. code end }
	end

	helpers.it("draws one row per switch and writes the opposite value", function()
		local writes = {}
		local rows = Rows.feature_rows(options({ active = true, quotes = "yes" }, writes))
		local count = 0
		for _ in pairs(rows) do count = count + 1 end
		helpers.assert_eq(count, #Layer.SWITCHES)
		helpers.assert_eq(table.concat(Layer.SWITCHES, " "), "active apostrophe quotes spaces ellipsis dashes")
		local active = rows["hotstrings.typography.active"]()
		helpers.assert_eq(active.label, "T menu.hotstrings.typography.active")
		helpers.assert_eq(active.checked, true)
		helpers.assert_eq(active.action(), "answer")
		local quotes = rows["hotstrings.typography.quotes"]()
		helpers.assert_eq(quotes.checked, false)
		quotes.action()
		helpers.assert_eq(writes[1][1], "active")
		helpers.assert_eq(writes[1][2], false)
		helpers.assert_eq(writes[2][1], "quotes")
		helpers.assert_eq(writes[2][2], true)
	end)

	helpers.it("lists the languages under the one in force", function()
		local writes = {}
		local rows = Rows.language_rows(options({ language = "en" }, writes))
		helpers.assert_eq(#rows, 1)
		helpers.assert_eq(rows[1].label, "T menu.hotstrings.typography.language : N en")
		helpers.assert_eq(#rows[1].items, 2)
		helpers.assert_eq(rows[1].items[1].label, "L fr")
		helpers.assert_eq(rows[1].items[1].checked, false)
		helpers.assert_eq(rows[1].items[2].checked, true)
		helpers.assert_eq(rows[1].items[1].action(), "answer")
		helpers.assert_eq(writes[1][1], "language")
		helpers.assert_eq(writes[1][2], "fr")
	end)
end)

--- Runs `body` and returns the lines it logged, each with its level and tag.
local function journal(body)
	local Logger = require("core.logger.engine.shim")
	local lines, kept = {}, {}
	for _, level in ipairs({ "debug", "info", "error" }) do
		kept[level] = Logger[level]
		Logger[level] = function(tag, fmt, ...)
			lines[#lines + 1] = level .. " " .. tag .. " " .. string.format(fmt, ...)
		end
	end
	local ok, failure = pcall(body)
	for level, original in pairs(kept) do Logger[level] = original end
	if not ok then error(failure, 0) end
	return lines
end

helpers.describe("typography layer: the journal", function()
	case("tells the lifecycle and the kind of an edit, never the text", function()
		local lines = journal(function()
			Layer.init({ platform = "linux", read_shared = read_shared })
			Layer.configure({ active = false })
			Layer.configure(SETTINGS)
			typed("'", "motsecret l", "gedit")
		end)
		helpers.assert_eq(#lines, 4)
		for index, expected in ipairs({ { "debug", "Typography layer initialised" }, { "debug", "is off" },
			{ "info", "is on (fr rules)" }, { "debug", "Edit (apostrophe)" } }) do
			helpers.assert_contains(lines[index], expected[1] .. " hotstrings.typography ")
			helpers.assert_contains(lines[index], expected[2])
		end
		helpers.assert_nil(table.concat(lines, "\n"):find("motsecret", 1, true))
	end, false)

	case("says which file was unreadable or was no JSON", function()
		for _, broken in ipairs({ { nil, "typography.json is unreadable" },
			{ "not json", "typography.json is not JSON" } }) do
			Layer._reset_for_tests()
			local lines = journal(function()
				Layer.init({ platform = "linux", read_shared = function() return broken[1] end })
				Layer.configure(SETTINGS)
			end)
			helpers.assert_contains(lines[#lines], "error hotstrings.typography ")
			helpers.assert_contains(lines[#lines], broken[2])
		end
	end, false)

	case("points a refused call at the line that made it", function()
		local function refused_here(action)
			local ok, failure = pcall(action)
			helpers.assert_eq(ok, false)
			local line = debug.getinfo(action, "S").linedefined
			helpers.assert_contains(tostring(failure), "test_typography_layer.lua:" .. line .. ":")
		end
		refused_here(function() Layer.configure(SETTINGS) end)
		refused_here(function() Layer.init({}) end)
		Layer.init({ platform = "linux", read_shared = read_shared })
		refused_here(function() Layer.init({ platform = "linux", read_shared = read_shared }) end)
	end, false)
end)
