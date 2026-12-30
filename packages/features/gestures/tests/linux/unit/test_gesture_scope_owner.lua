--- tests/unit/gestures/test_gesture_scope_owner.lua

--- ==============================================================================
--- MODULE: Gesture Scope Owner
--- DESCRIPTION:
--- Checks restore and clear of the gesture preferences against a real
--- configuration file and a recording runtime owner: refused sources, a busy
--- click owner, what reaches the runtime and the file, and when the captured
--- click obligations are released.
--- ==============================================================================

local helpers = require("tests.helpers")
local Sandbox = require("tests.lua.settings.unused_keys_contract").sandbox
local Codec = require("core.text.engine.toml_codec")
local Scope = require("gestures.engine.scope")

local SOURCE = '[gestures]\nenabled = true\ntap_3 = "enter"\n[gesture_parameters]\ntap_3__open_url = "https://old.example"\n'
	.. 'tap_3__mystery = "keep"\nkeyboard__primary_j__open_url = "https://keyboard.example"\nstray = "keep"\n[other]\nvalue = 42\n'

--- A runtime owner recording what the scope asks of it.
--- @return table gestures
--- @return table seen
local function runtime()
	local seen = { applied = {}, finished = {}, captures = 0 }
	local gestures = {
		DEFAULT_GESTURES = { tap_3 = "none", tap_4 = "none" },
		split_action_parameter_key = function(key) return key:match("^(.-)__([^_].*)$") end,
		get_action_parameter_spec = function(action) return action == "open_url" and "url" or nil end,
		get_all_action_parameters = function() return seen.live or {} end,
		scope_legacy_operations = function(document) seen.document = document; return seen.legacy or {} end,
		capture_scope_click_retirement = function()
			if seen.busy then return nil end
			return function(committed) seen.finished[#seen.finished + 1] = committed end
		end,
		capture_scope_state = function()
			seen.captures = seen.captures + 1
			if seen.capture_limit and seen.captures > seen.capture_limit then return nil end
			return { enabled = seen.enabled == true, reading = seen.enabled == true,
				actions = { tap_3 = "enter", tap_4 = "none" },
				parameters = { tap_3__open_url = "https://old.example", keyboard__primary_j__open_url = "https://keyboard.example" } }
		end,
		apply_scope_state_provisional = function(state)
			seen.applied[#seen.applied + 1] = state
			return not seen.refuse_runtime
		end,
	}
	return gestures, seen
end

--- Runs a case against a real configuration file.
--- @param source string|nil File content; nil leaves it absent.
--- @param body function Receives the owner, the seen effects, the path and backup.
local function with_owner(source, body)
	Sandbox.with_config(source, function(path)
		local backup = path .. ".scope-owner-backup"
		local gestures, seen = runtime()
		local ok, err = xpcall(function()
			body(Scope.new({ path = path, backup_path = backup, gestures = gestures }), seen, path, backup, gestures)
		end, debug.traceback)
		os.remove(backup)
		os.remove(backup .. ".tmp")
		if not ok then error(err, 0) end
	end)
end

helpers.describe("gesture scope construction", function()
	helpers.it("requires the runtime owner", function()
		for _, options in ipairs({ false, {}, { gestures = "manager" } }) do
			local ok, err = pcall(Scope.new, options or nil)
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(err):find("gesture scope requires its runtime owner", 1, true) ~= nil, tostring(err))
		end
	end)
end)

helpers.describe("gesture scope clear and restore", function()
	helpers.it("clears gesture actions and parameters and leaves every other key", function()
		with_owner(SOURCE, function(owner, seen, path, backup)
			helpers.assert_eq(owner.apply("clear"), true)
			helpers.assert_eq(Sandbox.read_bytes(backup), SOURCE)
			local saved = Codec.decode(Sandbox.read_bytes(path))
			helpers.assert_eq(saved.gesture_parameters.tap_3__open_url, nil)
			helpers.assert_eq(saved.gesture_parameters.tap_3__mystery, "keep")
			helpers.assert_eq(saved.gesture_parameters.keyboard__primary_j__open_url, "https://keyboard.example")
			helpers.assert_eq(saved.gesture_parameters.stray, "keep")
			helpers.assert_eq(saved.other.value, 42)
			local state = seen.applied[1]
			helpers.assert_eq(state.actions, { tap_3 = "none", tap_4 = "none" })
			helpers.assert_eq(state.parameters, { keyboard__primary_j__open_url = "https://keyboard.example" })
			helpers.assert_eq(state.enabled, true, "the clear keeps the switch")
			helpers.assert_eq(state.reading, true, "the reader follows the switch")
		end)
	end)

	helpers.it("removes a parameter only the runtime knows from the file's owned paths", function()
		with_owner(SOURCE, function(owner, seen)
			seen.live = { tap_4__open_url = "https://live.example" }
			helpers.assert_eq(owner.apply("clear"), true)
		end)
	end)

	helpers.it("takes the switch's default when the file does not set it", function()
		with_owner('[gestures]\ntap_3 = "enter"\n', function(owner, seen)
			seen.enabled = true
			helpers.assert_eq(owner.apply("clear"), true)
			local default = require("menu.engine.manifest_reader").default_for("gestures.enabled")
			helpers.assert_eq(seen.applied[1].enabled, default)
			helpers.assert_eq(seen.applied[1].reading, default)
		end)
	end)

	helpers.it("takes the default action for a slot the file does not set", function()
		with_owner('[gestures]\nenabled = false\n', function(owner, seen)
			helpers.assert_eq(owner.apply("clear"), true)
			local Reader = require("menu.engine.manifest_reader")
			helpers.assert_eq(seen.applied[1].actions.tap_4, Reader.default_for("gestures.tap_4"))
			helpers.assert_eq(seen.applied[1].enabled, false)
			helpers.assert_eq(seen.applied[1].reading, false)
		end)
	end)

	helpers.it("works on a configuration that does not exist yet", function()
		with_owner(nil, function(owner, seen, path)
			local ok, detail = owner.apply("recommended")
			helpers.assert_eq(ok, true, tostring(detail))
			helpers.assert_eq(seen.document, {}, "an absent file holds no legacy assignment")
			helpers.assert_true(Sandbox.read_bytes(path) ~= nil)
		end)
	end)

end)

helpers.describe("gesture scope publication", function()
	helpers.it("restores the recommended action of every slot", function()
		with_owner(SOURCE, function(owner, seen)
			helpers.assert_eq(owner.apply("recommended"), true)
			local Reader = require("menu.engine.manifest_reader")
			for _, slot in ipairs({ "tap_3", "tap_4" }) do
				helpers.assert_eq(seen.applied[1].actions[slot], Reader.recommended_for("gestures." .. slot))
			end
		end)
	end)

	helpers.it("refuses a file edited after its parameters were inventoried", function()
		local gestures, seen = runtime()
		local reads, writes = 0, 0
		local owner = Scope.new({ path = "/virtual/config.toml", backup_path = "/virtual/backup", gestures = gestures,
			files = {
				read_with_status = function(target)
					if target ~= "/virtual/config.toml" then return nil, "absent" end
					reads = reads + 1
					return reads == 1 and SOURCE or SOURCE .. "# another writer\n", "ok"
				end,
				write = function() writes = writes + 1; return false end,
				write_if_unchanged = function() writes = writes + 1; return false end,
			} })
		helpers.assert_eq(owner.apply("clear"), false)
		helpers.assert_eq(writes, 0, "neither a backup nor the file is written")
		helpers.assert_eq(seen.applied, {})
	end)

	helpers.it("publishes every legacy removal with the scope", function()
		local source = '[linux.gestures]\ntap_3 = "enter"\ntap_4 = "vol_up"\nunknown = "keep"\n'
		with_owner(source, function(owner, seen, path)
			seen.legacy = { { section = "linux.gestures", key = "tap_4", delete = true },
				{ section = "linux.gestures", key = "tap_3", delete = true } }
			helpers.assert_eq(owner.apply("clear"), true)
			local saved = Codec.decode(Sandbox.read_bytes(path))
			helpers.assert_eq(saved.linux.gestures, { unknown = "keep" })
			with_owner('[linux.gestures]\nunknown = "keep"\n', function(plain, _, plain_path)
				helpers.assert_eq(plain.apply("clear"), true)
				helpers.assert_eq(saved.gestures, Codec.decode(Sandbox.read_bytes(plain_path)).gestures,
					"the removals replace none of the scope's own rows")
			end)
		end)
	end)
end)

helpers.describe("gesture scope refusals", function()
	local sources = {
		{ "a malformed document", "[gestures\n", "gesture scope source is malformed" },
		{ "parameters that are not a table", "gesture_parameters = 5\n", "gesture parameters are malformed" },
	}
	for _, case in ipairs(sources) do
		helpers.it("refuses " .. case[1] .. " without touching anything", function()
			with_owner(case[2], function(owner, seen, path, backup)
				local ok, detail = owner.apply("clear")
				helpers.assert_eq(ok, false)
				helpers.assert_true(tostring(detail):find(case[3], 1, true) ~= nil, tostring(detail))
				helpers.assert_eq(Sandbox.read_bytes(path), case[2])
				helpers.assert_eq(Sandbox.read_bytes(backup), nil)
				helpers.assert_eq(seen.applied, {})
			end)
		end)
	end

	helpers.it("refuses an unreadable source", function()
		local gestures, seen = runtime()
		local owner = Scope.new({ path = "/nonexistent/config.toml", backup_path = "/nonexistent/backup",
			gestures = gestures, files = {
				read_with_status = function() return nil, "error", "denied by the disk" end,
				write = function() return false end,
				write_if_unchanged = function() return false end,
			} })
		local ok, detail = owner.apply("clear")
		helpers.assert_eq(ok, false)
		helpers.assert_true(tostring(detail):find("gesture scope source is unreadable: denied by the disk", 1, true) ~= nil,
			tostring(detail))
		helpers.assert_eq(seen.applied, {})
	end)

	helpers.it("refuses a live parameter without a name", function()
		with_owner(SOURCE, function(owner, seen, path)
			seen.live = { "https://unnamed.example" }
			local ok, detail = owner.apply("clear")
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(detail):find("gesture parameters require named keys", 1, true) ~= nil, tostring(detail))
			helpers.assert_eq(Sandbox.read_bytes(path), SOURCE)
		end)
	end)

	helpers.it("refuses while the click owner is busy", function()
		with_owner(SOURCE, function(owner, seen, path, backup)
			seen.busy = true
			local ok, detail = owner.apply("clear")
			helpers.assert_eq(ok, false)
			helpers.assert_eq(detail, "gesture click ownership is busy")
			helpers.assert_eq(Sandbox.read_bytes(path), SOURCE)
			helpers.assert_eq(Sandbox.read_bytes(backup), nil)
			helpers.assert_eq(seen.applied, {})
		end)
	end)

	helpers.it("refuses when the runtime cannot be captured at application time", function()
		with_owner(SOURCE, function(owner, seen, path)
			seen.capture_limit = 1
			local ok, detail = owner.apply("clear")
			helpers.assert_eq(ok, false)
			helpers.assert_eq(detail, "runtime application refused")
			helpers.assert_eq(Sandbox.read_bytes(path), SOURCE)
		end)
	end)

	helpers.it("refuses a gestures section that is not a table", function()
		with_owner("gestures = 5\n", function(owner, seen, path)
			local ok = owner.apply("clear")
			helpers.assert_eq(ok, false)
			helpers.assert_eq(Sandbox.read_bytes(path), "gestures = 5\n")
			for _, state in ipairs(seen.applied) do helpers.assert_eq(state.actions.tap_3, "enter", "only the restore") end
		end)
	end)
end)

