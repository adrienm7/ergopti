--- tests/unit/ai/engine/ollama/test_local_model_offer_currency.lua

--- ==============================================================================
--- MODULE: Local Model Offer Consent Currency Tests
--- DESCRIPTION:
--- Retires the service, the requester, the endpoint, the API or the installer
--- at each point of a download request: nothing is downloaded or reported as
--- accepted on behalf of an owner that is no longer the captured one.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.local_model_offer_fixture")

local MODEL = "qwen2.5:7b"

--- Counts the service fence reads of one accepted download, then of each stage.
local function reads_of_an_accepted_download()
	local total, before_install
	Fixture.run(function(Offer, world)
		world.on_install = function() before_install = world.service_calls; return true end
		helpers.assert_true(Offer.install(MODEL))
		total = world.service_calls
	end)
	return total, before_install
end

local TOTAL, BEFORE_INSTALL = reads_of_an_accepted_download()

--- Applies `retire` at the nth service fence read and requires a refusal.
--- @param retire function Receives (Offer, world); returns the fence answer.
local function refused_at_every_read(retire)
	for index = 1, TOTAL do
		Fixture.run(function(Offer, world)
			world.service_answer = function(call)
				if call == index then return retire(Offer, world) end
				return true
			end
			helpers.assert_eq(Offer.install(MODEL), false, "read " .. index)
			helpers.assert_eq(#world.installs, index > BEFORE_INSTALL and 1 or 0, "read " .. index)
		end)
	end
end

helpers.describe("Local model download owner currency", function()
	helpers.it("accepts a download whose owner stays current, with several fence reads around it", function()
		helpers.assert_true(BEFORE_INSTALL >= 2 and TOTAL > BEFORE_INSTALL)
	end)

	helpers.it("refuses when the service fence answers false at any single read", function()
		refused_at_every_read(function() return false end)
	end)

	helpers.it("refuses a truthy fence answer that is not true at any single read", function()
		refused_at_every_read(function() return "yes" end)
	end)

	helpers.it("refuses when the service fence raises at any single read", function()
		refused_at_every_read(function() error("retired") end)
	end)

	for _, case in ipairs({
		{ "the same installer is registered again", function(Offer, world) Offer.set_installer(world.installer) end },
		{ "the offer owner is reset", function(Offer) Offer.reset() end },
		{ "the API module is replaced", function(_, world)
			package.loaded["ai.engine.api.ollama"] = { get_base_url = world.api.get_base_url,
				capture_service_owner = world.api.capture_service_owner }
		end },
		{ "the endpoint reader is replaced", function(_, world)
			local read = world.api.get_base_url
			world.api.get_base_url = function() return read() end
		end },
		{ "the service reader is replaced", function(_, world)
			local capture = world.api.capture_service_owner
			world.api.capture_service_owner = function() return capture() end
		end },
	}) do
		helpers.it("refuses when " .. case[1] .. " at any read before the last fence", function()
			-- The last read is the closing fence: only the service can retire there
			for index = 1, TOTAL - 1 do
				Fixture.run(function(Offer, world)
					world.service_answer = function(call)
						if call == index then case[2](Offer, world) end
						return true
					end
					helpers.assert_eq(Offer.install(MODEL), false, "read " .. index)
					if index < BEFORE_INSTALL then helpers.assert_eq(#world.installs, 0, "read " .. index) end
				end)
			end
		end)
	end
end)

helpers.describe("Local model download refused endpoints and requesters", function()
	helpers.it("refuses a consent given for another endpoint", function()
		Fixture.run(function(Offer, world)
			world.on_dialog = function() world.origin = "http://127.0.0.1:11999" end
			helpers.assert_eq(Offer.offer(MODEL), false)
			helpers.assert_eq(#world.installs, 0)
			helpers.assert_true(world.logged("warn", "consent expired"))
		end)
	end)

	helpers.it("acquires no endpoint once the service is retired or the requester is gone", function()
		Fixture.run(function(Offer, world)
			world.service_answer = function() return false end
			helpers.assert_eq(Offer.install(MODEL), false)
			helpers.assert_eq(world.origin_reads, 0)
			helpers.assert_true(world.logged("warn", "download refused: its endpoint identity is unavailable"))
			helpers.assert_eq(Offer.offer(MODEL), false)
			helpers.assert_true(world.logged("warn", "offer refused: its endpoint identity is unavailable"))
		end)
		Fixture.run(function(Offer, world)
			local alive = true
			world.on_capture = function() alive = false end
			helpers.assert_eq(Offer.install(MODEL, { current = function() return alive end }), false)
			helpers.assert_eq(world.service_calls, 0)
			helpers.assert_eq(world.origin_reads, 0)
		end)
	end)

	helpers.it("refuses a requester retired while the endpoint is read", function()
		Fixture.run(function(Offer, world)
			local alive = true
			world.on_origin_read = function() alive = false end
			helpers.assert_eq(Offer.install(MODEL, { current = function() return alive end }), false)
			helpers.assert_eq(#world.installs, 0)
		end)
	end)
end)

helpers.describe("Local model download unusable local API", function()
	for _, case in ipairs({ { "empty", "" }, { "not a string", 11435 }, { "unreadable", nil } }) do
		helpers.it("refuses an endpoint that is " .. case[1], function()
			Fixture.run(function(Offer, world)
				world.origin = case[2]
				if case[2] == nil then world.on_origin_read = function() error("no defaults") end end
				helpers.assert_eq(Offer.install(MODEL), false)
				helpers.assert_eq(#world.installs, 0)
			end)
		end)
	end

	for _, case in ipairs({
		{ "has no endpoint reader", function(world) world.api.get_base_url = nil end },
		{ "has no service reader", function(world) world.api.capture_service_owner = nil end },
		{ "gives no service fence", function(world) world.api.capture_service_owner = function() return true end end },
		{ "raises on capture", function(world) world.on_capture = function() error("no service") end end },
		{ "is not a module", function() package.loaded["ai.engine.api.ollama"] = true end },
	}) do
		helpers.it("refuses without raising when the API " .. case[1], function()
			Fixture.run(function(Offer, world)
				case[2](world)
				helpers.assert_eq(Offer.install(MODEL), false)
				helpers.assert_eq(Offer.offer(MODEL), false)
				helpers.assert_eq(#world.installs + #world.dialogs, 0)
			end)
		end)
	end
end)
