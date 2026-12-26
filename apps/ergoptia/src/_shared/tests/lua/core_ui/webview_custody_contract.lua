--- _shared/tests/lua/core_ui/webview_custody_contract.lua

--- ==============================================================================
--- MODULE: Webview Custody Edges Contract
--- DESCRIPTION:
--- Reentrant and late answers of the native owners behind a webview: a document
--- lease, a declared title and the first words of a prediction line. Both
--- drivers replay these cases.
--- ==============================================================================

local M = {}

--- A lease owner over ports the case can hook.
local function lease_world()
	local Lease = require("core.ui.engine.webview.document_lease")
	local world = { now = 100, works = {}, refusals = {}, serial = 0 }
	local function yes() return true end
	world.owner = Lease.new({
		timeout_ms = 5000, uri = "file:///", current = yes, read_nonce = yes, challenge = yes, confirm = yes,
		read_document = function() return "file:///", false end,
		clock = function()
			local hook = world.on_clock
			world.on_clock = nil
			if hook then hook() end
			return world.now
		end,
		nonce = function()
			world.serial = world.serial + 1
			return string.format("%024d", world.serial)
		end,
		deadline = function()
			local work = { started = true, settled = false, cancellations = 0 }
			function work:is_settled() return self.settled end
			function work:on_settled(callback) self.listener = callback; return true end
			function work:cancel()
				self.cancellations = self.cancellations + 1
				if world.on_cancel then return world.on_cancel(self) end
				self.settled = true
				return true
			end
			world.works[#world.works + 1] = work
			return work
		end,
		on_refused = function(_, reason) world.refusals[#world.refusals + 1] = reason end,
	})
	return world
end

local function register_lease_cases(helpers)
	helpers.it("(webview-custody) refuses an expired load once when the clock reenters the poll", function()
		local world = lease_world()
		helpers.assert_eq(world.owner.start_load(), true)
		world.on_clock = function()
			world.now = 5100
			world.owner.poll()
		end
		world.owner.poll()
		helpers.assert_eq(world.refusals, { "deadline" })
	end)

	helpers.it("(webview-custody) cancels again at close a timer that refused while announcing its end", function()
		local world = lease_world()
		helpers.assert_eq(world.owner.start_load(), true)
		local first = world.works[1]
		world.on_cancel = function(work)
			work.settled = true
			if work == first and work.cancellations == 1 then
				work.listener()
				return false
			end
			return true
		end
		helpers.assert_eq(world.owner.start_load(), true)
		helpers.assert_eq(first.cancellations, 1)
		helpers.assert_eq(world.owner.close(), true)
		helpers.assert_eq(first.cancellations, 2, "a refused cancellation is still owed")
	end)
end

local TITLES = {
	{ name = "prepare", declaration = { title_key = "a.title", label_key = "a.label" } },
	{ name = "prepare_window_title", declaration = { title_key = "a.title", kind = "window_title" } },
	{ name = "prepare_contextual_title", suffix = " b", declaration = { title_key = "a.title", kind = "contextual_title" } },
}

local function register_title_cases(helpers)
	local Presentation = require("core.ui.engine.webview.presentation")
	helpers.it("(webview-custody) translates nothing when the locale moves while the declaration is read", function()
		for _, title in ipairs(TITLES) do
			local code, translated = "fr", {}
			local declaration = { platforms = { "hs" } }
			for key, value in pairs(title.declaration) do declaration[key] = value end
			local policy = {
				presentation_for_app = function() code = "en"; return declaration end,
				compose = function(text) return text end,
			}
			local translator = { get = function(key) translated[#translated + 1] = key; return "text" end }
			local locale = { get = function() end, current_locale = function() return code end }
			local arguments = { policy, translator, locale, "app", "view", "hs" }
			if title.suffix then arguments[#arguments + 1] = title.suffix end
			arguments[#arguments + 1] = function() return true end
			local prepared = Presentation[title.name]((table.unpack or unpack)(arguments))
			helpers.assert_nil(prepared, title.name)
			helpers.assert_eq(translated, {}, title.name)
		end
	end)
end

local function register_line_case(helpers)
	local Line = require("core.ui.engine.tooltip.llm_line")
	helpers.it("(webview-custody) keeps the space after whatever word opens a prediction line", function()
		for _, word in ipairs({ "a", "word" }) do
			local segments = Line.segments({ chunks = { { type = "equal", text = word }, { type = "equal", text = " b" } } }, true)
			helpers.assert_eq({ segments[1].text, segments[2].text }, { word, " b" }, word)
		end
	end)
end

--- @param helpers table The driver's test helpers.
function M.register(helpers)
	helpers.describe("webview custody edges", function()
		register_lease_cases(helpers)
		register_title_cases(helpers)
		register_line_case(helpers)
	end)
end

return M
