--- tests/unit/shortcuts/lifecycle/test_scope_request_refusals.lua

--- ==============================================================================
--- MODULE: What a refused Shortcuts request answers and leaves (Linux)
--- DESCRIPTION:
--- A file that cannot be read, a source that disagrees with what is running, an
--- owner that refuses: the request answers no with its reason, publishes nothing
--- and hands every owner back.
--- ==============================================================================

package.loaded["tests.support.settings.scope.shortcuts_scope_fixture"] = nil
local Fixture = require("tests.support.settings.scope.shortcuts_scope_fixture")
local helpers, Sandbox, Codec, with_scope = Fixture.helpers, Fixture.Sandbox, Fixture.Codec, Fixture.with_scope

local function patch(owner, name, replacement)
	local original = owner[name]
	owner[name] = function(...) return replacement(original, ...) end
end

local function write(path, content)
	local handle = assert(io.open(path, "wb"))
	handle:write(content)
	handle:close()
end

--- A manifest of a build that does not admit the key pairs.
local function without_pairs()
	local Manifest = require("menu.engine.manifest_reader")
	return setmetatable({ find_entry_by_path = function() return nil end }, { __index = Manifest })
end

--- A new scope on the fixture's file.
--- @param extra table|nil Further options.
local function scope_on(controls, path, extra)
	local options = { path = path, backup_path = path .. ".request", files = controls.files }
	for key, value in pairs(extra or {}) do options[key] = value end
	return require("shortcuts.engine.scope").new(options)
end

--- A refused request: the answer, its reason, an untouched file and no debt.
local function assert_refused(scope, path, source, reason)
	local committed, detail = scope.apply("clear")
	helpers.assert_eq(committed, false)
	if reason then helpers.assert_true(tostring(detail):find(reason, 1, true) ~= nil, tostring(detail)) end
	helpers.assert_eq(Sandbox.read_bytes(path), source)
	helpers.assert_eq(scope.pending(), false)
end

helpers.describe("shortcut scope: what it refuses to be built from (Linux)", function()
	local function refusal(extra)
		local message
		with_scope(function(_, _, controls, path)
			local built, why = pcall(scope_on, controls, path, extra)
			helpers.assert_eq(built, false)
			message = tostring(why)
		end)
		return message
	end

	helpers.it("(mutation-scope) names a missing set of options", function()
		local built, why = pcall(require("shortcuts.engine.scope").new)
		helpers.assert_eq(built, false)
		helpers.assert_true(tostring(why):find("shortcut scope requires its options", 1, true) ~= nil, tostring(why))
	end)

	helpers.it("(mutation-scope) names an unknown narrowing", function()
		helpers.assert_true(refusal({ only = "everything" }):find("unknown shortcut scope narrowing", 1, true) ~= nil)
	end)

	helpers.it("(mutation-scope) a pair owner missing a port is named, admitted by the build or not", function()
		for _, manifest in ipairs({ false, true }) do
			local extra = { combinations = {}, manifest = manifest and without_pairs() or nil }
			helpers.assert_true(refusal(extra):find("requires its actual combination owner", 1, true) ~= nil)
		end
	end)
end)

helpers.describe("shortcut scope: a build without the key pairs (Linux)", function()
	helpers.it("(mutation-scope) clears the other shortcuts and never touches the pair owner", function()
		with_scope(function(_, owners, controls, path)
			local taken = 0
			patch(owners.combinations, "acquire_configuration", function(real, ...)
				taken = taken + 1
				return real(...)
			end)
			local scope = scope_on(controls, path, { manifest = without_pairs() })
			helpers.assert_eq({ scope.apply("clear") }, { true, true })
			helpers.assert_eq(taken, 0)
			os.remove(path .. ".request")
		end)
	end)

	helpers.it("(mutation-scope) a malformed file is refused as such", function()
		with_scope(function(_, _, controls, path)
			local scope = scope_on(controls, path, { manifest = without_pairs() })
			write(path, "[broken")
			assert_refused(scope, path, "[broken", "shortcut source is malformed")
		end)
	end)
end)

