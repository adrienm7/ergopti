--- tests/unit/metrics/engine/aggregation/test_catalogue_refusals.lua

--- ==============================================================================
--- MODULE: Aggregator Catalogue Refusals
--- DESCRIPTION:
--- A key catalogue that is missing, cut or of another shape leaves the emergency
--- finger map and one warning. A media catalogue says why it cannot be used, and
--- is neither read twice at once nor closed for good on a refused close.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_aggregator = require("tests.support.metrics.aggregator_fixture")

local KEYS, MEDIA = "azerty.json", "metrics_media_keys.json"

--- Runs a body while one catalogue opens as the given function answers.
local function with_catalogue(name, open, body)
	local real = io.open
	io.open = function(path, ...)
		if type(path) == "string" and path:sub(-#name) == name then return open() end
		return real(path, ...)
	end
	local ok, failure = xpcall(body, debug.traceback)
	io.open = real
	if not ok then error(failure, 0) end
end

--- A file with one content, which counts its closes.
local function file_of(content, seen)
	return { read = function() if type(content) == "function" then return content() end return content end,
		close = function() seen.closed = (seen.closed or 0) + 1; return seen.refuses_close ~= true end }
end

helpers.describe("aggregator key catalogue refusals", function()
	helpers.it("fall back to the same map, close the file and warn once", function()
		local catalogued
		with_aggregator({}, function(_, world)
			catalogued = world.core.KC_TO_FINGER
			helpers.assert_eq(world.logs, {})
		end)
		for label, content in pairs({ missing = false, empty = "", cut = '{"keys":[', number = "5", shapeless = "{}",
			keyless = '{"keys":[]}', unreadable = function() return nil end }) do
			local seen = {}
			with_catalogue(KEYS, function()
				if content == false then return nil end
				return file_of(content, seen)
			end, function()
				with_aggregator({}, function(_, world)
					helpers.assert_eq(world.core.KC_TO_FINGER, catalogued, label)
					helpers.assert_eq(#world.logs, 1, label)
					helpers.assert_eq(world.logs[1].level, "warn")
					helpers.assert_contains(world.logs[1].text, "emergency fallback finger map")
				end)
			end)
			helpers.assert_eq(seen.closed, content ~= false and 1 or nil, label)
		end
	end)

	helpers.it("open no file when the catalogue has no path", function()
		-- The loader of the tests answers the driver's path resolver with this one
		local shared, open = helpers.shared, io.open
		for _, path in ipairs({ false, "" }) do
			local asked = 0
			helpers.shared = function(relative)
				if type(relative) ~= "string" or relative:sub(-#KEYS) ~= KEYS then return shared(relative) end
				asked = asked + 1
				return path or nil
			end
			io.open = function(given, ...)
				assert(type(given) == "string" and given ~= "", "a file needs a path")
				return open(given, ...)
			end
			local ok, failure = pcall(with_aggregator, {}, function(_, world) helpers.assert_eq(#world.logs, 1) end)
			helpers.shared, io.open = shared, open
			helpers.assert_true(ok, tostring(failure))
			helpers.assert_eq(asked, 1)
		end
	end)

	helpers.it("are logged under the aggregator's name", function()
		with_aggregator({ uninitialised = true }, function(_, world)
			local tag
			package.loaded["core.logger.engine.logger"].error = function(name) tag = name end
			helpers.assert_eq(world.core.require_init("walk"), false)
			helpers.assert_eq(tag, "keystats.aggregator")
		end)
	end)

	helpers.it("takes the fingers a catalogue gives, and no key outside the typed ones", function()
		with_catalogue(KEYS, function()
			return file_of('\239\187\191{"keys":[{"kc":0,"finger":"thumb"},{"kc":36,"finger":"l_pinky"}]}', {})
		end, function()
			with_aggregator({}, function(_, world)
				helpers.assert_eq(world.core.KC_TO_FINGER, { [0] = "thumb" })
				helpers.assert_eq(world.logs, {})
			end)
		end)
	end)
end)

helpers.describe("aggregator media catalogue refusals", function()
	--- What loading the policy answers over a catalogue.
	local function loaded(world, open)
		local result
		with_catalogue(MEDIA, open, function() result = { pcall(world.core.media_policy) } end)
		return result
	end

	helpers.it("say why it cannot be opened, read, closed or understood", function()
		local pending = "Media catalogue preparation or cleanup remains pending"
		for _, case in ipairs({
			{ "Media catalogue acquisition failed", function() error("private path") end, pending, true },
			{ "Media catalogue is unavailable", function() return nil end, nil, true },
			{ "Media catalogue read failed", function() return file_of(function() error("private words") end, {}) end },
			{ "Media catalogue read failed", function() return file_of(nil, {}) end },
			{ "Media catalogue is invalid", function() return file_of("5", {}) end },
			{ "Media catalogue is invalid", function() return file_of("{", {}) end },
			{ "Media catalogue cleanup remains pending", function() return file_of("{}", { refuses_close = true }) end, pending, true },
		}) do
			with_aggregator({}, function(_, world)
				local result = loaded(world, case[2])
				helpers.assert_eq(result[1], false)
				helpers.assert_eq(result[2]:sub(-#case[1]), case[1])
				if case[4] then helpers.assert_eq(result[2], case[1], "the refusal carries no source position") end
				result = { pcall(world.core.media_policy) }
				if case[3] then helpers.assert_contains(tostring(result[2]), case[3])
				else helpers.assert_eq(result[1], true, case[1] .. ", then readable") end
			end)
		end
	end)

	helpers.it("refuse a second reading while the first one runs", function()
		with_aggregator({}, function(_, world)
			local nested
			local result = loaded(world, function()
				nested = { pcall(world.core.media_policy) }
				return nil
			end)
			helpers.assert_eq({ result[1], nested[1] }, { false, false })
			helpers.assert_contains(nested[2], "preparation or cleanup remains pending")
		end)
	end)
end)
