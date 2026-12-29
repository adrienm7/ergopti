--- tests/unit/shortcuts/lifecycle/test_scope_native_refusals.lua

--- ==============================================================================
--- MODULE: A Shortcuts scope whose pair owner misbehaves (Linux)
--- DESCRIPTION:
--- A source that moved, a receipt that disagrees, a fence or a lease that
--- cannot be identified: the request is refused, the key pairs stay fenced and
--- the owner stays pending until an explicit retry settles it.
--- ==============================================================================

package.loaded["tests.support.settings.scope.shortcuts_scope_fixture"] = nil
local Fixture = require("tests.support.settings.scope.shortcuts_scope_fixture")
local helpers, Sandbox, with_scope = Fixture.helpers, Fixture.Sandbox, Fixture.with_scope

--- A new scope over owners wrapped by `wrap`, which also learns the lease token.
--- @param body function (scope, owners, lease, path, source)
--- @param wrap function (owners, lease) Installs the faults.
local function faulted(wrap, body)
	with_scope(function(_, owners, controls, path)
		local lease = {}
		local acquire = owners.combinations.acquire_configuration
		owners.combinations.acquire_configuration = function(token)
			lease.token = token
			return acquire(token)
		end
		wrap(owners, lease)
		local scope = require("shortcuts.engine.scope").new({ path = path, backup_path = path .. ".fault-backup",
			files = controls.files })
		body(scope, owners, lease, path, Sandbox.read_bytes(path))
		os.remove(path .. ".fault-backup")
	end)
end

--- Replaces one owner method, the replacement receiving the original first.
local function patch(owner, name, replacement)
	local original = owner[name]
	owner[name] = function(...) return replacement(original, ...) end
end

--- Refused, fenced, then settled by the retry once the fault is gone.
local function refused_then_settled(scope, owners, lease, path, source)
	helpers.assert_eq(scope.apply("clear"), false)
	helpers.assert_eq(scope.retry_restore(), true)
	helpers.assert_eq(scope.pending(), false)
	helpers.assert_eq(owners.combinations.owns_configuration(lease.token), false)
	helpers.assert_eq(Sandbox.read_bytes(path), source)
end

helpers.describe("shortcut scope: the pair owner's refusals (Linux)", function()
	helpers.it("(mutation-scope) a pair source that moved during the runtime change publishes nothing", function()
		local armed, moved = false, false
		faulted(function(owners)
			patch(owners.gestures, "apply_parameter_configuration", function(real, ...)
				if not moved then armed = true end
				return real(...)
			end)
			patch(owners.combinations, "configuration_source_matches", function(real, ...)
				if armed then armed, moved = false, true return false end
				return real(...)
			end)
		end, function(scope, _, _, path, source)
			helpers.assert_eq(scope.apply("clear"), false)
			helpers.assert_eq(moved, true)
			helpers.assert_eq(Sandbox.read_bytes(path), source)
		end)
	end)

	helpers.it("(mutation-scope) a delivery fence nothing can identify stops the request", function()
		local odd = true
		faulted(function(owners)
			patch(owners.combinations, "owns_delivery_fence", function(real, ...)
				if odd then odd = false return "yes" end
				return real(...)
			end)
		end, function(scope, _, _, path, source)
			helpers.assert_eq(scope.apply("clear"), false)
			helpers.assert_eq(Sandbox.read_bytes(path), source)
			helpers.assert_eq(scope.pending(), true)
		end)
	end)

	helpers.it("(mutation-scope) a refused opening of delivery leaves the pairs fenced", function()
		local refuse = true
		faulted(function(owners)
			patch(owners.combinations, "release_delivery_fence", function(real, ...)
				if refuse then refuse = false return false end
				return real(...)
			end)
		end, function(scope, owners, lease, path, source)
			helpers.assert_eq(scope.apply("clear"), false)
			-- The inverse restored the file and settled every owner again.
			helpers.assert_eq(Sandbox.read_bytes(path), source)
			helpers.assert_eq(scope.pending(), owners.combinations.owns_configuration(lease.token))
		end)
	end)

	helpers.it("(mutation-scope) a pair released despite its refusal is fenced again", function()
		local refuse, fenced = true, nil
		faulted(function(owners, lease)
			patch(owners.combinations, "release_configuration", function(real, token)
				if refuse then refuse = false real(token) return false end
				return real(token)
			end)
			patch(owners.taps, "apply_configuration", function(real, ...)
				if not refuse and fenced == nil then fenced = owners.combinations.owns_configuration(lease.token) end
				return real(...)
			end)
		end, function(scope, owners, lease, path, source)
			helpers.assert_eq(scope.apply("clear"), false)
			helpers.assert_eq(fenced, true, "the inverse runs with the pairs fenced")
			helpers.assert_eq(Sandbox.read_bytes(path), source)
		end)
	end)
end)