helpers.describe("shortcut scope: a source that cannot be trusted (Linux)", function()
	helpers.it("(mutation-scope) an unreadable file is refused with the reader's reason", function()
		with_scope(function(scope, _, controls, path)
			local source = Sandbox.read_bytes(path)
			local read = controls.files.read_with_status
			controls.files.read_with_status = function(target)
				if target == path then return nil, "error", "disk on fire" end
				return read(target)
			end
			local committed, detail = scope.apply("clear")
			controls.files.read_with_status = read
			helpers.assert_eq(committed, false)
			helpers.assert_true(tostring(detail):find("shortcut source is unreadable: ", 1, true) ~= nil, tostring(detail))
			helpers.assert_true(tostring(detail):find("disk on fire", 1, true) ~= nil, tostring(detail))
			helpers.assert_eq(Sandbox.read_bytes(path), source)
		end)
	end)

	local FRAMES = {
		["another path"] = function(frame) frame.path = "elsewhere.toml" end,
		["another status"] = function(frame) frame.status = "absent" end,
		["other bytes"] = function(frame) frame.content = "other = 1\n" end,
	}
	for label, alter in pairs(FRAMES) do
		helpers.it("(mutation-scope) a pair frame with " .. label .. " is refused by name", function()
			with_scope(function(scope, owners, _, path)
				patch(owners.combinations, "configuration_source", function(real, ...)
					local frame = real(...)
					alter(frame)
					return frame
				end)
				assert_refused(scope, path, Sandbox.read_bytes(path), "disagrees with its acknowledged source")
			end)
		end)
	end

	helpers.it("(mutation-scope) a pair source that moved before the runtime change publishes nothing", function()
		with_scope(function(scope, owners, _, path)
			local asked, applied = false, 0
			patch(owners.combinations, "configuration_source_matches", function(real, ...)
				if not asked then asked = true return false end
				return real(...)
			end)
			patch(owners.keyboard, "apply_configuration", function(real, ...)
				applied = applied + 1
				return real(...)
			end)
			assert_refused(scope, path, Sandbox.read_bytes(path))
			helpers.assert_eq(applied, 1, "only the inverse reaches the keyboard owner")
		end)
	end)

	helpers.it("(mutation-scope) parameters edited behind the daemon are refused by name", function()
		with_scope(function(_, _, controls, path)
			local scope = scope_on(controls, path, { manifest = without_pairs() })
			local edited = Sandbox.read_bytes(path):gsub("https://old.example\"\ntap_key", "https://new.example\"\ntap_key")
			write(path, edited)
			assert_refused(scope, path, edited, "shortcut runtime parameters disagree with their acknowledged source")
		end)
	end)

	helpers.it("(mutation-scope) a master switch that is not a Boolean is refused before any change", function()
		with_scope(function(_, owners, controls, path)
			local scope = scope_on(controls, path, { manifest = without_pairs() })
			local edited = Sandbox.read_bytes(path):gsub("\nenabled = true\n", "\nenabled = \"yes\"\n", 1)
			write(path, edited)
			local applied = 0
			patch(owners.keyboard, "apply_configuration", function(real, ...)
				applied = applied + 1
				return real(...)
			end)
			assert_refused(scope, path, edited)
			helpers.assert_eq(applied, 0)
		end)
	end)
end)

helpers.describe("shortcut scope: an owner that says no (Linux)", function()
	for _, name in ipairs({ "manager", "keyboard", "taps", "chords" }) do
		helpers.it("(mutation-scope) no snapshot from " .. name .. " refuses the request", function()
			with_scope(function(scope, owners, _, path)
				patch(owners[name], "configuration_snapshot", function() return nil end)
				assert_refused(scope, path, Sandbox.read_bytes(path))
			end)
		end)
	end

	helpers.it("(mutation-scope) no pair snapshot at capture refuses before the runtime changes", function()
		with_scope(function(scope, owners, _, path)
			local asked, applied = 0, 0
			patch(owners.combinations, "configuration_snapshot", function(real, ...)
				asked = asked + 1
				if asked == 2 then return nil end
				return real(...)
			end)
			patch(owners.keyboard, "apply_configuration", function(real, ...)
				applied = applied + 1
				return real(...)
			end)
			assert_refused(scope, path, Sandbox.read_bytes(path))
			helpers.assert_eq(applied, 0)
		end)
	end)

	helpers.it("(mutation-scope) no parameter snapshot at capture refuses the request", function()
		with_scope(function(scope, owners, _, path)
			patch(owners.gestures, "parameter_configuration_snapshot", function() return nil end)
			assert_refused(scope, path, Sandbox.read_bytes(path))
		end)
	end)

	helpers.it("(mutation-scope) no parameter snapshot at the runtime change publishes nothing", function()
		with_scope(function(scope, owners, _, path)
			local asked = 0
			patch(owners.gestures, "parameter_configuration_snapshot", function(real, ...)
				asked = asked + 1
				if asked == 2 then return nil end
				return real(...)
			end)
			assert_refused(scope, path, Sandbox.read_bytes(path))
		end)
	end)

	local APPLIES = { { "manager", "apply_configuration", 1 }, { "manager", "apply_configuration", 2 },
		{ "keyboard", "apply_configuration", 1 }, { "taps", "apply_configuration", 1 },
		{ "chords", "apply_configuration", 1 }, { "combinations", "apply_configuration", 1 },
		{ "gestures", "apply_parameter_configuration", 1 } }
	for _, case in ipairs(APPLIES) do
		local name, method, call = case[1], case[2], case[3]
		helpers.it("(mutation-scope) a refused change " .. call .. " of " .. name .. " refuses the request", function()
			with_scope(function(scope, owners, _, path)
				local asked = 0
				patch(owners[name], method, function(real, ...)
					asked = asked + 1
					local accepted = real(...)
					if asked == call then return false end
					return accepted
				end)
				assert_refused(scope, path, Sandbox.read_bytes(path))
				helpers.assert_true(asked >= call)
			end)
		end)
	end
end)

