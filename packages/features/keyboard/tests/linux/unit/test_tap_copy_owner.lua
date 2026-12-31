--- tests/unit/keyboard/test_tap_copy_owner.lua

--- ==============================================================================
--- MODULE: Tap-Hold Copy Ownership (Linux)
--- DESCRIPTION:
--- When keyboard/engine/tap_copy refuses to send a copy or its retry: a newer
--- tap, a stop, a lost source or a changed destination, each observed between
--- two steps of the same copy.
--- ==============================================================================

local helpers = require("tests.helpers")
local TapCopy = require("keyboard.engine.tap_copy")

local PORTS = { "read_counter", "send_copy", "capture_destination", "after", "cancel", "log", "warn_user" }

--- A world whose counter never moves, so every check ends in one retry.
local function world(reason)
	local w = { sends = 0, warnings = 0, logs = {}, timers = {}, cancelled = 0 }
	local ports = {
		verify_ms = 10,
		read_counter = function()
			if w.on_read then w.on_read() end
			if w.unsupported then return nil, "unsupported" end
			if reason then return nil, reason end
			return 1
		end,
		send_copy = function() w.sends = w.sends + 1; if w.on_send then return w.on_send() end; return true end,
		capture_destination = function()
			if w.on_capture then w.on_capture() end
			if w.capture_raises then error("no focus") end
			return { current = function() if w.on_check then return w.on_check() end; return true end }
		end,
		after = function(_, callback) w.timers[#w.timers + 1] = callback; return callback end,
		cancel = function() w.cancelled = w.cancelled + 1 end,
		log = function(level, fmt, ...) w.logs[#w.logs + 1] = level .. " " .. string.format(fmt, ...) end,
		warn_user = function() w.warnings = w.warnings + 1 end,
	}
	w.owner = TapCopy.new(ports)
	function w.fire()
		local due = w.timers
		w.timers = {}
		for _, callback in ipairs(due) do callback() end
	end
	return w, ports
end

local function send() return true end

local function register_construction()
	helpers.it("needs every port", function()
		local _, ports = world()
		for _, name in ipairs(PORTS) do
			local partial = {}
			for key, value in pairs(ports) do if key ~= name then partial[key] = value end end
			local ok, err = pcall(TapCopy.new, partial)
			helpers.assert_eq(ok, false, name)
			helpers.assert_true(err:find("tap_copy.new: port '" .. name .. "' must be a function", 1, true) ~= nil, err)
		end
		local ok, err = pcall(TapCopy.new, "ports")
		helpers.assert_eq(ok, false)
		helpers.assert_true(err:find("tap_copy.new: ports must be a table", 1, true) ~= nil, err)
	end)
end

local function register_retry()
	helpers.it("sends the retry only while every proof still holds", function()
		local w = world()
		helpers.assert_eq(w.owner:run("tap", send), true)
		w.fire()
		helpers.assert_eq(w.sends, 0, "no source proof, no retry")
		local source = true
		w = world()
		w.owner:run("tap", send, function() return source end)
		w.fire()
		helpers.assert_eq(w.sends, 1)
		for label, break_it in pairs({
			["source gone"] = function() source = false end,
			["source raises"] = function() source = "raise" end,
			["destination changed"] = function(run) run.on_check = function() return false end end,
			["destination raises"] = function(run) run.on_check = function() error("x") end end,
			["source lost during the focus proof"] = function(run)
				run.on_check = function() source = false; return true end
			end,
			["activity during the focus proof"] = function(run)
				run.on_check = function() run.owner:activity(); return true end
			end,
			["stopped during the focus proof"] = function(run)
				run.on_check = function() run.owner:stop(); return true end
			end,
		}) do
			source = true
			local run = world()
			run.owner:run("tap", send, function()
				if source == "raise" then error("gone") end
				return source
			end)
			break_it(run)
			run.fire()
			helpers.assert_eq(run.sends, 0, label)
			-- A copy that never landed is told; one the user moved on from is not.
			local moved_on = label:find("activity", 1, true) or label:find("stopped", 1, true)
			helpers.assert_eq(run.warnings, moved_on and 0 or 1, label)
		end
	end)

	helpers.it("raises what the retry raised and drops it after a stop during the send", function()
		local w = world()
		w.owner:run("tap", send, function() return true end)
		w.on_send = function() error("uinput gone") end
		w.fire()
		helpers.assert_eq(w.warnings, 1, "a retry that raised never copied")
		w = world()
		w.owner:run("tap", send, function() return true end)
		w.on_send = function() w.owner:stop(); return true end
		w.fire()
		helpers.assert_eq({ w.sends, w.warnings, #w.timers }, { 1, 0, 0 })
	end)
end

--- Arms one checked copy whose source answers follow the given list, then true.
local function armed(w, answers)
	local asked = nil
	w.owner:run("tap", send, function()
		if not asked then return true end
		asked = asked + 1
		return answers[asked] ~= false
	end)
	asked = 0
end

local function register_proofs()
	helpers.it("needs the source at each of the retry's two proofs", function()
		for _, answers in ipairs({ { false }, { true, false } }) do
			local w = world()
			armed(w, answers)
			w.fire()
			helpers.assert_eq(w.sends, 0, #answers .. " proofs")
		end
	end)

	helpers.it("warns at once when no proof can be made, and arms nothing more", function()
		for label, set in pairs({
			["no source"] = function(w) w.owner:run("tap", send) end,
			["no destination"] = function(w)
				w.capture_raises = true
				w.owner:run("tap", send, function() return true end)
			end,
		}) do
			local w = world()
			set(w)
			w.fire()
			helpers.assert_eq({ w.sends, w.warnings, #w.timers }, { 0, 1, 0 }, label)
		end
	end)

	helpers.it("drops a retry the user typed over while it was being sent", function()
		local w = world()
		w.owner:run("tap", send, function() return true end)
		w.on_send = function() w.owner:activity(); return true end
		w.fire()
		helpers.assert_eq({ w.sends, w.warnings, #w.timers }, { 1, 0, 0 })
	end)

	helpers.it("cancels the older check even when the newer copy is unchecked or raises", function()
		for label, newer in pairs({
			unsupported = function(w) w.unsupported = true; w.owner:run("tap", send) end,
			raises = function(w) pcall(w.owner.run, w.owner, "tap", function() error("broken") end) end,
		}) do
			local w = world()
			w.owner:run("tap", send, function() return true end)
			newer(w)
			w.fire()
			helpers.assert_eq({ w.sends, w.warnings }, { 0, 0 }, label)
		end
	end)

	helpers.it("leaves alone the check a newer copy armed from inside the keystroke", function()
		for label, finish in pairs({
			raises = function() error("broken") end,
			refused = function() return false end,
		}) do
			local w = world()
			pcall(w.owner.run, w.owner, "tap", function()
				w.owner:run("tap", send, function() return true end)
				return finish()
			end)
			w.fire()
			helpers.assert_eq(w.sends, 1, label)
		end
	end)
end

--- Overtakes a copy retry inside its nth proof and answers the proofs it asked.
local function overtaken_at(nth)
	local w = world()
	local asked = nil
	local function proof(name)
		if not asked then return true end
		asked[#asked + 1] = name
		if #asked == nth then w.owner:activity() end
		return true
	end
	w.owner:run("tap", send, function() return proof("source") end)
	asked = {}
	w.on_check = function() return proof("destination") end
	w.fire()
	return asked, w.sends
end

local function register_overtaken_proofs()
	helpers.it("asks and sends nothing more once a proof was overtaken", function()
		local proofs = { "source", "destination", "source" }
		for nth = 1, #proofs do
			local asked, sends = overtaken_at(nth)
			helpers.assert_eq({ asked, sends }, { { (table.unpack or unpack)(proofs, 1, nth) }, 0 }, "proof " .. nth)
		end
		local asked, sends = overtaken_at(#proofs + 1)
		helpers.assert_eq({ asked, sends }, { proofs, 1 }, "a retry nothing overtakes is sent")
	end)
end

local function register_first_send()
	helpers.it("gives up a copy overtaken before its keystroke", function()
		for _, step in ipairs({ "on_read", "on_capture" }) do
			local w = world()
			w[step] = function() w[step] = nil; w.owner:stop() end
			local sent = 0
			helpers.assert_eq(w.owner:run("tap", function() sent = sent + 1 end), false, step)
			helpers.assert_eq(sent, 0, step)
		end
		local w = world()
		helpers.assert_eq(w.owner:run("tap", send, function() return false end), false)
		helpers.assert_eq(#w.timers, 0)
	end)

	helpers.it("arms no check for a keystroke refused, raised or overtaken", function()
		local w = world()
		helpers.assert_eq(w.owner:run("tap", function() return false end), false)
		helpers.assert_eq(#w.timers, 0)
		local ok, err = pcall(w.owner.run, w.owner, "tap", function() error("broken", 0) end)
		helpers.assert_eq({ ok, err }, { false, "broken" })
		helpers.assert_eq(#w.timers, 0)
		helpers.assert_eq(w.owner:run("tap", function() w.owner:stop() end), false)
		helpers.assert_eq(#w.timers, 0)
		helpers.assert_eq(w.owner:run("tap", function() end), true, "a send answering nothing was sent")
		helpers.assert_eq(#w.timers, 1)
	end)

	helpers.it("keeps nothing of the window a failed copy was for", function()
		for label, failing in pairs({ refused = function() return false end, raised = function() error("broken") end }) do
			local w, ports = world()
			local kept = setmetatable({}, { __mode = "v" })
			local capture = ports.capture_destination
			ports.capture_destination = function()
				local destination = capture()
				kept[1] = destination
				return destination
			end
			pcall(w.owner.run, w.owner, "tap", failing, function() return true end)
			collectgarbage()
			collectgarbage()
			helpers.assert_nil(kept[1], label)
			helpers.assert_eq(w.owner:run("tap", send, function() return true end), true, label)
			collectgarbage()
			helpers.assert_true(kept[1] ~= nil, label .. ": a copy that was sent keeps its window for the retry")
		end
	end)

	helpers.it("cancels the pending check when a new copy starts or the owner stops", function()
		local w = world()
		w.owner:run("tap", send)
		w.owner:run("tap", send)
		helpers.assert_eq(w.cancelled, 1)
		w.owner:stop()
		helpers.assert_eq(w.cancelled, 2)
	end)
end

local function register_unchecked()
	helpers.it("copies unchecked where no counter exists, and says so once", function()
		local w = world("unsupported")
		local sent = 0
		local function count() sent = sent + 1 end
		helpers.assert_eq(w.owner:run("tap", count), true)
		helpers.assert_eq(w.owner:run("tap", count, function() return true end), true)
		helpers.assert_eq({ sent, #w.logs, #w.timers }, { 2, 1, 0 })
		helpers.assert_true(w.logs[1]:find("info Tap-hold copies are not checked", 1, true) == 1, w.logs[1])
		helpers.assert_eq(w.owner:run("tap", count, function() return false end), false)
		helpers.assert_eq(w.owner:run("tap", count, function() error("gone") end), false)
		helpers.assert_eq(sent, 2, "a lost source sends nothing")
		helpers.assert_eq(w.owner:run("tap", function() return false end), false)
		helpers.assert_eq(w.owner:run("tap", function() w.owner:stop() end), false)
	end)

	helpers.it("checks nothing it cannot read", function()
		local w = world("unreadable")
		helpers.assert_eq(w.owner:run("tap", send), true)
		helpers.assert_eq(#w.timers, 0)
		helpers.assert_true(w.logs[1]:find("could not be checked", 1, true) ~= nil, w.logs[1])
	end)
end

helpers.describe("Linux tap-hold copy ownership (tap-copy-context)", function()
	register_construction()
	register_retry()
	register_proofs()
	register_overtaken_proofs()
	register_first_send()
	register_unchecked()
end)
