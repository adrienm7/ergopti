--- tests/unit/hotstrings/engine/magic_key/test_magic_key_session.lua

--- ==============================================================================
--- MODULE: Magic key of the session (Linux)
--- DESCRIPTION:
--- Which character the magic key defaults to on the layout that types, what
--- stops the reading with its reason, and what each change of the key says.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.magic_key_world")

local TAG = " magic_key "

helpers.describe("the layout default of the session (linux-magic-key-session)", function()
	helpers.it("follows the base level of the keys the keymap types", function()
		World.run({}, function(magic, w, said)
			local key, family = magic.resolve_session_default()
			helpers.assert_eq(key, "ù")
			helpers.assert_eq(family, "azerty")
			helpers.assert_eq(magic.default(), "ù")
			helpers.assert_contains(said(), "info" .. TAG .. "Magic key default: 'ù' (azerty).")
		end)
	end)

	helpers.it("keeps the manifest default without a readable base level", function()
		for why, change in pairs({
			["the emulation types the base layer"] = { emulated = true },
			["dead keys"] = { dead = true },
			["no symbol"] = { silent = true },
		}) do
			World.run(change, function(magic, w, said)
				local key, family = magic.resolve_session_default()
				helpers.assert_eq(key, w.manifest, why)
				helpers.assert_nil(family, why)
				helpers.assert_contains(said(), "(manifest default).", why)
			end)
		end
	end)

	helpers.it("asks the keymap only for keys that have an evdev position", function()
		local registry = '{"keys":{"KeyQ":{"evdev":39},"KeyW":{},"KeyA":5,"KeyY":{"evdev":"x"}}}'
		World.run({ keys = registry }, function(magic, w)
			local probe
			magic.resolve_layout_default = function(base_text_of) probe = base_text_of; return "#", "captured" end
			local key, family = magic.resolve_session_default()
			helpers.assert_eq(key, "#")
			helpers.assert_eq(family, "captured")
			helpers.assert_eq(probe("KeyQ"), "m")
			for _, code in ipairs({ "KeyW", "KeyA", "KeyY", "KeyZ" }) do helpers.assert_nil(probe(code), code) end
			helpers.assert_eq(w.asked, { 39 })
		end)
	end)

	helpers.it("asks the emulation about the configuration as written", function()
		World.run({ content = "[layouts]\nprobe = 1\n" }, function(magic, w)
			magic.resolve_session_default()
			helpers.assert_eq(w.config.layouts.probe, 1)
		end)
	end)

	helpers.it("does not take the layout default for a choice of the user", function()
		World.run({}, function(magic)
			magic.resolve_session_default()
			helpers.assert_true(not magic.is_customised())
		end)
	end)

	helpers.it("reads an absent configuration as empty", function()
		World.run({ status = "absent" }, function(magic)
			helpers.assert_eq(magic.resolve_session_default(), "ù")
		end)
	end)

end)

helpers.describe("what stops the reading of the magic key (linux-magic-key-session)", function()
	helpers.it("stops on an unreadable configuration or key registry, saying which", function()
		for expected, change in pairs({
			["magic_key: config.toml is unreadable: denied"] = { status = "error", detail = "denied" },
			["magic_key: the physical key registry is unreadable"] = { keys = false },
		}) do
			World.run(change, function(magic)
				local ok, problem = pcall(function()
					local key = magic.resolve_session_default()
					return key
				end)
				helpers.assert_true(not ok)
				helpers.assert_contains(tostring(problem), expected)
				helpers.assert_contains(tostring(problem), "test_magic_key_session", "the caller is blamed")
			end)
		end
	end)

	helpers.it("reads the shared rules once, and says when they are unreadable", function()
		World.run({}, function(magic, w)
			helpers.assert_eq(magic.marker(), "★")
			magic.marker()
			helpers.assert_eq(w.rule_reads, 1)
		end)
		World.run({ rules = false }, function(magic)
			local ok, problem = pcall(function()
				local marker = magic.marker()
				return marker
			end)
			helpers.assert_true(not ok)
			helpers.assert_contains(tostring(problem), "magic_key: the shared magic key data is unreadable")
			helpers.assert_contains(tostring(problem), "magic_key.lua:", "the reader is blamed, not its caller")
		end)
	end)

	helpers.it("refuses a manifest without a valid default", function()
		World.run({ manifest = "ab" }, function(magic, w, said)
			local ok, problem = pcall(function()
				local key = magic.resolve_layout_default(function() return nil end)
				return key
			end)
			helpers.assert_true(not ok)
			helpers.assert_contains(tostring(problem), "magic_key: the manifest declares no valid default for ")
			helpers.assert_contains(tostring(problem), "test_magic_key_session")
			helpers.assert_eq(magic.default(), "")
			helpers.assert_contains(said(), "error" .. TAG .. "The manifest declares no default for 'hotstrings.trigger_char'")
		end)
	end)
end)