helpers.describe("shortcut scope: an acquisition that is refused (Linux)", function()
	local REASON = "shortcut configuration acquisition refused"

	--- Records whether the pairs are still leased or fenced by the scope.
	local function pairs_free(owners, token)
		return owners.combinations.owns_configuration(token) == false
			and owners.combinations.owns_delivery_fence(token) == false
	end

	local FAULTS = {
		["the pair lease is refused"] = { "acquire_configuration", function(real, token) real(token) return false end },
		["the pair lease raises"] = { "acquire_configuration", function(real, token) real(token) error("lease") end },
		["the fence is refused"] = { "acquire_delivery_fence", function(real, token) real(token) return false end },
		["the fence raises"] = { "acquire_delivery_fence", function(real, token) real(token) error("fence") end },
		["no fence was taken"] = { "acquire_delivery_fence", function() return true end },
	}
	for label, fault in pairs(FAULTS) do
		helpers.it("(mutation-scope) " .. label .. ": nothing stays held", function()
			with_scope(function(_, owners, controls, path)
				local token
				patch(owners.combinations, fault[1], function(real, lease)
					token = lease
					return fault[2](real, lease)
				end)
				local scope = scope_on(controls, path)
				local source = Sandbox.read_bytes(path)
				assert_refused(scope, path, source, REASON)
				helpers.assert_true(pairs_free(owners, token))
			end)
		end)
	end

	helpers.it("(mutation-scope) a lease taken without being held is not reported as taken", function()
		with_scope(function(_, owners, controls, path)
			patch(owners.combinations, "acquire_configuration", function() return true end)
			local scope = scope_on(controls, path)
			assert_refused(scope, path, Sandbox.read_bytes(path), REASON)
		end)
	end)

	helpers.it("(mutation-scope) an unreadable pair lease keeps the request pending", function()
		for _, answer in ipairs({ function() error("lease") end, function() return "yes" end }) do
			with_scope(function(scope, owners, _, path)
				local owns, broken = owners.combinations.owns_configuration, true
				owners.combinations.owns_configuration = function(token)
					if broken then return answer() end
					return owns(token)
				end
				local committed, detail = scope.apply("clear")
				helpers.assert_eq({ committed, detail }, { false, REASON })
				helpers.assert_eq(scope.pending(), true)
				helpers.assert_eq(scope.apply("clear"), false)
				broken = false
				helpers.assert_eq(scope.retry_restore(), true)
				helpers.assert_eq(scope.pending(), false)
				helpers.assert_eq({ scope.apply("clear") }, { true, true })
				os.remove(path .. ".request")
			end)
		end
	end)

	helpers.it("(mutation-scope) running programs that cannot be stopped keep every owner until they can", function()
		for _, answer in ipairs({ function() return false end, function() error("stuck") end }) do
			with_scope(function(scope, owners, _, path)
				local stop, stuck = owners.gestures.stop_programs, true
				owners.gestures.stop_programs = function()
					if stuck then return answer() end
					return stop()
				end
				local source = Sandbox.read_bytes(path)
				local committed, detail = scope.apply("clear")
				helpers.assert_eq({ committed, detail }, { false, REASON })
				helpers.assert_eq(owners.keyboard.set_action("primary_j", "enter"), false, "still owned")
				helpers.assert_eq(scope.retry_restore(), false)
				helpers.assert_eq(scope.pending(), true)
				stuck = false
				helpers.assert_eq(scope.retry_restore(), true)
				helpers.assert_eq(scope.pending(), false)
				helpers.assert_eq(Sandbox.read_bytes(path), source)
			end)
		end
	end)
end)

