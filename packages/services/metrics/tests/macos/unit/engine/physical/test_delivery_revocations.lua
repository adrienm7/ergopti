--- tests/unit/metrics/engine/physical/test_delivery_revocations.lua

--- ==============================================================================
--- MODULE: Physical Delivery Revocations And Refusals
--- DESCRIPTION:
--- The receiver over scripted ports: a stop made inside any port ends the batch
--- there, each malformed input is refused for its own reason, and the presses
--- without a keycode are reported apart by page, usage, keyboard and reason.
--- ==============================================================================

local helpers = require("tests.helpers")
local Baseline = require("metrics.engine.capture.physical_baseline")
local Delivery = require("metrics.engine.capture.physical_delivery")

local KEYBOARD, CONSUMER, TELEPHONY = 7, 12, 11
local REVOKED = "Physical delivery was revoked"

local function envelope(kind, fields)
	local frame = { version = 1, kind = kind, incarnation = "i", lease = "7", coverage = "complete" }
	for name, value in pairs(fields or {}) do frame[name] = value end
	return frame
end

--- The baseline page of the given keys, { device, page, usage }, two devices at most.
local function inventory(keys)
	local rows, cookie = {}, 0
	for _, device in ipairs({ "1", "2" }) do
		local own = {}
		for _, key in ipairs(keys) do
			if key[1] == device then
				cookie = cookie + 1
				key.cookie = cookie
				own[#own + 1] = { kind = "key", device = device, page = key[2], usage = key[3], cookie = cookie,
					timestamp = "100", down = false }
			end
		end
		if #own > 0 then
			rows[#rows + 1] = { kind = "device", device = device, keyboard = true,
				keyboard_type = device == "1" and "ansi" or "iso", elements = #own }
			for _, row in ipairs(own) do rows[#rows + 1] = row end
		end
	end
	return rows
end

--- A receiver whose ports record their calls. A hook named after a port runs in
--- it, and its answer, when it gives one, replaces the port's own.
local function scripted(keys)
	local world = { calls = {}, hooks = {}, sequence = 0, at = 1000, keys = keys or { { "1", KEYBOARD, 44 } } }
	local function port(name, usual)
		return function(...)
			world.calls[#world.calls + 1] = name
			if world.hooks[name] then
				local answer = world.hooks[name](...)
				if answer ~= nil then return answer end
			end
			return usual(...)
		end
	end
	local function yes() return true end
	world.options = { batch_limit = 64, admit = port("admit", function() return "capture" end),
		keycode = function(...)
			world.calls[#world.calls + 1] = "keycode"
			if world.hooks.keycode then world.hooks.keycode() end
			if world.reason then return nil, world.reason(...) end
			return 49
		end,
		context = port("context", function() return { allowed = true, app = "Editor", timestamp = "now" } end),
		emit = port("emit", yes),
		holds = { convert = port("convert", tonumber), context = port("interval", function() return { allowed = true } end),
			emit = port("release", yes) },
		media = { resolve = port("resolve", function() return "media.play" end), is_known = port("known", yes),
			emit = port("media", yes), emit_release = port("media_release", yes) } }
	world.open = function()
		world.receiver = Delivery.new(world.options)
		local rows = inventory(world.keys)
		world.receiver.open(envelope("opened",
			{ baseline = { version = Baseline.VERSION, boundary = "200", rows = #rows } }))
		world.receiver.baseline(envelope("baseline", { boundary = "200", offset = 0, next = #rows, total = #rows,
			complete = true, rows = rows }))
		world.receiver.baseline(envelope("baseline_ready"))
		world.calls = {}
		return world.receiver
	end
	--- A batch of one record: a value of an inventoried key, with fields replaced.
	world.batch = function(index, value, fields)
		local key = world.keys[index]
		world.sequence, world.at = world.sequence + 1, world.at + 1000000
		local row = { sequence = tostring(world.sequence), device = key[1], timestamp = tostring(world.at), has_page = true,
			has_usage = true, has_cookie = true, page = key[2], usage = key[3], cookie = key.cookie, value = value }
		for name, replaced in pairs(fields or {}) do row[name] = replaced end
		return envelope("batch", { records = { row } })
	end
	world.press = function(index) return world.receiver.deliver(world.batch(index or 1, "1")) end
	world.release = function(index) return world.receiver.deliver(world.batch(index or 1, "0")) end
	return world
end

--- Asserts the whole reason, after at most the position it was raised at.
local function refuses(reason, callback, ...)
	local ok, failure = pcall(callback, ...)
	helpers.assert_eq({ ok, (tostring(failure):gsub("^%S+%.lua:%d+: ", "", 1)) }, { false, reason })
end

helpers.describe("physical delivery stopped inside a port", function()
	local function unmapped() return "unmapped" end

	helpers.it("asks no other port, and names the revocation before the port's answer", function()
		for _, case in ipairs({
			{ { "keycode", "context" }, false }, { { "keycode", "context", "convert" }, false },
			{ { "keycode", "context", "convert", "emit" }, false }, { { "keycode", "resolve" }, true },
			{ { "keycode", "resolve", "known" }, true }, { { "keycode", "resolve", "known", "context" }, true },
			{ { "keycode", "resolve", "known", "context", "convert", "media" }, true },
			{ { "convert" }, false, true }, { { "convert", "interval" }, false, true },
			{ { "convert", "interval", "release" }, false, true },
		}) do
			local steps, last = case[1], case[1][#case[1]]
			-- The port answers as usual, or with nonsense the revocation comes before
			for _, answer in ipairs(last == "known" and { "usual" } or { "usual", 5, {} }) do
				local world = scripted()
				world.reason = case[2] and unmapped or nil
				world.open()
				if case[3] then world.press() end
				world.calls = {}
				world.hooks[last] = function() world.receiver.stop(); return answer ~= "usual" and answer or nil end
				refuses(REVOKED, case[3] and world.release or world.press)
				helpers.assert_eq(world.calls, steps)
				helpers.assert_eq({ world.receiver.active(), world.receiver.ready() }, { false, false })
			end
		end
	end)

	helpers.it("ends a baseline whose observer revoked or refused it", function()
		for _, case in ipairs({ { true, "Physical baseline completion was revoked" },
			{ false, "Physical baseline observer refused completion" } }) do
			local world = scripted()
			world.options.baseline_ready = function()
				if case[1] then world.receiver.stop() end
				return false
			end
			refuses(case[2], world.open)
			helpers.assert_eq(world.receiver.active(), false)
		end
		local world = scripted()
		world.options.baseline_ready = function() error("observer words", 0) end
		helpers.assert_eq({ pcall(world.open) }, { false, "observer words" })
	end)
end)

helpers.describe("physical delivery refusals", function()
	helpers.it("name a port or a limit the receiver cannot use", function()
		for reason, change in pairs({
			["Missing physical delivery callback: context"] = function(options) options.context = nil end,
			["Invalid physical baseline observer"] = function(options) options.baseline_ready = true end,
			["Invalid physical batch limit"] = function(options) options.batch_limit = 0 end,
			["Invalid physical hold capability"] = function(options) options.holds = "holds" end,
			["Invalid semantic media capability"] = function(options) options.media = "media" end,
		}) do
			local world = scripted()
			change(world.options)
			refuses(reason, Delivery.new, world.options)
		end
	end)

	helpers.it("name an envelope out of its place or of another capture", function()
		local world = scripted()
		local receiver = world.open()
		refuses("Physical receiver cannot reopen", receiver.open, envelope("opened"))
		refuses("Physical baseline is not pending", receiver.baseline, envelope("baseline_ready"))
		world.receiver = Delivery.new(world.options)
		refuses("Physical baseline is not pending", world.receiver.baseline, envelope("baseline"))
		refuses("Invalid physical opening envelope", Delivery.new(world.options).open, envelope("batch"))
		world = scripted()
		world.receiver = Delivery.new(world.options)
		world.receiver.open(envelope("opened", { baseline = { version = Baseline.VERSION, boundary = "200", rows = 2 } }))
		refuses("Physical capture ownership changed or ended", world.receiver.baseline, envelope("baseline", { lease = "8" }))
	end)

	helpers.it("name a record that is none, and check the time of a row that is no key", function()
		local world = scripted()
		refuses("Missing physical record", world.open().deliver, envelope("batch", { records = { 5 } }))
		world = scripted()
		world.open()
		helpers.assert_eq(world.receiver.deliver(world.batch(1, "1", { page = TELEPHONY, timestamp = "0" })), "1")
		refuses("Invalid physical decimal identifier", world.receiver.deliver,
			world.batch(1, "1", { page = TELEPHONY, timestamp = "soon" }))
	end)

	helpers.it("name a media identity of another shape, even one a catalogue knows", function()
		for _, identity in ipairs({ "Media.Play", "media.", 5 }) do
			local world = scripted()
			world.reason = function() return "unmapped" end
			world.hooks.resolve = function() return identity end
			world.open()
			refuses("Invalid semantic media identity", world.press)
		end
	end)
end)

helpers.describe("physical delivery uncounted presses", function()
	helpers.it("are kept apart and listed by page, usage, keyboard and reason", function()
		local keys, expected = {}, {}
		for _, page in ipairs({ KEYBOARD, CONSUMER }) do
			for _, usage in ipairs({ 41, 44, 53 }) do
				for _, device in ipairs({ "1", "2" }) do
					keys[#keys + 1] = { device, page, usage }
					for _, reason in ipairs({ "first", "second" }) do
						expected[#expected + 1] = { page = page, usage = usage, keyboard_type = device == "1" and "ansi" or "iso",
							reason = reason, count = 1 }
					end
				end
			end
		end
		local world = scripted(keys)
		world.options.media = nil
		world.open()
		for _, reason in ipairs({ "second", "first" }) do
			world.reason = function() return reason end
			for index = #keys, 1, -1 do
				world.press(index)
				world.release(index)
			end
		end
		helpers.assert_eq(world.receiver.uncounted(), expected)
	end)

	helpers.it("are never added together because their names run together", function()
		local world = scripted({ { "1", CONSUMER, 74 }, { "1", KEYBOARD, 4 } })
		world.options.media = nil
		world.open()
		world.reason = function(page) return page == CONSUMER and "x" or "x12" end
		world.press(1)
		world.press(2)
		helpers.assert_eq(#world.receiver.uncounted(), 2)
	end)
end)