helpers.describe("shortcut scope: the pair receipt and lease (Linux)", function()
	for _, stage in ipairs({ "before the first release", "after the last release" }) do
		helpers.it("(mutation-scope) a pair receipt that disagrees " .. stage .. " refuses the request", function()
			local armed, spent = false, false
			faulted(function(owners)
				patch(owners.combinations, "release_configuration", function(real, token)
					local released = real(token)
					if stage == "before the first release" then armed = true end
					return released
				end)
				patch(owners.manager, "release_configuration", function(real, token)
					local released = real(token)
					if stage == "after the last release" then armed = true end
					return released
				end)
				patch(owners.combinations, "capture_edit_source", function(real, ...)
					local receipt = real(...)
					if armed and not spent and type(receipt) == "table" then
						spent = true
						return { path = "elsewhere.toml", status = receipt.status, content = receipt.content, guard = receipt.guard }
					end
					return receipt
				end)
			end, function(scope, _, _, path, source)
				helpers.assert_eq(scope.apply("clear"), false)
				helpers.assert_eq(spent, true)
				helpers.assert_eq(Sandbox.read_bytes(path), source)
			end)
		end)
	end

	helpers.it("(mutation-scope) a retry that cannot take an owner back says so", function()
		local blocked = true
		faulted(function(owners)
			patch(owners.manager, "release_configuration", function(real, token)
				if blocked then return false end
				return real(token)
			end)
			patch(owners.keyboard, "acquire_configuration", function(real, token)
				if blocked == "kept" then return false end
				local accepted = real(token)
				return accepted
			end)
			patch(owners.keyboard, "release_configuration", function(real, token)
				local released = real(token)
				if blocked == true then blocked = "kept" end
				return released
			end)
		end, function(scope)
			helpers.assert_eq(scope.apply("clear"), false)
			helpers.assert_eq(scope.retry_restore(), false)
			helpers.assert_eq(scope.pending(), true)
			blocked = false
			helpers.assert_eq(scope.retry_restore(), true)
			helpers.assert_eq(scope.pending(), false)
		end)
	end)
end)

helpers.describe("shortcut scope: a pair lease that cannot be read (Linux)", function()
	for _, moment in ipairs({ "after the refusal", "after taking the pairs back" }) do
		helpers.it("(mutation-scope) a pair lease that cannot be read " .. moment .. " stays pending", function()
			local state = { refused = false, unreadable = moment == "after the refusal" and 1 or 2 }
			faulted(function(owners)
				patch(owners.manager, "release_configuration", function(real, token)
					if not state.refused then state.refused = true return false end
					return real(token)
				end)
				patch(owners.combinations, "owns_configuration", function(real, token)
					if state.refused and state.unreadable > 0 then
						state.unreadable = state.unreadable - 1
						if moment == "after the refusal" or state.unreadable == 0 then error("unreadable") end
						return false
					end
					return real(token)
				end)
			end, function(scope, owners, lease, path, source)
				helpers.assert_eq(scope.apply("clear"), false)
				helpers.assert_eq(scope.pending(), true)
				helpers.assert_eq(scope.retry_restore() or scope.retry_restore(), true)
				helpers.assert_eq(scope.pending(), false)
				helpers.assert_eq(Sandbox.read_bytes(path), source)
			end)
		end)
	end
end)