helpers.describe("shortcut scope: requests while one is running (Linux)", function()
	helpers.it("(mutation-scope) a second apply, retry or undo is refused until the first one ends", function()
		with_scope(function(scope, owners, _, path)
			local seen
			patch(owners.taps, "apply_configuration", function(real, ...)
				seen = seen or { scope.pending(), scope.apply("clear"), scope.retry_restore(), { scope.revert() },
					scope.release() }
				return real(...)
			end)
			helpers.assert_eq({ scope.apply("clear") }, { true, true })
			helpers.assert_eq(seen, { true, false, false, { false, "shortcut configuration is already owned" }, false })
			helpers.assert_eq(scope.pending(), false)
		end)
	end)

	helpers.it("(mutation-scope) a retry is pending and alone while it runs, and so is an undo", function()
		with_scope(function(scope, owners)
			local blocked, during = false, nil
			patch(owners.keyboard, "apply_configuration", function(real, ...)
				if during then during[#during + 1] = { scope.pending(), scope.retry_restore() } end
				if blocked then return false end
				return real(...)
			end)
			helpers.assert_eq(scope.apply("clear"), true)
			blocked = true
			helpers.assert_eq(scope.revert(), false)
			blocked, during = false, {}
			helpers.assert_eq(scope.retry_restore(), true)
			helpers.assert_eq(during[1], { true, false })
			during = nil
			helpers.assert_eq({ scope.apply("recommended") }, { true, true })
			during = {}
			helpers.assert_eq(scope.revert(), true)
			helpers.assert_eq(during[1], { true, false })
		end)
	end)

	helpers.it("(mutation-scope) an undo that cannot take the owners answers no and keeps nothing", function()
		with_scope(function(_, owners, controls, path)
			local acquire, blocked = owners.keyboard.acquire_configuration, false
			owners.keyboard.acquire_configuration = function(token)
				if blocked then return false end
				return acquire(token)
			end
			local scope = scope_on(controls, path)
			helpers.assert_eq(scope.apply("clear"), true)
			local cleared = Sandbox.read_bytes(path)
			blocked = true
			helpers.assert_eq(scope.revert(), false)
			helpers.assert_eq(scope.pending(), false)
			helpers.assert_eq(Sandbox.read_bytes(path), cleared)
			blocked = false
			helpers.assert_eq(scope.revert(), true)
			os.remove(path .. ".request")
		end)
	end)

	helpers.it("(mutation-scope) a refused undo answers no even though its owners are handed back", function()
		with_scope(function(scope, _, _, path)
			helpers.assert_eq(scope.apply("clear"), true)
			write(path, "# edited after the clear\n")
			helpers.assert_eq(scope.revert(), false)
		end)
	end)

	helpers.it("(mutation-scope) a transaction that keeps a debt keeps the owners", function()
		with_scope(function(scope, owners)
			local blocked = false
			patch(owners.keyboard, "apply_configuration", function(real, ...)
				if blocked then return false end
				return real(...)
			end)
			patch(owners.taps, "apply_configuration", function(real, ...)
				blocked = true
				real(...)
				return false
			end)
			helpers.assert_eq(scope.apply("clear"), false)
			helpers.assert_eq(owners.keyboard.set_action("primary_j", "enter"), false, "still owned")
			helpers.assert_eq(scope.pending(), true)
		end)
	end)
end)

--- The stored chord value nothing can run, which a user file may keep.
local OUTDATED = Fixture.SOURCE .. '[shortcuts.script_control]\nscript_altgr_enter = "retired"\n'

helpers.describe("shortcut scope: values the request does not own (Linux)", function()
	for label, only in pairs({ ["a full clear"] = false, ["a modifier group's clear"] = "keyboard_group:primary_" }) do
		helpers.it("(mutation-scope) " .. label .. " is not refused for an outdated chord the user stored", function()
			with_scope(function(_, _, controls, path)
				local scope = scope_on(controls, path, { only = only or nil })
				helpers.assert_eq({ scope.apply("clear") }, { true, true })
				os.remove(path .. ".request")
			end, OUTDATED)
		end)
	end

	for label, only in pairs({ ["a full clear"] = false, ["the chords' clear"] = "script_chords" }) do
		helpers.it("(mutation-scope) " .. label .. " keeps the parameter of an action it does not know", function()
			local source = Fixture.CHORDS_SOURCE:gsub("%[gesture_parameters%]\n",
				'[gesture_parameters]\nscript__script_altgr_enter__future = "kept"\nkeyboard__primary_j__future = "kept"\n')
			with_scope(function(_, _, controls, path)
				local scope = scope_on(controls, path, { only = only or nil })
				helpers.assert_eq({ scope.apply("clear") }, { true, true })
				local parameters = Codec.decode(Sandbox.read_bytes(path)).gesture_parameters
				helpers.assert_eq(parameters.script__script_altgr_enter__future, "kept")
				helpers.assert_eq(parameters.keyboard__primary_j__future, "kept")
				os.remove(path .. ".request")
			end, source)
		end)
	end
end)
