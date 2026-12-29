--- tests/unit/shortcuts/lifecycle/test_scope_acquisition_refusals.lua

--- ==============================================================================
--- MODULE: A Shortcuts request that cannot take its owners (Linux)
--- DESCRIPTION:
--- A lease, a fence or a running program that refuses: the request answers no
--- with its reason, publishes nothing and keeps only what it cannot yet prove
--- it gave back.
--- ==============================================================================

package.loaded["tests.support.settings.scope.shortcuts_scope_fixture"] = nil
local Fixture = require("tests.support.settings.scope.shortcuts_scope_fixture")
local helpers, Sandbox, with_scope = Fixture.helpers, Fixture.Sandbox, Fixture.with_scope

local REASON = "shortcut configuration acquisition refused"

local function patch(owner, name, replacement)
	local original = owner[name]
	owner[name] = function(...) return replacement(original, ...) end
end

--- A new scope on the fixture's file.
local function scope_on(controls, path)
	return require("shortcuts.engine.scope").new({ path = path, backup_path = path .. ".request",
		files = controls.files })
end

--- A refused request: the answer, its reason, an untouched file and no debt.
local function assert_refused(scope, path, source, reason)
	local committed, detail = scope.apply("clear")
	helpers.assert_eq(committed, false)
	helpers.assert_true(tostring(detail):find(reason, 1, true) ~= nil, tostring(detail))
	helpers.assert_eq(Sandbox.read_bytes(path), source)
	helpers.assert_eq(scope.pending(), false)
end

helpers.describe("shortcut scope: an acquisition that is refused (Linux)", function()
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

	for _, name in ipairs({ "manager", "keyboard", "taps", "chords" }) do
		helpers.it("(mutation-scope) " .. name .. " refusing to be taken changes nothing", function()
			with_scope(function(_, owners, controls, path)
				patch(owners[name], "acquire_configuration", function() return false end)
				local applied = 0
				patch(owners.combinations, "apply_configuration", function(real, ...)
					applied = applied + 1
					return real(...)
				end)
				assert_refused(scope_on(controls, path), path, Sandbox.read_bytes(path), REASON)
				helpers.assert_eq(applied, 0)
			end)
		end)
	end

	helpers.it("(mutation-scope) a fence nothing can identify takes no other owner", function()
		with_scope(function(_, owners, controls, path)
			patch(owners.combinations, "owns_delivery_fence", function() return "yes" end)
			local taken = 0
			patch(owners.keyboard, "acquire_configuration", function(real, token)
				taken = taken + 1
				return real(token)
			end)
			local committed, detail = scope_on(controls, path).apply("clear")
			helpers.assert_eq({ committed, detail }, { false, REASON })
			helpers.assert_eq(taken, 0)
		end)
	end)

	helpers.it("(mutation-scope) a lease taken without being held is not reported as taken", function()
		with_scope(function(_, owners, controls, path)
			patch(owners.combinations, "acquire_configuration", function() return true end)
			local scope = scope_on(controls, path)
			assert_refused(scope, path, Sandbox.read_bytes(path), REASON)
		end)
	end)

end)

helpers.describe("shortcut scope: a lease or a program that cannot be settled (Linux)", function()
	helpers.it("(mutation-scope) an unreadable pair lease keeps the request pending", function()
		for _, answer in ipairs({ function() error("lease") end, function() return "yes" end }) do
			with_scope(function(scope, owners, _, path)
				local owns, broken, lease = owners.combinations.owns_configuration, true, nil
				owners.combinations.owns_configuration = function(token)
					lease = token
					if broken then return answer() end
					return owns(token)
				end
				local committed, detail = scope.apply("clear")
				helpers.assert_eq({ committed, detail }, { false, REASON })
				helpers.assert_eq(scope.pending(), true)
				helpers.assert_eq(scope.apply("clear"), false)
				helpers.assert_eq(scope.retry_restore(), false, "still unreadable")
				broken = false
				helpers.assert_eq(scope.retry_restore(), true)
				helpers.assert_eq(scope.pending(), false)
				helpers.assert_eq(owns(lease), false, "the lease the request took is given back")
				helpers.assert_eq({ scope.apply("clear") }, { true, true })
				os.remove(path .. ".request")
			end)
		end
	end)

	helpers.it("(mutation-scope) a lease never taken does not block the retry", function()
		with_scope(function(_, owners, controls, path)
			local owns, broken = owners.combinations.owns_configuration, true
			owners.combinations.owns_configuration = function(token)
				if broken then error("lease") end
				return owns(token)
			end
			owners.combinations.acquire_configuration = function() return false end
			local scope = scope_on(controls, path)
			helpers.assert_eq(scope.apply("clear"), false)
			broken = false
			helpers.assert_eq(scope.retry_restore(), true)
			helpers.assert_eq(scope.pending(), false)
		end)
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