helpers.describe("shortcut scope: what a retry and an undo keep (Linux)", function()
	helpers.it("(mutation-scope) a retry after a refusal stops no program a second time", function()
		local blocked, stops = true, 0
		faulted(function(owners)
			patch(owners.manager, "release_configuration", function(real, token)
				if blocked then return false end
				return real(token)
			end)
			patch(owners.gestures, "stop_programs", function(real)
				stops = stops + 1
				return real()
			end)
		end, function(scope, owners, lease, path, source)
			helpers.assert_eq(scope.apply("clear"), false)
			local before = stops
			blocked = false
			helpers.assert_eq(scope.retry_restore(), true)
			helpers.assert_eq(stops, before, "the programs were stopped once and stay stopped")
			helpers.assert_eq(Sandbox.read_bytes(path), source)
		end)
	end)

	helpers.it("(mutation-scope) a refused undo keeps every owner until it can finish", function()
		local refuse = false
		faulted(function(owners)
			patch(owners.keyboard, "apply_configuration", function(real, ...)
				if refuse then return false end
				return real(...)
			end)
		end, function(scope, owners)
			helpers.assert_eq(scope.apply("clear"), true)
			refuse = true
			helpers.assert_eq(scope.revert(), false)
			helpers.assert_eq(scope.pending(), true)
			helpers.assert_eq(owners.keyboard.set_action("primary_j", "enter"), false, "still owned")
			refuse = false
			helpers.assert_eq(scope.retry_restore(), true)
			helpers.assert_eq(scope.pending(), false)
		end)
	end)

	helpers.it("(mutation-scope) an undo is pending from its first acquisition on", function()
		local scope_under_test, seen = nil, {}
		faulted(function(owners)
			patch(owners.combinations, "acquire_configuration", function(real, token)
				if scope_under_test then seen[#seen + 1] = scope_under_test.pending() end
				return real(token)
			end)
		end, function(scope)
			helpers.assert_eq(scope.apply("clear"), true)
			scope_under_test = scope
			helpers.assert_eq(scope.revert(), true)
			helpers.assert_eq(seen[1], true)
		end)
	end)
end)

helpers.describe("shortcut scope: a retry that stays refused (Linux)", function()
	for _, port in ipairs({ "release_configuration", "release_delivery_fence" }) do
		helpers.it("(mutation-scope) two refusals of " .. port .. " still leave the retry its pair lease", function()
			local refusals = 2
			faulted(function(owners)
				patch(owners.combinations, port, function(real, token)
					if refusals > 0 then
						refusals = refusals - 1
						if port == "release_configuration" then real(token) end
						return false
					end
					return real(token)
				end)
			end, function(scope, owners, lease, path, source)
				helpers.assert_eq(scope.apply("clear"), false)
				helpers.assert_eq(owners.combinations.owns_configuration(lease.token), true, "fenced until the retry")
				helpers.assert_eq(scope.retry_restore(), true)
				helpers.assert_eq(Sandbox.read_bytes(path), source)
				helpers.assert_eq(owners.combinations.owns_configuration(lease.token), false)
			end)
		end)
	end
end)

helpers.describe("shortcut scope: an owner that does not come back (Linux)", function()
	helpers.it("(mutation-scope) a retry that cannot read the pair lease answers no", function()
		local refused, unreadable = false, false
		faulted(function(owners)
			patch(owners.manager, "release_configuration", function(real, token)
				if not refused then refused, unreadable = true, true return false end
				return real(token)
			end)
			patch(owners.combinations, "owns_configuration", function(real, token)
				if unreadable then error("unreadable") end
				return real(token)
			end)
		end, function(scope)
			helpers.assert_eq(scope.apply("clear"), false)
			helpers.assert_eq(scope.retry_restore(), false)
			helpers.assert_eq(scope.pending(), true)
			unreadable = false
			helpers.assert_eq(scope.retry_restore() or scope.retry_restore(), true, "readable again, it settles")
		end)
	end)

	helpers.it("(mutation-scope) an owner that cannot be taken back keeps the retry refused", function()
		local state = "failing"
		faulted(function(owners)
			local snapshot = owners.combinations.configuration_snapshot
			owners.combinations.configuration_snapshot = function(...)
				if state == "failing" then return nil end
				return snapshot(...)
			end
			patch(owners.manager, "release_configuration", function(real, token)
				if state ~= "clear" then state = "stuck" return false end
				return real(token)
			end)
			patch(owners.keyboard, "acquire_configuration", function(real, token)
				if state == "stuck" then return false end
				return real(token)
			end)
		end, function(scope)
			helpers.assert_eq(scope.apply("clear"), false)
			helpers.assert_eq(scope.retry_restore(), false, "the keyboard owner is not back")
			state = "clear"
			helpers.assert_eq(scope.retry_restore(), true)
			helpers.assert_eq(scope.pending(), false)
		end)
	end)

	helpers.it("(mutation-scope) a scope without a pair owner answers a refused acquisition", function()
		with_scope(function(_, owners, controls, path)
			local Manifest = require("menu.engine.manifest_reader")
			local manifest = setmetatable({ find_entry_by_path = function() return nil end }, { __index = Manifest })
			local blocked, release = true, owners.manager.release_configuration
			owners.manager.release_configuration = function(token)
				if blocked then return false end
				return release(token)
			end
			local acquire = owners.keyboard.acquire_configuration
			owners.keyboard.acquire_configuration = function(token)
				if blocked then return false end
				return acquire(token)
			end
			local scope = require("shortcuts.engine.scope").new({ path = path, backup_path = path .. ".bare",
				files = controls.files, manifest = manifest })
			helpers.assert_eq(scope.apply("clear"), false)
			helpers.assert_eq(scope.pending(), true)
			blocked = false
			helpers.assert_eq(scope.retry_restore(), true)
			helpers.assert_eq(scope.pending(), false)
			os.remove(path .. ".bare")
		end)
	end)
end)
