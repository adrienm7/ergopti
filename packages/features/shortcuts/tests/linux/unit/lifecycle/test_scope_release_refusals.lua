--- tests/unit/shortcuts/lifecycle/test_scope_release_refusals.lua

--- ==============================================================================
--- MODULE: A Shortcuts scope that cannot prove it may hand back its owners (Linux)
--- DESCRIPTION:
--- After the file is written, or after a refused write is undone, the scope
--- releases its owners one by one and checks the file at each step. A check that
--- fails refuses the request, keeps the key pairs fenced and takes back what a
--- refused release left half open.
--- ==============================================================================

package.loaded["tests.support.settings.scope.shortcuts_scope_fixture"] = nil
local Fixture = require("tests.support.settings.scope.shortcuts_scope_fixture")
local helpers, Sandbox, with_scope = Fixture.helpers, Fixture.Sandbox, Fixture.with_scope

--- The seven owners a request takes, with their acquire and release ports.
local PORTS = {
	{ "manager" }, { "url" }, { "keyboard" }, { "taps" }, { "chords" }, { "combinations" },
	{ "gestures", "acquire_parameter_configuration", "release_parameter_configuration" },
}

--- Replaces one owner method, the replacement receiving the original first.
local function patch(owner, name, replacement)
	local original = owner[name]
	owner[name] = function(...) return replacement(original, ...) end
end

--- Records which owners the scope holds.
--- @param owners table Real owners.
--- @param world table Gains `held` (name -> boolean) and the pair lease token.
local function record_ownership(owners, world)
	for _, port in ipairs(PORTS) do
		local name, acquire, release = port[1], port[2] or "acquire_configuration", port[3] or "release_configuration"
		patch(owners[name], acquire, function(real, token)
			local accepted = real(token)
			if accepted == true then world.held[name] = true end
			if name == "combinations" then world.token = token end
			return accepted
		end)
		patch(owners[name], release, function(real, token)
			local accepted = real(token)
			if accepted == true then world.held[name] = false end
			return accepted
		end)
	end
end

local function held_count(world)
	local count = 0
	for _, held in pairs(world.held) do if held then count = count + 1 end end
	return count
end

--- Runs one request whose fault becomes active when the file is published.
--- @param refused boolean Whether the publication itself is refused.
--- @param fault function (owners, world) Installs the fault, which reads world.armed.
--- @param body function (scope, world, owners, path, source)
local function request(refused, fault, body)
	with_scope(function(_, owners, controls, path)
		local world = { held = {}, armed = false }
		record_ownership(owners, world)
		fault(owners, world)
		controls.before_publish = function(target)
			if target ~= path or world.published then return end
			world.published, world.armed = true, true
			if refused then controls.refuse = path end
		end
		local scope = require("shortcuts.engine.scope").new({ path = path, backup_path = path .. ".release",
			files = controls.files })
		body(scope, world, owners, path, Sandbox.read_bytes(path))
		os.remove(path .. ".release")
	end)
end

--- Fires once, at the armed stage.
local function once(world)
	if not world.armed or world.fired then return false end
	world.fired = true
	return true
end

--- Drops the pair lease behind the scope's back, as a native revocation does.
local function revoke(owners, world)
	owners.combinations.release_configuration(world.token)
end

--- The retry settles the request and hands every owner back.
local function settles(scope, world, path, source)
	helpers.assert_eq(scope.retry_restore(), true)
	helpers.assert_eq(scope.pending(), false)
	helpers.assert_eq(held_count(world), 0)
	helpers.assert_eq(Sandbox.read_bytes(path), source)
end

--- Checks made before the pairs are released; each one also loses the pair lease.
local BEFORE_RELEASE = {
	["the running parameters disagree with the file"] = function(owners, world)
		patch(owners.gestures, "parameter_configuration_matches", function(real, token, document, recognizes)
			if once(world) then
				revoke(owners, world)
				document.gesture_parameters = { keyboard__primary_j__open_url = "https://elsewhere.example" }
			end
			return real(token, document, recognizes)
		end)
	end,
	["the pair source moved"] = function(owners, world)
		patch(owners.combinations, "configuration_source_matches", function(real, ...)
			if once(world) then revoke(owners, world) return false end
			return real(...)
		end)
	end,
}

