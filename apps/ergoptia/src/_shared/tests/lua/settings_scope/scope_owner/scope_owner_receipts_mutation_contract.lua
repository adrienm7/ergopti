--- _shared/tests/lua/settings_scope/scope_owner/scope_owner_receipts_mutation_contract.lua

--- ==============================================================================
--- MODULE: Scope Owner Receipt Contract
--- DESCRIPTION:
--- Every moment a transaction step can lose its field (another holder, a replaced
--- module, a dead backend, a moved field, a later generation) before, during and
--- after the native publication.
--- ==============================================================================

local ScopeOwner = require("settings.engine.scope.owner")

--- Runs body with a held field.
local function held_by(t, body)
		t.with_owner(function(subject, world)
			local owner = t.token(false)
			subject.scope_acquire(owner)
			body(subject, world, owner)
		end)
end

	--- Takes the field away in each possible way.
local function losses_of(t, subject, world)
		return {
			module = { function() package.loaded[t.SUBJECT] = {} end, function() package.loaded[t.SUBJECT] = subject end },
			live = { function() world.live = false end, function() world.live = true end },
		}
	end

local function register_capture_cases(helpers, t)
	local SUBJECT = t.SUBJECT
	local eq = t.eq
	local token = t.token
	local function held(body) return held_by(t, body) end
	local function losses(subject, world) return losses_of(t, subject, world) end
		helpers.it("captures only for its holder while the module and backend stay", function()
			held(function(subject, world, owner)
				world.steps = {}
				eq(subject.scope_capture(token(false)), nil)
				eq(world.steps, {}, "a foreign capture reads nothing")
				for label, loss in pairs(losses(subject, world)) do
					loss[1]()
					world.steps = {}
					eq(subject.scope_capture(owner), nil, label)
					eq(world.steps.state, nil, label .. " reads nothing")
					loss[2]()
					world.at("state", 1, loss[1])
					eq(subject.scope_capture(owner), nil, label .. " during the reading")
					loss[2]()
				end
				world.at("live", 2, function() error("native fault", 0) end)
				eq(subject.scope_capture(owner), nil)
				local receipt = subject.scope_capture(owner)
				eq({ type(receipt), next(receipt) }, { "table" }, "a receipt discloses nothing")
			end)
		end)

		helpers.it("refuses a state that is no table or names the protocol's own field", function()
			for _, bad in ipairs({ "state", { value = 1, module = {} } }) do
				local previous, module, state = package.loaded[SUBJECT], {}, { value = 1 }
				ScopeOwner.new({ name = SUBJECT, module = module }).install({ published = { "value" },
					state = function() return state end, accept = function() end, publish = function() end })
				package.loaded[SUBJECT] = module
				local owner = token(false)
				module.scope_acquire(owner)
				state = bad
				local receipt = module.scope_capture(owner)
				package.loaded[SUBJECT] = previous
				eq(receipt, nil)
			end
		end)

		helpers.it("applies the accepted values once and answers for what it observes", function()
			held(function(subject, world, owner)
				local receipt = subject.scope_capture(owner)
				eq(subject.scope_apply(token(false), receipt, "b"), false)
				eq(subject.scope_apply(owner, {}, "b"), false)
				for _, value in ipairs({ "z", "text", "extra", "raise" }) do
					eq(subject.scope_apply(owner, receipt, value), false, value)
				end
				eq({ world.published, world.scope.generation() }, { {}, 0 }, "a refused value publishes nothing")
				eq(subject.scope_apply(owner, receipt, "b"), true)
				eq({ world.published, world.value, world.second, world.scope.generation() }, { { { "b", 2 } }, "b", 2, 1 })
				eq(subject.scope_apply(owner, receipt, "b"), false, "one publication per receipt")
				eq(#world.published, 1)
			end)
		end)
end

local function register_moved_field_cases(helpers, t)
	local SUBJECT = t.SUBJECT
	local eq = t.eq
	local token = t.token
	local with_owner = t.with_owner
	local disruptions = t.disruptions
	local function held(body) return held_by(t, body) end
	local function losses(subject, world) return losses_of(t, subject, world) end
		helpers.it("refuses a publication once a captured field moved", function()
			held(function(subject, world, owner)
				local receipt = subject.scope_capture(owner)
				local original = { value = world.value, second = world.second, stable = world.stable, identity = world.identity }
				for field, moved in pairs({ value = "c", second = 5, stable = 5, identity = {} }) do
					world[field] = moved
					eq(subject.scope_apply(owner, receipt, "b"), false, field)
					world[field] = original[field]
				end
				local lost = losses(subject, world)
				for label, loss in pairs(lost) do
					loss[1]()
					eq(subject.scope_apply(owner, receipt, "b"), false, label)
					loss[2]()
				end
				world.at("state", 1, lost.module[1])
				eq(subject.scope_apply(owner, receipt, "b"), false, "replaced during the reading")
				lost.module[2]()
				eq({ world.published, world.scope.generation() }, { {}, 0 }, "no refused step writes")
				eq(subject.scope_apply(owner, receipt, "b"), true)
			end)
		end)

		helpers.it("compares identity fields raw and stable fields by value", function()
			with_owner(function(subject, world)
				local owner = token(false)
				local equal = { __eq = function() return true end }
				world.identity, world.stable = setmetatable({}, equal), setmetatable({}, equal)
				subject.scope_acquire(owner)
				local receipt = subject.scope_capture(owner)
				local identity = world.identity
				world.identity = setmetatable({}, equal)
				eq(subject.scope_apply(owner, receipt, "b"), false, "an equal impostor is another identity")
				world.identity, world.stable = identity, setmetatable({}, equal)
				eq(subject.scope_apply(owner, receipt, "b"), true, "an equal stable value is the same value")
				world.identity = setmetatable({}, equal)
				eq(subject.scope_restore(owner, receipt), false)
				world.identity, world.stable = identity, setmetatable({}, equal)
				eq(subject.scope_restore(owner, receipt), true)
			end)
		end)

		helpers.it("answers false when the field is lost during its publication", function()
			local cases = disruptions("c")
			cases.late_replaced = function(world) world.at("live", 2, function() package.loaded[SUBJECT] = {} end) end
			for label, change in pairs(cases) do
				held(function(subject, world, owner)
					local receipt = subject.scope_capture(owner)
					change(world)
					eq(subject.scope_apply(owner, receipt, "b"), label == "late_replaced", label)
					eq(#world.published, 1, label)
				end)
			end
		end)
end

local function register_restore_cases(helpers, t)
	local SUBJECT = t.SUBJECT
	local eq = t.eq
	local token = t.token
	local disruptions = t.disruptions
	local function held(body) return held_by(t, body) end
	local function losses(subject, world) return losses_of(t, subject, world) end
		helpers.it("restores what it published, once, and refuses a lost or moved field", function()
			held(function(subject, world, owner)
				local receipt = subject.scope_capture(owner)
				eq(subject.scope_restore(owner, receipt), true, "an unused receipt has nothing to undo")
				eq(world.published, {})
				world.value = "c"
				eq(subject.scope_restore(owner, receipt), false, "a value nobody of this receipt wrote")
				world.value = "a"
				subject.scope_apply(owner, receipt, "b")
				eq(subject.scope_restore(token(false), receipt), false)
				eq(subject.scope_restore(owner, {}), false)
				for field, moved in pairs({ value = "c", second = 9, stable = 9, identity = {} }) do
					local original = world[field]
					world[field] = moved
					eq(subject.scope_restore(owner, receipt), false, field)
					world[field] = original
				end
				for label, loss in pairs(losses(subject, world)) do
					loss[1]()
					world.steps = {}
					eq(subject.scope_restore(owner, receipt), false, label)
					if label == "live" then eq(world.steps.state, nil, "a dead backend is not read") end
					loss[2]()
					world.at("state", 1, loss[1])
					eq(subject.scope_restore(owner, receipt), false, label .. " during the reading")
					loss[2]()
				end
				eq(#world.published, 1, "no refused step writes")
				world.value = "a"
				eq(subject.scope_restore(owner, receipt), true, "a half-landed publication is restorable")
				eq({ world.published, world.value, world.second, world.scope.generation() }, { { { "b", 2 }, { "a", 1 } }, "a", 1, 2 })
				eq(subject.scope_restore(owner, receipt), true)
				eq(#world.published, 2, "a restored receipt writes nothing more")
				world.value = "b"
				eq(subject.scope_restore(owner, receipt), false, "a later value is not this receipt's")
				eq(subject.scope_apply(owner, receipt, "b"), false, "a restored receipt is spent")
			end)
		end)

		helpers.it("stays restorable after a refused or interrupted restoration", function()
			local cases = disruptions("b")
			for label, change in pairs(cases) do
				held(function(subject, world, owner)
					local receipt = subject.scope_capture(owner)
					subject.scope_apply(owner, receipt, "b")
					change(world)
					eq(subject.scope_restore(owner, receipt), false, label)
					eq({ #world.published, world.scope.generation() }, { 2, 1 }, label)
					world.refuse, world.interrupt, world.landed, world.live, world.stable = nil, nil, nil, true, 1
					package.loaded[SUBJECT] = subject
					eq(subject.scope_restore(owner, receipt), true, label)
					eq({ world.value, world.second }, { "a", 1 }, label)
				end)
			end
		end)
end

local function register_outdated_receipt_cases(helpers, t)
	local eq = t.eq
	local token = t.token
	local with_owner = t.with_owner
	local function held(body) return held_by(t, body) end
		helpers.it("invalidates every receipt an accepted change outdated", function()
			with_owner(function(subject, world)
				local owner = token(false)
				subject.scope_acquire(owner)
				local unused, applied = subject.scope_capture(owner), nil
				subject.scope_release(owner)
				world.scope.admit_change()
				subject.scope_acquire(owner)
				eq({ subject.scope_apply(owner, unused, "b"), subject.scope_restore(owner, unused) }, { false, false })
				applied = subject.scope_capture(owner)
				eq(subject.scope_apply(owner, applied, "b"), true)
				subject.scope_release(owner)
				world.scope.admit_change()
				subject.scope_acquire(owner)
				eq(subject.scope_restore(owner, applied), false)
				eq(world.value, "b")
			end)
		end)

		helpers.it("refuses a foreign holder's receipt", function()
			with_owner(function(subject, world)
				local first, second = token(false), token(false)
				subject.scope_acquire(first)
				local receipt = subject.scope_capture(first)
				subject.scope_release(first)
				subject.scope_acquire(second)
				eq({ subject.scope_apply(second, receipt, "b"), subject.scope_restore(second, receipt) }, { false, false })
				eq({ subject.scope_apply(first, receipt, "b"), subject.scope_restore(first, receipt) }, { false, false },
					"a released owner holds nothing")
				eq(world.published, {}, "neither owner changes the field")
				eq(subject.scope_forget(second, receipt), false)
				eq(subject.scope_forget(token(false), receipt), false)
				eq(subject.scope_forget(first, receipt), true, "its owner may forget it while another holds the field")
			end)
		end)

		helpers.it("forgets a receipt only once released, settled and outside a step", function()
			held(function(subject, world, owner)
				local receipt = subject.scope_capture(owner)
				eq(subject.scope_forget(owner, receipt), false)
				subject.scope_release(owner)
				eq(subject.scope_forget(owner, {}), false)
				owner.pending = function() return 1 end
				eq(subject.scope_forget(owner, receipt), false)
				owner.pending = function() return false end
				local seen
				world.at("ready", 1, function() seen = subject.scope_forget(owner, receipt) end)
				local other = token(false)
				subject.scope_acquire(other)
				eq(seen, false)
				subject.scope_release(other)
				eq({ subject.scope_forget(owner, receipt), subject.scope_forget(owner, receipt) }, { true, true })
				subject.scope_acquire(owner)
				eq({ subject.scope_apply(owner, receipt, "b"), subject.scope_restore(owner, receipt) }, { false, false })
				eq(world.published, {})
			end)
		end)
end

local function register_retention_cases(helpers, t)
	local eq = t.eq
	local token = t.token
	local with_owner = t.with_owner
	local function held(body) return held_by(t, body) end
		helpers.it("lets the captured values go with a forgotten receipt", function()
			with_owner(function(subject, world)
				local owner = token(false)
				subject.scope_acquire(owner)
				local receipt = subject.scope_capture(owner)
				subject.scope_release(owner)
				local probe = setmetatable({}, { __mode = "k" })
				probe[world.identity] = true
				world.identity = {}
				collectgarbage("collect"); collectgarbage("collect")
				eq(next(probe) ~= nil, true, "a live receipt retains its inverse")
				eq(subject.scope_forget(owner, receipt), true)
				collectgarbage("collect"); collectgarbage("collect")
				eq(next(probe), nil)
				eq(type(receipt), "table")
			end)
		end)

		helpers.it("does not vouch for a restoration while the module is replaced under the comparison", function()
			held(function(subject, world, owner)
				local same = { __eq = function() package.loaded[t.SUBJECT] = {}; return true end }
				world.stable = setmetatable({}, same)
				local receipt = subject.scope_capture(owner)
				eq(subject.scope_apply(owner, receipt, "b"), true)
				world.at("publish", 1, function() world.stable = setmetatable({}, same) end)
				eq(subject.scope_restore(owner, receipt), false)
			end)
		end)

		helpers.it("refuses every step from inside another one", function()
			held(function(subject, world, owner)
				local receipt = subject.scope_capture(owner)
				local seen
				world.at("publish", 1, function()
					seen = { subject.scope_acquire(token(false)), subject.scope_release(owner), subject.scope_capture(owner) == nil,
						subject.scope_apply(owner, receipt, "c"), subject.scope_restore(owner, receipt), subject.scope_forget(owner, receipt) }
				end)
				eq(subject.scope_apply(owner, receipt, "b"), true)
				eq(seen, { false, false, true, false, false, false })
				eq(world.value, "b")
			end)
		end)

		helpers.it("retains no receipt a transaction dropped", function()
			held(function(subject, _, owner)
				local probe = setmetatable({}, { __mode = "k" })
				probe[subject.scope_capture(owner)] = true
				collectgarbage("collect"); collectgarbage("collect")
				eq(next(probe), nil)
			end)
		end)
end

--- Registers the vectors in a driver suite.
--- @param helpers table Driver test API.
return function(helpers)
	local t = require("tests.lua.settings_scope.scope_owner.fixture")(helpers)
	helpers.describe("scope owner receipts (boundaries)", function()
		register_capture_cases(helpers, t)
		register_moved_field_cases(helpers, t)
		register_restore_cases(helpers, t)
		register_outdated_receipt_cases(helpers, t)
		register_retention_cases(helpers, t)
	end)
end
