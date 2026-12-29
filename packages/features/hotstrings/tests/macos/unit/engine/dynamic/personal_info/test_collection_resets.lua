--- tests/unit/hotstrings/engine/dynamic/personal_info/test_collection_resets.lua

--- ==============================================================================
--- MODULE: Personal Info Collection Resets
--- DESCRIPTION:
--- Which keystrokes and calls end a pending @-tag, which leave it open, and
--- what a stop or a change made from inside a keymap callback takes away.
--- ==============================================================================

local helpers = require("tests.helpers")

local Personal = require("tests.support.hotstrings.personal_info_world")

local STAR = Personal.STAR
local started = Personal.started

--- Opens "@p", runs `between`, then types the magic key over "@p".
local function pending(w, between)
	w.key("@", "")
	w.key("p", "@")
	between(w)
	return w.key(STAR, "@p")
end

--- Opens "@", runs `between`, then types "p" and the magic key without a new "@".
local function reopened(w, between)
	w.key("@", "")
	between(w)
	w.key("p", "@")
	return w.key(STAR, "@p")
end

helpers.describe("personal info: what ends a tag (personal-info-reset)", function()
	helpers.it("ends it on a command or control chord (personal-info-reset)", function()
		for _, flags in ipairs({ { cmd = true }, { ctrl = true } }) do
			local chord = function(w) w.key("", "@p", { flags = flags }) end
			helpers.assert_eq(pending(started(), chord), nil)
			helpers.assert_eq(reopened(started(), chord), nil)
		end
	end)

	helpers.it("ends it on escape, return and arrows only (personal-info-reset)", function()
		for _, code in ipairs({ 53, 36, 76, 123, 124, 125, 126 }) do
			local press = function(w) w.key("", "@p", { code = code }) end
			helpers.assert_eq(pending(started(), press), nil, "key " .. code)
			helpers.assert_eq(reopened(started(), press), nil, "key " .. code)
		end
		for _, code in ipairs({ 122, 127 }) do
			local press = function(w) w.key("", "@p", { code = code }) end
			helpers.assert_eq(pending(started(), press), "consume", "key " .. code)
		end
	end)

	helpers.it("keeps it across a key that types nothing (personal-info-reset)", function()
		local dead = function(w) w.key(nil, "@p") end
		helpers.assert_eq(pending(started(), dead), "consume")
	end)

	helpers.it("ends it in an application without hotstrings (personal-info-reset)", function()
		local away = function(w)
			w.lang = false
			w.key("x", "@")
			w.lang = true
		end
		helpers.assert_eq(reopened(started(), away), nil)
	end)

	helpers.it("ends it on a new magic key and on enabling again (personal-info-reset)", function()
		for _, call in ipairs({
			function(w) w.info.set_trigger_char(STAR) end,
			function(w) w.info.enable() end,
		}) do
			helpers.assert_eq(reopened(started(), call), nil)
		end
	end)

	helpers.it("ends it on a character that cannot be a letter of a tag (personal-info-reset)", function()
		helpers.assert_eq(reopened(started(), function(w) w.key("1", "@") end), nil)
	end)

	helpers.it("ends it when a static hotstring claims the whole tag (personal-info-reset)", function()
		local w = started()
		w.keymap.classify_trigger = function(trigger) return trigger ~= "@", false, false end
		helpers.assert_eq(w.combo("p"), nil)
		w.keymap.classify_trigger = function() return false, false, false end
		w.key("p", "@")
		helpers.assert_eq(w.key(STAR, "@p"), nil)
	end)

	helpers.it("asks about the bare sign when the keymap gives no buffer (personal-info-reset)", function()
		local w = started()
		w.key("@", nil)
		helpers.assert_eq(w.classified, "@")
	end)

	helpers.it("types nothing while disabled, and is disabled before a start (personal-info-reset)", function()
		helpers.assert_eq(Personal.world().info.is_enabled(), false)
		local w = started()
		w.info.disable()
		helpers.assert_eq(w.combo("p"), nil)
		helpers.assert_eq(#w.injected, 0)
	end)

	helpers.it("listens for the default key again after a start without a key (personal-info-reset)", function()
		local w = Personal.world()
		w.info.set_trigger_char("!")
		helpers.assert_eq(w.start(), true)
		helpers.assert_eq(w.info.get_trigger_char(), STAR)
	end)
end)

helpers.describe("personal info: changes from inside a callback (personal-info-reentrancy)", function()
	local changes = {
		key = function(w) w.info.set_trigger_char(STAR) end,
		save = function(w) assert(w.info.save_info({}) == true) end,
	}

	helpers.it("does not open a tag its classifier changed the rules of (personal-info-reentrancy)", function()
		for name, change in pairs(changes) do
			local w = started()
			local classify = w.keymap.classify_trigger
			w.keymap.classify_trigger = function(trigger)
				w.keymap.classify_trigger = classify
				change(w)
				return false, false, false
			end
			helpers.assert_eq(w.combo("p"), nil, name)
			helpers.assert_eq(#w.injected, 0, name)
		end
	end)

	helpers.it("does not expand a tag its classifier changed the rules of (personal-info-reentrancy)", function()
		for name, change in pairs(changes) do
			local w = started()
			w.keymap.classify_trigger = function(trigger)
				if trigger ~= "@" then change(w) end
				return false, false, false
			end
			helpers.assert_eq(w.combo("p"), nil, name)
			helpers.assert_eq(#w.injected, 0, name)
		end
	end)

	helpers.it("leaves alone a start that replaced the one that fails (personal-info-reentrancy)", function()
		local w = Personal.world()
		w.files["/p.toml"] = Personal.FILE
		local register = w.keymap.register_interceptor
		local nested
		w.keymap.register_interceptor = function()
			w.keymap.register_interceptor = register
			w.info.stop()
			nested = w.start()
			return false
		end
		helpers.assert_eq(w.start(), false)
		helpers.assert_eq(nested, true, "a stop releases the start in progress")
		helpers.assert_eq(w.info.is_enabled(), true)
		helpers.assert_eq(w.combo("p"), "consume")
		helpers.assert_eq(w.info.save_info({}), true)
	end)

	helpers.it("shows no preview through the callback of a stopped start (personal-info-reentrancy)", function()
		local w = started()
		local old = w.preview
		w.info.stop()
		helpers.assert_eq(w.start(), true)
		w.key("@", "")
		w.key("p", "@")
		helpers.assert_true(w.preview("@p") ~= nil)
		helpers.assert_eq(old("@p"), nil)
	end)
end)

helpers.describe("personal info: what a key cannot open (personal-info-reset)", function()
	helpers.it("asks nothing of the keymap or the filter while disabled (personal-info-reset)", function()
		local w = started()
		w.info.disable()
		helpers.assert_eq(w.key("@", ""), nil)
		helpers.assert_eq(w.classified, nil)
		helpers.assert_eq(w.asked_personal, nil)
		w.info.enable()
		w.key("@", "")
		helpers.assert_eq(w.classified, "@")
		helpers.assert_eq(w.asked_personal, true)
	end)

	helpers.it("ends it on a key whose characters are not text (personal-info-reset)", function()
		helpers.assert_eq(reopened(started(), function(w) helpers.assert_eq(w.key(true, "@"), nil) end), nil)
	end)

	helpers.it("listens again when a start made during its own replacement succeeds (personal-info-reset)", function()
		local w = started()
		local inject = w.keymap.inject_dynamic
		local asked
		w.keymap.inject_dynamic = function(...)
			w.keymap.inject_dynamic = inject
			w.info.stop()
			assert(w.start() == true)
			w.classified = nil
			w.key("@", "")
			asked = w.classified
			return inject(...)
		end
		helpers.assert_eq(w.combo("p"), "consume")
		helpers.assert_eq(asked, "@")
	end)
end)