helpers.describe("gesture scope click obligations", function()
	helpers.it("releases them as committed once the commit is accepted for good", function()
		with_owner(SOURCE, function(owner, seen)
			owner.release()
			helpers.assert_eq(seen.finished, {})
			helpers.assert_eq(owner.apply("clear"), true)
			helpers.assert_eq(seen.finished, {}, "a revert may still come")
			owner.release()
			owner.release()
			helpers.assert_eq(seen.finished, { true })
			helpers.assert_eq(owner.revert(), false, "a released commit cannot be reverted")
		end)
	end)

	helpers.it("releases them as not committed on revert", function()
		with_owner(SOURCE, function(owner, seen, path)
			helpers.assert_eq(owner.apply("clear"), true)
			helpers.assert_eq(owner.revert(), true)
			helpers.assert_eq(Sandbox.read_bytes(path), SOURCE)
			owner.release()
			helpers.assert_eq(seen.finished, { false })
		end)
	end)

	helpers.it("keeps them when a revert is refused", function()
		with_owner(SOURCE, function(owner, seen)
			helpers.assert_eq(owner.apply("clear"), true)
			seen.refuse_runtime = true
			helpers.assert_eq(owner.revert(), false)
			helpers.assert_eq(seen.finished, {})
			helpers.assert_eq(owner.pending(), true)
			helpers.assert_eq(owner.retry_restore(), false)
			helpers.assert_eq(seen.finished, {})
			seen.refuse_runtime = false
			helpers.assert_eq(owner.retry_restore(), true)
			owner.release()
			helpers.assert_eq(seen.finished, { false })
		end)
	end)

	helpers.it("releases them at once when a refused apply leaves nothing pending", function()
		with_owner(SOURCE, function(owner, seen, path)
			seen.capture_limit = 1
			helpers.assert_eq(owner.apply("clear"), false)
			helpers.assert_eq(Sandbox.read_bytes(path), SOURCE)
			owner.release()
			helpers.assert_eq(seen.finished, { false })
		end)
	end)

	helpers.it("keeps them while a refused apply still owes its restore", function()
		with_owner(SOURCE, function(owner, seen)
			seen.refuse_runtime = true
			helpers.assert_eq(owner.apply("clear"), false)
			helpers.assert_eq(owner.pending(), true)
			helpers.assert_eq(seen.finished, {})
			seen.refuse_runtime = false
			helpers.assert_eq(owner.retry_restore(), true)
			helpers.assert_eq(seen.finished, { false })
		end)
	end)
end)
