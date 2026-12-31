--- tests/unit/layouts/adapters/xkb_capture/test_xkb_capture_session.lua

--- ==============================================================================
--- MODULE: XKB Capture Session Tests
--- DESCRIPTION:
--- The life of the loaded keymap: what a load accepts, which locale it composes
--- with, what a reset keeps, and which layout stays selected.
---
--- FEATURES & RATIONALE:
--- 1. The replacement is built before the previous session is released: a refused
---    reload must leave the keyboard as it was.
--- 2. A state reset keeps the layout the desktop reported and the locale; a new
---    keymap keeps neither the layout nor any earlier receipt.
--- ==============================================================================

package.loaded["tests.support.layouts.adapters.xkb_session_fixture"] = nil
local Session = require("tests.support.layouts.adapters.xkb_session_fixture")
local helpers = Session.helpers





-- =========================================
-- =========================================
-- ======= 1/ Loading a keymap =============
-- =========================================
-- =========================================

--- The Compose locale a load picks in a process with these variables.
local function locale_with(environment, requested)
	local locale
	Session.with_backend(function(capture, state)
		local getenv = os.getenv
		os.getenv = function(name) return environment[name] end
		local called, ok = pcall(capture.load, "keymap", requested)
		os.getenv = getenv
		helpers.assert_true(called and ok, "the controlled keymap loads")
		locale = state.calls[1][2]
	end)
	return locale
end

local function loading()
	helpers.it("composes with the requested locale, else with the process's own", function()
		local all = { LC_ALL = "fr_FR.UTF-8", LC_CTYPE = "de_DE.UTF-8", LANG = "es_ES.UTF-8" }
		helpers.assert_eq(locale_with(all, "pt_BR.UTF-8"), "pt_BR.UTF-8")
		helpers.assert_eq(locale_with(all, nil), "fr_FR.UTF-8")
		helpers.assert_eq(locale_with(all, ""), "fr_FR.UTF-8", "an empty request names no locale")
		helpers.assert_eq(locale_with(all, 7), "fr_FR.UTF-8")
		helpers.assert_eq(locale_with({ LC_ALL = "", LC_CTYPE = "de_DE.UTF-8", LANG = "es_ES.UTF-8" }), "de_DE.UTF-8")
		helpers.assert_eq(locale_with({ LANG = "es_ES.UTF-8" }), "es_ES.UTF-8")
		helpers.assert_eq(locale_with({}), "C")
	end)

	helpers.it("refuses anything but keymap text before asking the backend", function()
		Session.with_backend(function(capture, state)
			for _, text in ipairs({ "", 7, false }) do
				local ok, reason = capture.load(text, "C")
				helpers.assert_eq(ok, false)
				helpers.assert_eq(reason, "non-empty XKB keymap text is required")
			end
			helpers.assert_eq(state.calls, {})
			helpers.assert_eq(capture.is_ready(), false)
		end)
	end)

	helpers.it("reports why the backend refused", function()
		Session.with_backend(function(capture, state)
			for _, case in ipairs({
				{ function() return nil, "bad symbols" end, "bad symbols" },
				{ function() return nil end, "backend refused the keymap" },
				{ Session.raise("out of memory"), "out of memory" },
			}) do
				state.answer.create = case[1]
				local ok, reason = capture.load("keymap", "C")
				helpers.assert_eq(ok, false)
				helpers.assert_eq(reason, case[2])
				helpers.assert_eq(capture.is_ready(), false)
			end
		end)
	end)

	helpers.it("releases the previous session once the replacement exists", function()
		Session.with_session(function(capture, state)
			local released
			state.on.destroy = function(session) released = session.number end
			local ok, reason = capture.load("other", "C")
			helpers.assert_eq(ok, true)
			helpers.assert_nil(reason)
			helpers.assert_eq(state.calls, { { "create", "C" }, { "destroy" } })
			helpers.assert_eq(released, 1)
			state.answer.destroy = Session.raise("release refused")
			helpers.assert_eq(capture.load("third", "C"), true, "a failed release does not lose the new keymap")
		end)
	end)

	helpers.it("accepts a backend with nothing to release", function()
		Session.with_session(function(capture, _, backend)
			backend.destroy = nil
			helpers.assert_eq(capture.load("other", "C"), true)
			helpers.assert_eq(capture.is_ready(), true)
		end)
	end)
end

helpers.describe("xkb_capture session: loading", loading)





-- =========================================
-- =========================================
-- ======= 2/ Resetting and clearing =======
-- =========================================
-- =========================================

