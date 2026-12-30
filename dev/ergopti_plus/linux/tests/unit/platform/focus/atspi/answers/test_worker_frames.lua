--- tests/unit/platform/focus/atspi/answers/test_worker_frames.lua

--- ==============================================================================
--- MODULE: Focus Worker Frame Tests
--- DESCRIPTION:
--- Each message of the resident worker is admitted only in the exact shape of
--- its kind, and a field is named only for the active window and an exact
--- native identity.
--- ==============================================================================

local helpers = require("tests.helpers")
local Frames = require("platform.focus.atspi.frames")

--- Copies a message with some fields changed; false removes one.
local function changed(message, changes)
	local copy = {}
	for key, value in pairs(message) do copy[key] = value end
	for key, value in pairs(changes) do copy[key] = value end
	return copy
end

--- Checks the verdict on one frame, given how each case changes it.
local function check(message, cases)
	for _, case in ipairs(cases) do
		local frame = changed(message, case[1])
		if case.without then frame[case.without] = nil end
		helpers.assert_eq({ (Frames.admit(frame, true)) }, { case[2] }, helpers.inspect(frame))
	end
end

helpers.describe("focus worker frames", function()
	helpers.it("admits the kinds that carry nothing, before the worker is ready too", function()
		for _, kind in ipairs({ "heartbeat", "unknown", "absent", "session_left" }) do
			helpers.assert_eq({ Frames.admit({ kind = kind }, false) }, { true }, kind)
		end
		for _, kind in ipairs({ "invented", "", false }) do
			helpers.assert_eq({ Frames.admit({ kind = kind }, true) }, { false }, tostring(kind))
		end
	end)

	helpers.it("admits a ready worker that names a known accessibility state, or none", function()
		check({ kind = "ready" }, { { {}, true }, { { accessibility = "enabled" }, true }, { { accessibility = "enabled_now" }, true },
			{ { accessibility = "unavailable" }, true }, { { accessibility = "disabled" }, false }, { { accessibility = 1 }, false } })
	end)

	helpers.it("admits a title only as text, once the worker is ready", function()
		check({ kind = "title" }, { { { title = "" }, true }, { { title = "Inbox" }, true }, { {}, false }, { { title = 5 }, false } })
		helpers.assert_eq({ Frames.admit({ kind = "title", title = "Inbox" }, false) }, { false })
	end)

	helpers.it("admits a taken paste by its number, before the worker is ready too", function()
		check({ kind = "pasted" }, { { { paste = 0 }, true }, { { paste = 3 }, true }, { { paste = -1 }, false },
			{ { paste = 1.5 }, false }, { { paste = "3" }, false }, { {}, false } })
		helpers.assert_eq({ Frames.admit({ kind = "pasted", paste = 1 }, false) }, { true })
	end)

	helpers.it("admits a caret as whole pixels of a plausible desktop", function()
		local caret = { kind = "caret", x = 10, y = 21, w = 1, h = 17 }
		local cases = { { {}, true }, { { h = 1 }, true }, { { h = 0 }, false }, { { w = 0 }, true }, { { w = -1 }, false } }
		for _, field in ipairs({ "x", "y", "w", "h" }) do
			cases[#cases + 1] = { { [field] = 1000000 }, true }
			cases[#cases + 1] = { { [field] = 1000001 }, false }
			cases[#cases + 1] = { { [field] = 1.5 }, false }
			cases[#cases + 1] = { { [field] = "7" }, false }
			cases[#cases + 1] = { {}, false, without = field }
		end
		for _, field in ipairs({ "x", "y" }) do
			cases[#cases + 1] = { { [field] = -1000000 }, true }
			cases[#cases + 1] = { { [field] = -1000001 }, false }
		end
		check(caret, cases)
	end)
end)

helpers.describe("focus worker snapshots", function()
	local snapshot = { kind = "snapshot", role = 61, active_scope = true, bus = ":1.7", path = "/org/a11y_2/7" }

	helpers.it("admits a role, a scope and a selected length that are counts", function()
		check(snapshot, { { {}, true }, { { role = 0 }, true }, { { role = -1 }, false }, { { role = 1.5 }, false }, { { role = "61" }, false },
			{ {}, false, without = "role" }, { {}, false, without = "active_scope" }, { { active_scope = "true" }, false },
			{ { selected = 0 }, true }, { { selected = 7 }, true }, { { selected = -1 }, false }, { { selected = 0.5 }, false } })
		helpers.assert_eq({ Frames.admit(snapshot, false) }, { false }, "before the worker is ready")
	end)

	helpers.it("names the field of the active window alone, by an exact identity", function()
		helpers.assert_eq({ Frames.admit(snapshot, true) }, { true, { role = 61, bus = ":1.7", path = "/org/a11y_2/7" } })
		for _, change in ipairs({ { active_scope = false }, { bus = 7 }, { bus = "org.a11y.Bus" }, { bus = "x:1.7" }, { bus = ":1.7x" },
			{ path = 7 }, { path = "/" }, { path = "field" }, { path = "/a field" }, { path = "x/field" } }) do
			helpers.assert_eq({ Frames.admit(changed(snapshot, change), true) }, { true }, helpers.inspect(change))
		end
	end)
end)
