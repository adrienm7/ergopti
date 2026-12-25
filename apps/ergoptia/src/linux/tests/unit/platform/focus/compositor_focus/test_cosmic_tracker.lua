--- tests/unit/platform/focus/compositor_focus/test_cosmic_tracker.lua

--- ==============================================================================
--- MODULE: COSMIC window tracker, its refusals and its bounds
--- DESCRIPTION:
--- The pure half of the COSMIC worker where the compositor misbehaves or says
--- little: a window without a title, a handle it never announced, a value at
--- its bound, a version that is no version. Each refusal names its reason,
--- which is what the daemon logs.
--- ==============================================================================

local helpers = require("tests.helpers")
local Worker = helpers.fresh_module("platform.focus.cosmic_toplevel_worker")

local ACTIVATED = 2

--- Asserts a call is refused for a reason.
local function assert_refused(reason, call, ...)
	local ok, failure = pcall(call, ...)
	helpers.assert_eq(ok, false, "refused: " .. reason)
	helpers.assert_true(tostring(failure):find(reason, 1, true) ~= nil, "the reason is " .. reason .. ", not " .. tostring(failure))
end

--- Announces a window and commits what it says.
local function window(tracker, key, title, app_id)
	tracker.add(key)
	if title then tracker.title(key, title) end
	if app_id then tracker.app_id(key, app_id) end
	tracker.state(key, { ACTIVATED })
	return tracker.done(key)
end

helpers.describe("COSMIC tracker: what a window says", function()
	helpers.it("(wayland-desktop-focus) a window without a title or an app_id has empty ones", function()
		helpers.assert_eq(window(Worker.new_tracker(), "a"), { kind = "focus", class = "", title = "", id = "cosmic-1" })
	end)

	helpers.it("(wayland-desktop-focus) a window that never stated its state is not activated", function()
		local tracker = Worker.new_tracker()
		tracker.add("a")
		tracker.title("a", "notes")
		helpers.assert_eq(tracker.done("a"), { kind = "clear" })
	end)

	helpers.it("(wayland-desktop-focus) a window that never committed its texts is not focused", function()
		local tracker = Worker.new_tracker({ atomic_states = true })
		tracker.add("a")
		tracker.title("a", "notes")
		tracker.state("a", { ACTIVATED })
		helpers.assert_eq(tracker.batch_done(), { kind = "clear" })
		helpers.assert_eq(tracker.done("a"), { kind = "focus", class = "", title = "notes", id = "cosmic-1" })
	end)

	helpers.it("(wayland-desktop-focus) a text moving from the title to the app_id is a change", function()
		local tracker = Worker.new_tracker()
		window(tracker, "a", "bc", "a")
		tracker.title("a", "c")
		tracker.app_id("a", "ab")
		helpers.assert_eq(tracker.done("a"), { kind = "focus", class = "ab", title = "c", id = "cosmic-1" })
	end)

	helpers.it("(wayland-desktop-focus) the record of the start is not printed twice", function()
		local tracker = Worker.new_tracker()
		helpers.assert_eq(tracker.current(), { kind = "clear" })
		tracker.add("a")
		helpers.assert_eq(tracker.done("a"), nil, "the focus is as unknown as it was")
	end)

	helpers.it("(wayland-desktop-focus) a handle announced again after its close is a new window", function()
		local tracker = Worker.new_tracker()
		window(tracker, "a", "first")
		tracker.closed("a")
		helpers.assert_eq(window(tracker, "a", "second").id, "cosmic-2")
	end)

	helpers.it("(wayland-desktop-focus) texts are admitted up to their bounds", function()
		local record = window(Worker.new_tracker(), "a", ("t"):rep(2048), ("c"):rep(256))
		helpers.assert_eq({ #record.title, #record.class }, { 2048, 256 })
	end)
end)

helpers.describe("COSMIC tracker: a broken protocol is named", function()
	helpers.it("(wayland-desktop-focus) an event for a handle it never announced", function()
		local tracker = Worker.new_tracker()
		assert_refused("an event names an unknown toplevel handle", tracker.title, "a", "t")
		assert_refused("an event names an unknown toplevel handle", tracker.app_id, "a", "t")
		assert_refused("an event names an unknown toplevel handle", tracker.state, "a", {})
		assert_refused("done names an unknown toplevel handle", tracker.done, "a")
		assert_refused("closed names an unknown toplevel handle", tracker.closed, "a")
	end)

	helpers.it("(wayland-desktop-focus) a handle announced twice, a batch in version 1", function()
		local tracker = Worker.new_tracker()
		tracker.add("a")
		assert_refused("a toplevel handle was announced twice", tracker.add, "a")
		assert_refused("a batch done belongs to version 2 only", tracker.batch_done)
	end)

	helpers.it("(wayland-desktop-focus) a text past its bound, or no text", function()
		local tracker = Worker.new_tracker()
		tracker.add("a")
		for _, title in ipairs({ ("t"):rep(2049), 5 }) do
			assert_refused("toplevel title exceeds its bound", tracker.title, "a", title)
		end
		for _, app_id in ipairs({ ("t"):rep(257), 5 }) do
			assert_refused("toplevel app_id exceeds its bound", tracker.app_id, "a", app_id)
		end
	end)

	helpers.it("(wayland-desktop-focus) an info version that is no version, or no info at all", function()
		for _, version in ipairs({ 0, -1, 1.5, "2" }) do
			assert_refused("the toplevel info version is invalid", Worker.choose_protocol,
				{ zcosmic_toplevel_info_v1 = { name = 7, version = version } })
		end
		assert_refused("the compositor offers no zcosmic_toplevel_info_v1", Worker.choose_protocol, {})
	end)

	helpers.it("(wayland-desktop-focus) version 2 with the list is bound as version 2", function()
		helpers.assert_eq(Worker.choose_protocol({ zcosmic_toplevel_info_v1 = { name = 7, version = 2 },
			ext_foreign_toplevel_list_v1 = { name = 8, version = 1 } }), { info_version = 2, list = true })
	end)
end)
