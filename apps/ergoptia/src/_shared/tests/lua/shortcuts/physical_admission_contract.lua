--- _shared/tests/lua/shortcuts/physical_admission_contract.lua

--- ==============================================================================
--- MODULE: Physical Shortcut Admission Contract
--- DESCRIPTION:
--- A physical slot is admitted only when nothing else claims its key and the
--- native owner acknowledges it: each sort of claim, the incomplete ones, and
--- the update rows captured before admission. Registered by both Lua drivers.
--- ==============================================================================

local M = {}

local function request(mods)
	return { slot = "physical_ctrl_KeyJ", action = "copy", code = 36, mods = mods or { ctrl = true },
		aliases = { j = true } }
end

local function register_conflicts(helpers)
	local Conflicts = require("shortcuts.engine.physical_conflicts")

	--- One claim against the request: the answer and the claimant named.
	local function judge(claim, mods)
		return { Conflicts.conflicts(request(mods), { claim }) }
	end

	helpers.describe("physical shortcut collisions (shared contract)", function()
		helpers.it("(physical-admission) a logical claim collides only on the same letter and modifiers", function()
			local claim = { binding = "other", kind = "logical", key = "j", mods = { ctrl = true } }
			helpers.assert_eq(judge(claim), { true, "other" })
			claim.mods = { ctrl = true, shift = true }
			helpers.assert_eq(judge(claim), { false })
			claim.mods, claim.key = { ctrl = true }, "k"
			helpers.assert_eq(judge(claim), { false })
		end)

		helpers.it("(physical-admission) a chord claim collides only on the same key and modifiers", function()
			local claim = { binding = "other", kind = "chord", code = 36, mods = { ctrl = true } }
			helpers.assert_eq(judge(claim), { true, "other" })
			claim.mods = { alt = true }
			helpers.assert_eq(judge(claim), { false })
			claim.mods, claim.code = { ctrl = true }, 37
			helpers.assert_eq(judge(claim), { false })
		end)

		helpers.it("(physical-admission) a plain-key prefix leaves every modified press unknown", function()
			local claim = { binding = "other", kind = "prefix", codes = { 1, 36 }, unmodified_only = true }
			helpers.assert_eq(judge(claim, {}), { true, "other" })
			for _, role in ipairs({ "ctrl", "alt", "shift", "super" }) do
				helpers.assert_eq(judge(claim, { [role] = true }), {}, role)
			end
			claim.unmodified_only = false
			helpers.assert_eq(judge(claim, { shift = true }), { true, "other" })
			claim.codes = { 1 }
			helpers.assert_eq(judge(claim, {}), { false })
		end)

		helpers.it("(physical-admission) each modifier alone tells two chords apart", function()
			for _, role in ipairs({ "ctrl", "alt", "shift", "super" }) do
				local claim = { binding = "other", kind = "chord", code = 36, mods = { [role] = true } }
				helpers.assert_eq(judge(claim, {}), { false }, role)
				helpers.assert_eq(judge(claim, { [role] = true }), { true, "other" }, role)
			end
		end)

		helpers.it("(physical-admission) a claim of an unknown kind is unknown, whatever it lists", function()
			helpers.assert_eq(judge({ binding = "a", kind = "other", codes = { 36 } }), {})
		end)

	end)
end

local function register_unknown_claims(helpers)
	local Conflicts = require("shortcuts.engine.physical_conflicts")

	--- One claim against the request.
	local function judge(claim, mods)
		return { Conflicts.conflicts(request(mods), { claim }) }
	end

	helpers.describe("physical collision unknowns (shared contract)", function()
		helpers.it("(physical-admission) its own binding and the none action claim nothing", function()
			local own = { binding = "keyboard__physical_ctrl_KeyJ", kind = "chord", code = 36, mods = { ctrl = true } }
			helpers.assert_eq(judge(own), { false })
			local none = request()
			none.action = "none"
			helpers.assert_eq({ Conflicts.conflicts(none, { { binding = 1 } }) }, { false })
		end)

		helpers.it("(physical-admission) incomplete claims and requests are answered unknown", function()
			local claims = {
				{ kind = "chord", code = 36, mods = {} },
				{ binding = "a", kind = "logical", mods = {} },
				{ binding = "a", kind = "logical", key = "j" },
				{ binding = "a", kind = "chord", mods = {} },
				{ binding = "a", kind = "chord", code = 36 },
				{ binding = "a", kind = "prefix" },
				{ binding = "a", kind = "prefix", codes = { "36" } },
				{ binding = "a", kind = "other" },
				setmetatable({ binding = "a" }, {}),
			}
			for index, claim in ipairs(claims) do
				helpers.assert_eq(judge(claim), {}, "claim " .. index)
			end
			for field, value in pairs({ slot = 1, action = 1, code = "36", mods = "ctrl", aliases = "j" }) do
				local broken = request()
				broken[field] = value
				helpers.assert_eq({ Conflicts.conflicts(broken, {}) }, {}, field)
			end
			helpers.assert_eq({ Conflicts.conflicts(request(), nil) }, {})
			helpers.assert_eq({ Conflicts.conflicts(nil, {}) }, {})
		end)
	end)
end

local function register_availability(helpers)
	local Availability = require("shortcuts.engine.physical_availability")

	helpers.describe("physical shortcut admission (shared contract)", function()
		helpers.it("(physical-admission) only a strict native yes is ready", function()
			helpers.assert_eq(Availability.ready(function() return true end), true)
			helpers.assert_eq(Availability.ready(function() return "yes" end), false)
			helpers.assert_eq(Availability.ready(function() error("gone") end), false)
			helpers.assert_eq(Availability.ready(true), false)
			helpers.assert_eq(Availability.ready(setmetatable({}, { __call = function() return true end })), false,
				"only a function is a capability getter")
		end)

		helpers.it("(physical-admission) captures detached scalar rows", function()
			local rows = { { key = "a", value = "copy" }, { key = "b", delete = true, order = 2 } }
			local captured = Availability.capture_updates(rows)
			helpers.assert_eq(captured, rows)
			rows[1].value = "paste"
			helpers.assert_eq(captured[1].value, "copy")
		end)

		helpers.it("(physical-admission) refuses every malformed update array", function()
			local refused = {
				"rows", {}, setmetatable({ { a = "b" } }, {}),
				{ [2] = { a = "b" } }, { { a = "b" }, extra = { a = "b" } }, { [1.5] = { a = "b" }, { a = "b" } },
				{ "row" }, { setmetatable({}, {}) }, { { [1] = "b" } }, { { a = {} } },
				{ { a = "b" }, nil, { a = "c" } },
			}
			-- A hole balanced by a foreign index keeps the count right.
			local function row() return { a = "b" } end
			for _, rows in ipairs({
				{ row(), nil, row(), row(), [0] = row() },
				{ row(), nil, row(), row(), [1.5] = row() },
				{ row(), nil, row(), row(), [9] = row() },
			}) do
				refused[#refused + 1] = rows
			end
			for index, rows in ipairs(refused) do
				helpers.assert_nil(Availability.capture_updates(rows), "case " .. index)
			end
		end)
	end)
end

--- Registers the contract on a driver's test helpers.
--- @param helpers table The driver's test helpers (describe/it/assert_*).
function M.register(helpers)
	register_conflicts(helpers)
	register_unknown_claims(helpers)
	register_availability(helpers)
end

return M