helpers.describe("changing the magic key (linux-magic-key-change)", function()
	helpers.it("refuses a candidate with its reason", function()
		World.run({}, function(magic, w, said)
			for _, candidate in ipairs({ "", 4, false }) do
				local ok, reason = magic.validate(candidate)
				helpers.assert_true(ok == false)
				helpers.assert_eq(reason, "dialog.magic_key.error_empty")
			end
			local ok, reason = magic.set("ab")
			helpers.assert_true(ok == false)
			helpers.assert_eq(reason, "dialog.magic_key.error_length")
			helpers.assert_contains(said(), "warn" .. TAG .. "Refused magic key 'ab': dialog.magic_key.error_length.")
			helpers.assert_nil(w.stored)
		end)
	end)

	helpers.it("stores a key, tells the daemon and says so", function()
		World.run({}, function(magic, w, said)
			local changes = {}
			magic.init(function(key) changes[#changes + 1] = key end)
			helpers.assert_contains(said(), "start" .. TAG .. "Initializing")
			helpers.assert_contains(said(), "success" .. TAG .. "Initialized (magic key '" .. w.manifest
				.. "', shipped default).")
			local ok, reason = magic.set("%")
			helpers.assert_true(ok == true)
			helpers.assert_nil(reason)
			helpers.assert_eq(w.stored, "%")
			helpers.assert_contains(said(), "info" .. TAG .. "Magic key set to '%'.")
			helpers.assert_true(magic.is_customised())
			helpers.assert_true(magic.reset())
			helpers.assert_eq(changes, { "%", w.manifest })
			helpers.assert_contains(said(), "info" .. TAG .. "Magic key reset to the shipped default '"
				.. w.manifest .. "'.")
		end)
	end)

	helpers.it("says at start that the key is the user's", function()
		World.run({ stored = "%" }, function(magic, _, said)
			magic.init()
			helpers.assert_contains(said(), "Initialized (magic key '%', user-chosen).")
		end)
	end)

end)

helpers.describe("what a magic key change survives (linux-magic-key-change)", function()
	helpers.it("works without a callback, and drops one that is none", function()
		World.run({}, function(magic, _, said)
			magic.init("redraw")
			helpers.assert_contains(said(), "error" .. TAG .. "M.init(): on_change must be a function")
			helpers.assert_true(magic.set("%"))
			helpers.assert_true(magic.reset())
		end)
		World.run({}, function(magic, _, said)
			magic.init(nil)
			helpers.assert_true(not said():find("must be a function", 1, true))
		end)
	end)

	helpers.it("reports a key that could not be stored or removed", function()
		World.run({ refuse = true }, function(magic, _, said)
			local told = 0
			magic.init(function() told = told + 1 end)
			local ok, reason = magic.set("%")
			helpers.assert_true(ok == false)
			helpers.assert_eq(reason, "dialog.magic_key.error_persist")
			helpers.assert_contains(said(), "error" .. TAG .. "Could not persist the magic key")
			helpers.assert_true(magic.reset() == false)
			helpers.assert_contains(said(), "error" .. TAG .. "Could not remove the stored magic key")
			helpers.assert_eq(told, 0)
		end)
	end)

	helpers.it("hands a change to the publisher when the daemon gives one", function()
		World.run({}, function(magic, w)
			local published, answer = {}, true
			magic.init(function() error("the publisher owns the change") end, function(key)
				published[#published + 1] = key
				return answer
			end)
			helpers.assert_true(magic.set("%"))
			helpers.assert_true(magic.reset())
			answer = "yes"
			local ok, reason = magic.set("%")
			helpers.assert_true(ok == false)
			helpers.assert_eq(reason, "dialog.magic_key.error_persist")
			helpers.assert_true(magic.reset() == false)
			helpers.assert_eq(published, { "%", w.manifest, "%", w.manifest })
			helpers.assert_nil(w.stored)
		end)
	end)

	helpers.it("uses the default for a stored key today's rule refuses", function()
		World.run({ stored = "ab" }, function(magic, w)
			helpers.assert_eq(magic.get(), w.manifest)
			helpers.assert_true(not magic.is_customised())
		end)
	end)

	helpers.it("forgets the latched layout default between cases", function()
		World.run({}, function(magic, w)
			magic.resolve_session_default()
			magic._reset_for_test()
			helpers.assert_eq(magic.default(), w.manifest)
		end)
	end)
end)