helpers.describe("shortcut scope: a check before the pairs are released (Linux)", function()
	for label, fault in pairs(BEFORE_RELEASE) do
		helpers.it("(mutation-scope) after an undone write, " .. label .. ": the pairs are taken back", function()
			request(true, fault, function(scope, world, _, path, source)
				helpers.assert_eq(scope.apply("clear"), false)
				helpers.assert_eq(held_count(world), #PORTS, "nothing is handed back before the check")
				helpers.assert_eq(scope.pending(), true)
				settles(scope, world, path, source)
			end)
		end)
	end

	helpers.it("(mutation-scope) an undone write whose restored file cannot be decoded takes the pairs back", function()
		request(true, function(owners, world)
			patch(owners.combinations, "configuration_source", function(real, token)
				local frame = real(token)
				if once(world) then
					revoke(owners, world)
					return { path = frame.path, status = frame.status, content = "[broken" }
				end
				return frame
			end)
		end, function(scope, world, _, path, source)
			helpers.assert_eq(scope.apply("clear"), false)
			helpers.assert_eq(world.held.combinations, true)
			settles(scope, world, path, source)
		end)
	end)

	helpers.it("(mutation-scope) parameters that disagree stop the release before any owner leaves", function()
		request(true, function(owners, world)
			patch(owners.gestures, "parameter_configuration_matches", function(real, token, document, recognizes)
				if once(world) then
					document.gesture_parameters = { keyboard__primary_j__open_url = "https://elsewhere.example" }
				end
				return real(token, document, recognizes)
			end)
		end, function(scope, world, _, path, source)
			helpers.assert_eq(scope.apply("clear"), false)
			helpers.assert_eq(held_count(world), #PORTS)
			settles(scope, world, path, source)
		end)
	end)

	helpers.it("(mutation-scope) a written file is checked against the running parameters", function()
		request(false, BEFORE_RELEASE["the running parameters disagree with the file"], function(scope, world, _, path, source)
			helpers.assert_eq(scope.apply("clear"), false)
			helpers.assert_eq(Sandbox.read_bytes(path), source)
			helpers.assert_eq(scope.pending(), false)
			helpers.assert_eq(held_count(world), 0)
		end)
	end)

	helpers.it("(mutation-scope) a refused write over a file that did not exist yet settles at once", function()
		with_scope(function(_, _, controls, path)
			os.remove(path)
			controls.refuse = path
			local scope = require("shortcuts.engine.scope").new({ path = path, backup_path = path .. ".absent",
				files = controls.files })
			helpers.assert_eq(scope.apply("clear"), false)
			helpers.assert_eq(scope.pending(), false)
		end, "")
	end)
end)

--- A port claiming it released the pairs while it still holds them.
local function lying_pair_release(owners, world, source_moved)
	local honest, matches = false, 0
	patch(owners.combinations, "release_configuration", function(real, token)
		if once(world) then world.lied = true return true end
		return real(token)
	end)
	patch(owners.combinations, "configuration_source_matches", function(real, ...)
		if world.lied and not honest then
			matches = matches + 1
			if source_moved and matches == 1 then honest = true return false end
		end
		return real(...)
	end)
end

helpers.describe("shortcut scope: pairs still held after their release (Linux)", function()
	helpers.it("(mutation-scope) a source that moved meanwhile refuses, and the retry frees the pairs", function()
		request(true, function(owners, world) lying_pair_release(owners, world, true) end,
			function(scope, world, owners, path, source)
				helpers.assert_eq(scope.apply("clear"), false)
				settles(scope, world, path, source)
				helpers.assert_eq(owners.combinations.owns_configuration(world.token), false)
			end)
	end)

	helpers.it("(mutation-scope) an unchanged source hands the other owners back before refusing", function()
		request(true, function(owners, world) lying_pair_release(owners, world, false) end,
			function(scope, world)
				helpers.assert_eq(scope.apply("clear"), false)
				helpers.assert_eq(world.held.manager, false)
				helpers.assert_eq(world.held.keyboard, false)
				helpers.assert_eq(world.held.combinations, true)
			end)
	end)
end)

--- Receipts differing from the written file in one respect only.
local DISAGREEMENTS = {
	["another status"] = function(receipt) receipt.status = "absent" end,
	["other bytes"] = function(receipt) receipt.content = "other = 1\n" end,
	["a guard that no longer holds"] = function(receipt) receipt.guard = function() return false end end,
}

--- Alters the pair receipt once, at the first release or after the last one.
local function altered_receipt(alter, after_last)
	return function(owners, world)
		patch(owners.manager, "release_configuration", function(real, token)
			local released = real(token)
			if world.armed then world.last_released = true end
			return released
		end)
		patch(owners.combinations, "capture_edit_source", function(real, ...)
			local receipt = real(...)
			if receipt and (not after_last or world.last_released) and once(world) then
				local copy = { path = receipt.path, status = receipt.status, content = receipt.content, guard = receipt.guard }
				alter(copy)
				return copy
			end
			return receipt
		end)
	end
end

--- Checks of the parameter guard, once every owner is released.
local GUARDS = {
	["no parameter guard can be captured"] = function() return nil end,
	["the parameter guard no longer holds"] = function() return function() return false end end,
}

local function altered_guard(replacement)
	return function(owners, world)
		patch(owners.gestures, "capture_parameter_source_guard", function(real, ...)
			if once(world) then return replacement() end
			return real(...)
		end)
	end
end

local LATE_FAULTS = {}
for label, alter in pairs(DISAGREEMENTS) do
	LATE_FAULTS[label .. " at the first release"] = altered_receipt(alter, false)
	LATE_FAULTS[label .. " after the last release"] = altered_receipt(alter, true)
end
for label, replacement in pairs(GUARDS) do LATE_FAULTS[label] = altered_guard(replacement) end

helpers.describe("shortcut scope: a check while or after the owners are released (Linux)", function()
	for label, fault in pairs(LATE_FAULTS) do
		helpers.it("(mutation-scope) after a written file, " .. label .. " undoes the write", function()
			request(false, fault, function(scope, world, _, path, source)
				helpers.assert_eq(scope.apply("clear"), false)
				helpers.assert_eq(world.fired, true)
				helpers.assert_eq(Sandbox.read_bytes(path), source)
			end)
		end)

		helpers.it("(mutation-scope) after an undone write, " .. label .. " keeps the pairs fenced", function()
			request(true, fault, function(scope, world, _, path, source)
				helpers.assert_eq(scope.apply("clear"), false)
				helpers.assert_eq(world.fired, true)
				helpers.assert_eq(world.held.combinations, true)
				settles(scope, world, path, source)
			end)
		end)
	end
end)

helpers.describe("shortcut scope: one owner refuses its release (Linux)", function()
	for _, port in ipairs(PORTS) do
		local name, release = port[1], port[3] or "release_configuration"
		helpers.it("(mutation-scope) a refusal of " .. name .. " takes back every owner already released", function()
			request(true, function(owners, world)
				patch(owners[name], release, function(real, token)
					if once(world) then return false end
					return real(token)
				end)
			end, function(scope, world, _, path, source)
				helpers.assert_eq(scope.apply("clear"), false)
				helpers.assert_eq(held_count(world), #PORTS)
				settles(scope, world, path, source)
			end)
		end)
	end
end)

helpers.describe("shortcut scope: a delivery fence lost before it opens (Linux)", function()
	--- The fence answers "not mine" once, when the scope is about to open it.
	local function lost_fence(owners, world)
		patch(owners.manager, "release_configuration", function(real, token)
			local released = real(token)
			if world.armed then world.last_released = true end
			return released
		end)
		patch(owners.combinations, "owns_delivery_fence", function(real, token)
			if world.last_released and once(world) then return false end
			return real(token)
		end)
	end

	helpers.it("(mutation-scope) the write is undone and no owner is handed back over an edited file", function()
		request(false, lost_fence, function(scope, world, _, path, source)
			helpers.assert_eq(scope.apply("clear"), false)
			helpers.assert_eq(world.fired, true)
			helpers.assert_eq(Sandbox.read_bytes(path), source)
			helpers.assert_eq(scope.pending(), true)
			helpers.assert_eq(held_count(world), #PORTS)
			local handle = assert(io.open(path, "wb"))
			handle:write(source .. "# edited meanwhile\n")
			handle:close()
			helpers.assert_eq(scope.retry_restore(), false)
			helpers.assert_eq(scope.retry_restore(), false)
			handle = assert(io.open(path, "wb"))
			handle:write(source)
			handle:close()
			helpers.assert_eq(scope.retry_restore() or scope.retry_restore(), true)
			helpers.assert_eq(scope.pending(), false)
			helpers.assert_eq(held_count(world), 0)
		end)
	end)
end)

helpers.describe("shortcut scope: what a refusal asks of the pair owner (Linux)", function()
	--- The check before the release fails while the lease is still held.
	local function source_moved(owners, world)
		patch(owners.combinations, "acquire_configuration", function(real, token)
			if world.fired then world.again = (world.again or 0) + 1 end
			return real(token)
		end)
		patch(owners.combinations, "configuration_source_matches", function(real, ...)
			if once(world) then return false end
			return real(...)
		end)
	end

	helpers.it("(mutation-scope) a lease still held is not installed a second time", function()
		request(false, source_moved, function(scope, world)
			helpers.assert_eq(scope.apply("clear"), false)
			-- The undo takes the pairs once; the refusal itself takes nothing.
			helpers.assert_eq(world.again, 1)
		end)
	end)

	--- Answers a non-Boolean once to the lease question of a refusal.
	local function odd_answer(skip)
		return function(owners, world)
			patch(owners.gestures, "capture_parameter_source_guard", function(real, ...)
				if once(world) then
					local left = skip
					patch(owners.combinations, "owns_configuration", function(owns, token)
						left = left - 1
						if left == -1 then return "yes" end
						return owns(token)
					end)
					return nil
				end
				return real(...)
			end)
		end
	end

	for label, skip in pairs({ ["before"] = 0, ["after"] = 1 }) do
		helpers.it("(mutation-scope) an odd lease answer " .. label .. " taking the pairs back waits for a retry", function()
			request(false, odd_answer(skip), function(scope, world, _, path, source)
				helpers.assert_eq(scope.apply("clear"), false)
				helpers.assert_eq(scope.pending(), true)
				helpers.assert_eq(scope.retry_restore() or scope.retry_restore(), true)
				helpers.assert_eq(held_count(world), 0)
				helpers.assert_eq(Sandbox.read_bytes(path), source)
			end)
		end)
	end

	helpers.it("(mutation-scope) a retry that cannot take a released owner back answers no", function()
		local blocked = true
		request(true, function(owners, world)
			patch(owners.keyboard, "release_configuration", function(real, token)
				if once(world) then return false end
				return real(token)
			end)
			patch(owners.chords, "acquire_configuration", function(real, token)
				if world.fired and blocked then return false end
				return real(token)
			end)
		end, function(scope, world, _, path, source)
			helpers.assert_eq(scope.apply("clear"), false)
			helpers.assert_eq(scope.retry_restore(), false)
			helpers.assert_eq(scope.pending(), true)
			blocked = false
			settles(scope, world, path, source)
		end)
	end)
end)

helpers.describe("shortcut scope: an undo of the runtime that is refused (Linux)", function()
	local CASES = { { "manager", "apply_configuration", 1 }, { "manager", "apply_configuration", 2 },
		{ "keyboard", "apply_configuration", 1 }, { "taps", "apply_configuration", 1 },
		{ "chords", "apply_configuration", 1 }, { "combinations", "apply_configuration", 1 },
		{ "gestures", "apply_parameter_configuration", 1 } }
	for _, case in ipairs(CASES) do
		local name, method, call = case[1], case[2], case[3]
		helpers.it("(mutation-scope) a refused change " .. call .. " of " .. name .. " keeps the request pending", function()
			local asked = 0
			request(true, function(owners, world)
				patch(owners[name], method, function(real, ...)
					local accepted = real(...)
					if not world.armed then return accepted end
					asked = asked + 1
					if asked == call then return false end
					return accepted
				end)
			end, function(scope, world, _, path, source)
				helpers.assert_eq(scope.apply("clear"), false)
				helpers.assert_eq(scope.pending(), true)
				settles(scope, world, path, source)
			end)
		end)
	end
end)

helpers.describe("shortcut scope: pairs that cannot be taken back after a written file (Linux)", function()
	helpers.it("(mutation-scope) the retry finishes without a lease the scope never got back", function()
		local refusals, blocked = 0, false
		request(false, function(owners, world)
			patch(owners.gestures, "capture_parameter_source_guard", function(real, ...)
				if world.armed and refusals < 2 then
					refusals = refusals + 1
					blocked = refusals == 2
					return nil
				end
				return real(...)
			end)
			patch(owners.combinations, "acquire_configuration", function(real, token)
				if blocked then return false end
				return real(token)
			end)
		end, function(scope, world, _, path, source)
			helpers.assert_eq(scope.apply("clear"), false)
			helpers.assert_eq(scope.pending(), true)
			helpers.assert_eq(world.held.combinations, false, "the native side refused to lease the pairs again")
			settles(scope, world, path, source)
		end)
	end)
end)
