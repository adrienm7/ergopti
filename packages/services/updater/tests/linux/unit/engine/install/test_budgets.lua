--- tests/unit/updater/engine/install/test_budgets.lua

--- ==============================================================================
--- MODULE: Install and Transfer Budgets
--- DESCRIPTION:
--- An update may only take so long: each budget is captured from the shared
--- policy, spent in order against one monotonic clock and never extended. A
--- policy or a clock that cannot be trusted admits nothing.
--- ==============================================================================

local helpers = require("tests.helpers")

local Transfer = helpers.load_module("updater.engine.transfer_budget")
local Install = helpers.load_module("updater.engine.install_budget")

local MAX = 9007199254740991
local NAN = 0 / 0

local function transfer_policy(overrides, phases)
	local policy = { schema_version = 1, archive_idle_timeout_ms = 50,
		phase_timeout_ms = { checksum = 100, archive = 200, hash = 300 } }
	for name, value in pairs(overrides or {}) do policy[name] = value end
	for name, value in pairs(phases or {}) do policy.phase_timeout_ms[name] = value end
	return { archive_transfer = policy }
end

local function install_policy(cap, listing)
	return { release_install = { install_timeout_ms = cap, listing_max_output_bytes = listing } }
end

helpers.describe("update transfer budget", function()
	helpers.it("(transfer-budget) the archive limits come only from a whole policy", function()
		helpers.assert_eq(Transfer.archive_limits(transfer_policy()), { absolute_ms = 200, idle_ms = 50 })
		helpers.assert_eq(Transfer.archive_limits(transfer_policy({ archive_idle_timeout_ms = 200 })),
			{ absolute_ms = 200, idle_ms = 200 })
		for _, broken in ipairs({
			transfer_policy({ schema_version = 2 }), transfer_policy({ phase_timeout_ms = 5 }),
			transfer_policy(nil, { archive = 0 }), transfer_policy(nil, { archive = 1.5 }),
			transfer_policy(nil, { archive = "200" }), transfer_policy(nil, { archive = MAX + 2 }),
			transfer_policy({ archive_idle_timeout_ms = 0 }), transfer_policy({ archive_idle_timeout_ms = 201 }),
			transfer_policy({ archive_idle_timeout_ms = -1 }), transfer_policy({ archive_idle_timeout_ms = NAN }),
			{}, { archive_transfer = 3 },
		}) do
			helpers.assert_nil(Transfer.archive_limits(broken))
		end
		helpers.assert_nil(Transfer.archive_limits(nil))
		helpers.assert_nil(Transfer.archive_limits("defaults"))
	end)

	helpers.it("(transfer-budget) a budget is captured only from a whole policy and clock", function()
		helpers.assert_true(Transfer.capture(transfer_policy(), 0) ~= nil)
		helpers.assert_true(Transfer.capture(transfer_policy(), MAX - 600) ~= nil)
		helpers.assert_nil(Transfer.capture(transfer_policy(), MAX - 599))
		for _, now in ipairs({ -1, NAN, MAX + 2, "0" }) do
			helpers.assert_nil(Transfer.capture(transfer_policy(), now))
		end
		for _, broken in ipairs({
			transfer_policy({ schema_version = 2 }), transfer_policy({ phase_timeout_ms = 5 }),
			transfer_policy(nil, { checksum = 0 }), transfer_policy(nil, { hash = 1.5 }),
			transfer_policy(nil, { hash = "3" }), transfer_policy(nil, { checksum = MAX }),
			{}, { archive_transfer = 3 },
		}) do
			helpers.assert_nil(Transfer.capture(broken, 0))
		end
		helpers.assert_nil(Transfer.capture(nil, 0))
		helpers.assert_eq(Transfer.deadline(Transfer.capture(transfer_policy(nil,
			{ checksum = MAX - 500, archive = 200, hash = 300 }), 0)), MAX)
	end)

	helpers.it("(transfer-budget) the phases run in order inside one deadline", function()
		local token = Transfer.capture(transfer_policy(), 1000)
		helpers.assert_eq(Transfer.deadline(token), 1600)
		helpers.assert_eq(Transfer.admit(token, "checksum", 1000), false, "not entered yet")
		helpers.assert_eq(Transfer.admit(token, nil, 1000), false, "no phase entered")
		helpers.assert_nil(Transfer.enter(token, "archive", 1000))
		helpers.assert_nil(Transfer.enter(token, "unknown", 1000))
		helpers.assert_eq(Transfer.enter(token, "checksum", 1000), 1100)
		helpers.assert_eq(Transfer.enter(token, "checksum", 1050), 1100, "re-entering never extends")
		helpers.assert_eq(Transfer.admit(token, "checksum", 1099), true)
		helpers.assert_eq(Transfer.admit(token, "archive", 1099), false)
		helpers.assert_eq(Transfer.admit(token, nil, 1099), false)
		helpers.assert_nil(Transfer.enter(token, "hash", 1099), "a phase cannot be skipped")
		helpers.assert_eq(Transfer.enter(token, "archive", 1099), 1299)
		helpers.assert_eq(Transfer.admit(token, "archive", 1299), false, "the phase deadline is exclusive")
		helpers.assert_nil(Transfer.enter(token, "archive", 1299))
		helpers.assert_nil(Transfer.enter(token, "hash", 1299), "an expired phase hands nothing over")
	end)

	helpers.it("(transfer-budget) the last phase is cut at the total deadline", function()
		local token = Transfer.capture(transfer_policy(), 0)
		helpers.assert_eq(Transfer.enter(token, "checksum", 99), 199)
		helpers.assert_eq(Transfer.enter(token, "archive", 198), 398)
		helpers.assert_eq(Transfer.enter(token, "hash", 397), 600, "what is left of the total")
		helpers.assert_eq(Transfer.admit(token, "hash", 599), true)
		helpers.assert_eq(Transfer.admit(token, "hash", 600), false)
	end)
end)

