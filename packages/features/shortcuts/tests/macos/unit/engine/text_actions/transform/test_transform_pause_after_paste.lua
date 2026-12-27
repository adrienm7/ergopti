--- tests/unit/shortcuts/engine/text_actions/transform/test_transform_pause_after_paste.lua

--- ==============================================================================
--- MODULE: Transform Pause After The Paste
--- DESCRIPTION:
--- A pause after the paste handoff keeps the pasted clipboard for the whole
--- delay through one cleanup timer, then gives the user's clipboard back; a
--- timer that refuses to stop is named and settled when it reports.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.shortcuts.text_transform_fixture")

--- Brings a transform just past its paste handoff.
local function pasted(f, status, options)
	f.text.toggle_uppercase()
	f.advance("read", "ab")
	f.fire(f.PASTE)
	f.complete(status, options)
end

--- The single live cleanup timer armed for the rest of the paste delay.
local function cleanup_timer(f)
	local live = f.live()
	helpers.assert_eq(#live, 1, "exactly one cleanup timer")
	helpers.assert_true(live[1].delay > 0 and live[1].delay <= f.RESTORE + 1e-6)
	return live[1]
end

local function settle_with(f, timer)
	helpers.assert_eq(f.clipboard["public.utf8-plain-text"], "AB")
	f.clock = f.clock + timer.delay
	timer.callback()
	helpers.assert_eq(f.restored(), true)
	helpers.assert_eq(f.text.has_pending_text_action(), false)
	helpers.assert_eq(#f.live(), 0)
end

helpers.describe("text transform: pause after the paste", function()
	helpers.it("keeps the payload for the delay, whatever proves the handoff", function()
		local shapes = {
			{ name = "completed", options = { handoff = "queued" } },
			{ name = "handed off", status = "failed", options = { handoff = "dispatched" } },
			{ name = "native down", status = "failed", options = { handoff = "failed", down = true } },
		}
		for _, shape in ipairs(shapes) do
			Fixture.run(function(f)
				pasted(f, shape.status, shape.options)
				helpers.assert_eq(f.text.pause_text_actions(), false, shape.name)
				settle_with(f, cleanup_timer(f))
				helpers.assert_eq(f.text.resume_text_actions(), true)
			end)
		end
	end)

	helpers.it("arms the delay once a refusing business timer has stopped", function()
		Fixture.run(function(f)
			pasted(f)
			local stuck = f.live(f.RESELECT)[1]
			stuck.refuse_stop = true
			helpers.assert_eq(f.text.pause_text_actions(), false)
			helpers.assert_eq(f.logged("Text transform reselection timer cleanup remains pending"), 1)
			helpers.assert_eq(#f.live(), 1, "no cleanup timer while business debt remains")
			stuck.refuse_stop = false
			stuck.callback()
			settle_with(f, cleanup_timer(f))
		end)
	end)

	helpers.it("arms a new cleanup after the first one was refused and retained", function()
		Fixture.run(function(f)
			pasted(f)
			local native, refused = _G.hs.timer.new, nil
			_G.hs.timer.new = function(delay, callback)
				local timer = native(delay, callback)
				if not refused then
					refused, timer.refuse_stop = timer, true
					function timer:start() self.live = true; return false end
				end
				return timer
			end
			helpers.assert_eq(f.text.pause_text_actions(), false)
			helpers.assert_eq(f.text.pause_text_actions(), false)
			helpers.assert_eq(#f.live(), 1, "the retained timer is not doubled")
			refused.refuse_stop = false
			refused.callback()
			local armed = cleanup_timer(f)
			helpers.assert_true(armed ~= refused)
			settle_with(f, armed)
		end)
	end)

	helpers.it("keeps one cleanup timer when an older timer settles later", function()
		Fixture.run(function(f)
			local failsafe
			f.text.toggle_uppercase()
			failsafe = f.live(f.FAILSAFE)[1]
			f.advance("read", "ab")
			f.fire(f.PASTE)
			f.complete()
			failsafe.refuse_stop = true
			helpers.assert_eq(f.text.pause_text_actions(), false)
			failsafe.refuse_stop = false
			failsafe.callback()
			local armed = cleanup_timer(f)
			helpers.assert_eq(f.text.pause_text_actions(), false)
			helpers.assert_true(cleanup_timer(f) == armed)
			settle_with(f, armed)
		end)
	end)
end)

helpers.describe("text transform: a refusing stage timer is named", function()
	local stages = {
		{ label = "ownership failsafe", delay = "FAILSAFE", reach = "copy" },
		{ label = "selection copy", delay = "COPY", reach = "copy", complete = true },
		{ label = "paste", delay = "PASTE", reach = "read" },
		{ label = "clipboard restore", delay = "RESTORE", reach = "reselect" },
	}
	for _, stage in ipairs(stages) do
		helpers.it(stage.label, function()
			Fixture.run(function(f)
				f.text.toggle_uppercase()
				if stage.reach ~= "copy" then f.advance(stage.reach, "ab") end
				if stage.complete then f.complete() end
				local timer = f.live(f[stage.delay])[1]
				timer.refuse_stop = true
				f.text.pause_text_actions()
				helpers.assert_true(f.logged("error: Text transform " .. stage.label
					.. " timer cleanup remains pending") >= 1, table.concat(f.logs, "\n"))
			end)
		end)
	end

	helpers.it("clipboard restore retry", function()
		Fixture.run(function(f)
			f.text.toggle_uppercase()
			f.advance("reselect", "ab")
			f.restore_mode = "false"
			f.fire(f.RESTORE)
			f.live(f.RESTORE)[1].refuse_stop = true
			f.text.pause_text_actions()
			helpers.assert_eq(f.logged(
				"error: Text transform clipboard restore retry timer cleanup remains pending"), 1)
		end)
	end)

	helpers.it("paste grace cleanup", function()
		Fixture.run(function(f)
			pasted(f)
			f.text.pause_text_actions()
			cleanup_timer(f).refuse_stop = true
			f.stop_refused = true
			f.clock = f.clock + 1
			f.text.pause_text_actions()
			helpers.assert_eq(f.logged(
				"error: Transform paste grace cleanup timer cleanup remains pending"), 1,
				table.concat(f.logs, "\n"))
		end)
	end)

	helpers.it("a lost clipboard generation at the write", function()
		Fixture.run(function(f)
			f.text.toggle_uppercase()
			f.advance("copy", "ab")
			local lost = false
			local native_write = _G.hs.pasteboard.setContents
			_G.hs.pasteboard.setContents = function(value)
				local written = native_write(value)
				lost = true
				f.on_count = function()
					if lost then lost = false; error("no generation") end
				end
				return written
			end
			f.fire(f.COPY)
			helpers.assert_eq(f.logged("error: Text transform aborted at clipboard write: "
				.. "native clipboard generation unavailable after mutation"), 1,
				table.concat(f.logs, "\n"))
		end)
	end)
end)