local function resetting()
	helpers.it("numbers a change of the capture's group, and only that", function()
		Session.with_backend(function(capture, state)
			helpers.assert_nil(capture._capture_source_generation_for_test())
			capture.clear()
			helpers.assert_eq(state.calls, {}, "without a session there is nothing to read or release")
			capture.load("keymap", "C")
			local first, group = capture._capture_source_generation_for_test()
			helpers.assert_eq(group, 0)
			helpers.assert_eq({ capture._capture_source_generation_for_test() }, { first, 0 })
			state.capture_group = 1
			local second, moved = capture._capture_source_generation_for_test()
			helpers.assert_true(second > first)
			helpers.assert_eq(moved, 1)
			state.answer.capture_group = Session.raise("lost")
			helpers.assert_nil(capture._capture_source_generation_for_test())
		end)
	end)

	helpers.it("rebuilds the same keymap in the same locale", function()
		Session.with_backend(function(capture, state)
			helpers.assert_eq(capture.load("keymap", "fr_FR.UTF-8"), true)
			local texts = {}
			state.on.create = function(text) texts[#texts + 1] = text end
			state.calls = {}
			local ok, reason = capture.reset_state()
			helpers.assert_eq(ok, true)
			helpers.assert_nil(reason)
			helpers.assert_eq(texts, { "keymap" })
			helpers.assert_eq(state.calls, { { "create", "fr_FR.UTF-8" }, { "destroy" } })
		end)
	end)

	helpers.it("starts each state in the group the desktop shows", function()
		Session.with_backend(function(capture, state, backend)
			local probe = "layouts.adapters.xkb_source_probe"
			local prior = package.loaded[probe]
			package.loaded[probe] = { close = function() end }
			backend.desktop_proof = true
			helpers.assert_eq(capture.load("keymap", "C"), true)
			helpers.assert_eq(state.calls, { { "create", "C" }, { "source_group", true } })
			state.calls = {}
			helpers.assert_eq(capture.reset_state(), true)
			helpers.assert_eq(state.calls, { { "create", "C" }, { "source_group", true }, { "destroy" } })
			backend.desktop_proof = nil
			package.loaded[probe] = prior
		end)
	end)

	helpers.it("keeps the live session when the rebuild is refused", function()
		Session.with_session(function(capture, state)
			state.answer.create = function() return nil, "out of memory" end
			local ok, reason = capture.reset_state()
			helpers.assert_eq(ok, false)
			helpers.assert_eq(reason, "out of memory")
			helpers.assert_eq(Session.count(state, "destroy"), 0)
			helpers.assert_eq(capture.peek_text(30), "text")
		end)
	end)
end

helpers.describe("xkb_capture session: resetting", resetting)

local function numbering()
	helpers.it("has nothing to rebuild once cleared or given another backend", function()
		for _, forget in ipairs({ "clear", "_reset_backend" }) do
			Session.with_session(function(capture, state)
				capture[forget]()
				helpers.assert_eq(Session.count(state, "destroy"), 1, forget)
				helpers.assert_eq(capture.is_ready(), false)
				local ok, reason = capture.reset_state()
				helpers.assert_eq(ok, false)
				helpers.assert_eq(reason, "no validated XKB keymap is loaded")
			end)
		end
	end)

	helpers.it("numbers each session's source and capture after every earlier one", function()
		Session.with_session(function(capture, _, backend)
			local source, reconstructed = capture.source_generation(), capture._capture_source_generation_for_test()
			local function assert_later(what)
				local next_source = capture.source_generation()
				local next_capture = capture._capture_source_generation_for_test()
				helpers.assert_true(next_source > source, what)
				helpers.assert_true(next_capture > reconstructed, what)
				source, reconstructed = next_source, next_capture
			end
			helpers.assert_eq(capture.source_generation(), source, "reading changes nothing")
			capture.reset_state()
			assert_later("reset")
			capture.load("keymap", "C")
			assert_later("load")
			-- Shutdown paths clear more than once: no number may come back.
			for _ = 1, 3 do capture.clear() end
			capture.load("keymap", "C")
			assert_later("clear")
			for _ = 1, 3 do capture._set_backend(backend) end
			capture.load("keymap", "C")
			assert_later("another backend")
		end)
	end)
end

helpers.describe("xkb_capture session: clearing and numbering", numbering)





-- =========================================
-- =========================================
-- ======= 3/ The selected layout ==========
-- =========================================
-- =========================================

--- The layouts asked of the backend since the last call.
local function selections(state)
	local groups = {}
	for _, call in ipairs(state.calls) do if call[1] == "set_group" then groups[#groups + 1] = call[2] end end
	state.calls = {}
	return groups
end

local function selecting()
	helpers.it("refuses a layout the keymap does not have", function()
		Session.with_session(function(capture, state)
			for _, group in ipairs({ -1, 0.5, 2, "1" }) do
				local ok, reason = capture.select_group(group)
				helpers.assert_eq(ok, false)
				helpers.assert_eq(reason, "the keymap has no layout " .. tostring(group))
			end
			helpers.assert_eq(selections(state), {})
			for _, group in ipairs({ 0, 1 }) do
				local ok, reason = capture.select_group(group)
				helpers.assert_eq(ok, true)
				helpers.assert_nil(reason)
			end
			helpers.assert_eq(selections(state), { 0, 1 })
		end)
	end)

	helpers.it("asks the state itself when the layouts were not counted", function()
		Session.with_backend(function(capture, state)
			state.groups = nil
			helpers.assert_eq(capture.load("keymap", "C"), true)
			helpers.assert_eq(capture.select_group(5), true)
		end)
	end)

	helpers.it("refuses without a keymap or a backend that can select", function()
		Session.with_backend(function(capture, _, backend)
			local ok, reason = capture.select_group(0)
			helpers.assert_eq(ok, false)
			helpers.assert_eq(reason, "no XKB keymap is loaded")
			capture.load("keymap", "C")
			backend.set_group = nil
			ok, reason = capture.select_group(0)
			helpers.assert_eq(ok, false)
			helpers.assert_eq(reason, "the capture backend cannot select a layout")
		end)
	end)

	helpers.it("keeps the selected layout across a reset, not across a new keymap", function()
		Session.with_session(function(capture, state)
			capture.reset_state()
			helpers.assert_eq(selections(state), {}, "nothing was selected yet")
			capture.select_group(1)
			selections(state)
			capture.reset_state()
			helpers.assert_eq(selections(state), { 1 })
			capture.load("other", "C")
			capture.reset_state()
			helpers.assert_eq(selections(state), {})
		end)
	end)

	helpers.it("keeps the earlier selection when a later one is refused", function()
		Session.with_session(function(capture, state)
			capture.select_group(0)
			for _, answer in ipairs({ function() return false end, function() return 1 end, Session.raise("lost") }) do
				state.answer.set_group = answer
				local ok, reason = capture.select_group(1)
				helpers.assert_eq(ok, false)
				helpers.assert_eq(reason, "the XKB state refused layout 1")
			end
			selections(state)
			helpers.assert_eq(capture.reset_state(), true, "a raising selection does not lose the reset")
			helpers.assert_eq(selections(state), { 0 })
		end)
	end)

	helpers.it("resets a backend that lost the ability to select", function()
		Session.with_session(function(capture, _, backend)
			capture.select_group(1)
			backend.set_group = nil
			helpers.assert_eq(capture.reset_state(), true)
		end)
	end)
end

helpers.describe("xkb_capture session: the selected layout", selecting)

helpers.describe("xkb_capture session: a backend replaced inside a reset", function()
	helpers.it("is not moved to the layout selected on the one before", function()
		Session.with_session(function(capture, state, backend)
			helpers.assert_eq(capture.select_group(1), true)
			local moved, other = 0, {}
			for name, answer in pairs(backend) do other[name] = answer end
			other.set_group = function() moved = moved + 1; return true end
			state.on.create = function() state.on.create = nil; capture._set_backend(other) end
			capture.reset_state()
			helpers.assert_eq({ state.on.create, moved }, { nil, 0 })
		end)
	end)
end)





-- =========================================
-- =========================================
-- ======= 4/ CapsLock =====================
-- =========================================
-- =========================================

helpers.describe("xkb_capture session: CapsLock", function()
	helpers.it("is locked only when the live state says so", function()
		Session.with_backend(function(capture, state, backend)
			helpers.assert_eq(capture.caps_locked(), false, "no keymap")
			capture.load("keymap", "C")
			helpers.assert_eq(capture.caps_locked(), true)
			for _, answer in ipairs({ function() return false end, function() return 1 end, Session.raise("lost") }) do
				state.answer.caps_locked = answer
				helpers.assert_eq(capture.caps_locked(), false)
			end
			backend.caps_locked = nil
			helpers.assert_eq(capture.caps_locked(), false, "a backend that cannot tell")
		end)
	end)
end)