helpers.describe("update transfer budget", function()
	helpers.it("(transfer-budget) a clock that runs back or a retired budget admits nothing", function()
		local token = Transfer.capture(transfer_policy(), 100)
		helpers.assert_eq(Transfer.enter(token, "checksum", 150), 250)
		helpers.assert_eq(Transfer.admit(token, "checksum", 149), false)
		helpers.assert_eq(Transfer.admit(token, "checksum", NAN), false)
		helpers.assert_eq(Transfer.admit(token, "checksum", 150), true)
		helpers.assert_eq(Transfer.retire(token), true)
		helpers.assert_eq(Transfer.admit(token, "checksum", 150), false)
		helpers.assert_nil(Transfer.enter(token, "checksum", 150))
		helpers.assert_nil(Transfer.deadline(token))
		helpers.assert_eq(Transfer.retire({}), false)
		helpers.assert_eq(Transfer.admit({}, "checksum", 1), false)
		helpers.assert_nil(Transfer.enter({}, "checksum", 1))
		helpers.assert_nil(Transfer.deadline({}))
	end)
end)

helpers.describe("release install budget", function()
	helpers.it("(install-budget) one deadline from a whole cap and clock", function()
		local token = Install.capture(install_policy(100), 1000)
		helpers.assert_eq(Install.deadline(token), 1100)
		helpers.assert_true(Install.capture(install_policy(100), MAX - 100) ~= nil)
		for _, case in ipairs({
			{ install_policy(100), MAX - 99 }, { install_policy(0), 0 }, { install_policy(1.5), 0 },
			{ install_policy("100"), 0 }, { install_policy(NAN), 0 }, { install_policy(100), -1 },
			{ install_policy(100), "0" }, { {}, 0 }, { { release_install = 2 }, 0 }, { "defaults", 0 },
		}) do
			helpers.assert_nil(Install.capture(case[1], case[2]))
		end
		helpers.assert_nil(Install.capture(nil, 0))
	end)

	helpers.it("(install-budget) admits until the deadline while the clock moves forward", function()
		local token = Install.capture(install_policy(100), 1000)
		helpers.assert_eq(Install.admit(token, 1000), true)
		helpers.assert_eq(Install.admit(token, 1050), true)
		helpers.assert_eq(Install.admit(token, 1049), false)
		helpers.assert_eq(Install.admit(token, NAN), false)
		helpers.assert_eq(Install.admit(token, 1099), true)
		helpers.assert_eq(Install.admit(token, 1100), false)
		token = Install.capture(install_policy(100), 1000)
		helpers.assert_eq(Install.retire(token), true)
		helpers.assert_eq(Install.admit(token, 1000), false)
		helpers.assert_nil(Install.deadline(token))
		helpers.assert_eq(Install.retire({}), false)
		helpers.assert_eq(Install.admit({}, 1), false)
		helpers.assert_nil(Install.deadline({}))
	end)

	helpers.it("(install-budget) the listing cap is a whole positive size", function()
		helpers.assert_eq(Install.capture_listing(install_policy(1, 4096)), 4096)
		for _, listing in ipairs({ 0, 1.5, "4096", NAN, -1 }) do
			helpers.assert_nil(Install.capture_listing(install_policy(1, listing)))
		end
		helpers.assert_nil(Install.capture_listing({}))
		helpers.assert_nil(Install.capture_listing({ release_install = 1 }))
		helpers.assert_nil(Install.capture_listing(nil))
		helpers.assert_nil(Install.capture_listing("defaults"))
	end)
end)

helpers.describe("update budget edges", function()
	helpers.it("(transfer-budget) the largest exact millisecond is a usable bound", function()
		helpers.assert_eq(Transfer.archive_limits(transfer_policy({ archive_idle_timeout_ms = 1 },
			{ archive = MAX })), { absolute_ms = MAX, idle_ms = 1 })
		helpers.assert_eq(Transfer.archive_limits(transfer_policy({ archive_idle_timeout_ms = 1 },
			{ archive = 1 })), { absolute_ms = 1, idle_ms = 1 })
		local budget = Transfer.capture(transfer_policy(), 0)
		helpers.assert_true(Transfer.enter(budget, "checksum", 0) ~= nil)
		-- A clock that jumped to its end is remembered: an earlier reading is refused.
		helpers.assert_eq(Transfer.admit(budget, "checksum", MAX), false)
		helpers.assert_eq(Transfer.admit(budget, "checksum", 1), false)
	end)

	helpers.it("(transfer-budget) no phase starts at the end of the total budget", function()
		local budget = Transfer.capture(transfer_policy(), 0)
		helpers.assert_nil(Transfer.enter(budget, "checksum", 600))
	end)

	helpers.it("(install-budget) an odd cap is as good as an even one", function()
		helpers.assert_true(Install.capture(install_policy(3, 1), 0) ~= nil)
	end)

	helpers.it("(update-budgets) a dropped budget is not kept alive by the module", function()
		for label, capture in pairs({
			transfer = function() return Transfer.capture(transfer_policy(), 0) end,
			install = function() return Install.capture(install_policy(3, 1), 0) end,
		}) do
			local held = setmetatable({ capture() }, { __mode = "v" })
			helpers.assert_true(held[1] ~= nil, label)
			collectgarbage("collect")
			collectgarbage("collect")
			helpers.assert_nil(held[1], label)
		end
	end)
end)
