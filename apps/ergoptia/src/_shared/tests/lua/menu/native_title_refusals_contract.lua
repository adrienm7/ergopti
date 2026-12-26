--- _shared/tests/lua/menu/native_title_refusals_contract.lua

--- ==============================================================================
--- MODULE: Declared Native Title Refusals Contract
--- DESCRIPTION:
--- A declaration reader that raises gets no title, whatever it raised, and a
--- receiver keeps no receipt its caller dropped. Both drivers replay it against
--- the one shared body, each with its own platform tag.
--- ==============================================================================

local M = {}

local function shared_core()
	return require("menu.engine.native_presentation_core")
end

--- A declared dialog title for the macOS and Linux drivers.
local function declaration()
	return { kind = "dialog", title_key = "a.title", platforms = { "hs", "linux" } }
end

--- Prepares a title through a lookup owned by the test.
local function prepare(platform, lookup)
	local translator = { get = function() return "Titre" end }
	local locale = { get = function() end, current_locale = function() return "fr" end }
	return shared_core().prepare({ native_presentation = lookup }, translator, locale, "quit", "dialog", platform,
		function() return true end)
end

--- Runs body with a receiver over doubled owners registered where it checks them.
local function with_receiver(platform, body)
	local names = {
		"core.ui.engine.window_titles", "menu.engine.native_presentation_core",
		"test.native_title.i18n", "test.native_title.locale", "test.native_title.core", "test.native_title.receiver",
	}
	local previous = {}
	for _, name in ipairs(names) do previous[name] = package.loaded[name] end
	local i18n = { get = function() return "Titre" end }
	local locale = { get = function() end, current_locale = function() return "fr" end }
	local core_owner = { get = function() end, current_locale = function() end }
	package.loaded[names[1]] = { native_presentation = declaration }
	package.loaded[names[2]] = shared_core()
	package.loaded[names[3]], package.loaded[names[4]], package.loaded[names[5]] = i18n, locale, core_owner
	local ok, failure = pcall(function()
		local receiver = shared_core().receiver({ platform = platform, name = names[6],
			i18n = { name = names[3], module = i18n }, locale = { name = names[4], module = locale },
			core = { name = names[5], module = core_owner } })
		package.loaded[names[6]] = receiver
		body(receiver)
	end)
	for _, name in ipairs(names) do package.loaded[name] = previous[name] end
	if not ok then error(failure, 0) end
end

--- Registers the refusals in the actual driver suites.
--- @param helpers table The registered driver assertion owner.
--- @param platform string The driver's platform tag, "hs" or "linux".
function M.register(helpers, platform)
	helpers.describe("a declared native title is refused", function()
		helpers.it("when the first reading raises, even with a whole declaration", function()
			local calls = 0
			helpers.assert_nil(prepare(platform, function()
				calls = calls + 1
				if calls == 1 then error(declaration()) end
				return declaration()
			end))
		end)

		helpers.it("once a later reading raises, even with a whole declaration", function()
			local raising = false
			local prepared = prepare(platform, function()
				if raising then error(declaration()) end
				return declaration()
			end)
			helpers.assert_eq(prepared.current(), true)
			raising = true
			helpers.assert_eq(prepared.current(), false)
		end)

		helpers.it("and a receipt nobody holds is released by the receiver", function()
			with_receiver(platform, function(receiver)
				local watched = setmetatable({}, { __mode = "v" })
				watched[1] = receiver.prepare("quit", "dialog")
				helpers.assert_not_nil(watched[1])
				helpers.assert_eq(receiver.title(watched[1]), "Titre")
				collectgarbage("collect")
				collectgarbage("collect")
				helpers.assert_nil(watched[1])
			end)
		end)
	end)
end

return M
