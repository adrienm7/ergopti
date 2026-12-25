--- tests/unit/hotstrings/engine/common/publication/test_publication_lease.lua

--- A publication lease: the native receipt must still describe the exact bytes
--- of this invocation, under a live admission, before anything is released.
local helpers = require("tests.helpers")
local Recovery = require("hotstrings.engine.publication_recovery")
local Fakes = require("tests.unit.hotstrings.engine.common.publication.publication_fakes")

local function options(overrides)
	local value = { files = Fakes.files(), native = Fakes.native(true), path = "p",
		expected = { status = "ok", content = "old" }, candidate = "new", current = function() return true end }
	for key, field in pairs(overrides or {}) do value[key] = field end
	return value
end

helpers.describe("common publication lease: admission", function()
	helpers.it("refuses a capability that lacks a part", function()
		for index, override in ipairs({ { files = 1 }, { files = {} }, { native = 1 }, { path = 1 }, { path = "" },
			{ expected = 1 }, { expected = { status = "absent", content = "x" } }, { expected = { status = "ok" } },
			{ expected = { status = "other", content = "x" } }, { candidate = 1 }, { current = 1 },
			{ on_error = 1 } }) do
			local lease, detail = Recovery.lease(options(override))
			helpers.assert_eq({ lease, detail }, { nil, "invalid-publication-capability" }, tostring(index))
		end
		helpers.assert_eq({ Recovery.lease(nil) }, { nil, "invalid-publication-capability" })
		helpers.assert_not_nil(Recovery.lease(options({ expected = { status = "absent" }, on_error = print })))
	end)

	helpers.it("refuses a receipt that does not describe these bytes", function()
		local receipts = { 1, { source = { status = "ok", content = "new" } }, { published = true },
			{ published = true, source = { status = "ok", content = "other" } },
			{ published = false, source = { status = "ok", content = "new" } },
			{ published = false, source = { status = "absent" } } }
		for index, receipt in ipairs(receipts) do
			local native = Fakes.native(true)
			native.receipt = receipt
			helpers.assert_eq({ Recovery.lease(options({ native = native })) },
				{ nil, "unverified-publication-capability" }, tostring(index))
		end
		helpers.assert_nil(Recovery.lease(options({ current = function() return "yes" end })))
		helpers.assert_nil(Recovery.lease(options({ current = function() error("gone") end })))
		helpers.assert_nil(Recovery.lease(options({ files = { publication_receipt_view = function() error("x") end } })))
	end)

	helpers.it("drops a view whose admission ends while the native answers", function()
		local admitted = true
		local files = Fakes.files()
		local answer = files.publication_receipt_view
		local lease = Recovery.lease(options({ files = files, current = function() return admitted end }))
		files = lease.view()
		helpers.assert_eq(files, { published = true, source = { status = "ok", content = "new" } })
		local revoking = Fakes.files()
		local armed = false
		revoking.publication_receipt_view = function(...)
			if armed then admitted = false end
			return answer(...)
		end
		lease = Recovery.lease(options({ files = revoking, current = function() return admitted end }))
		armed = true
		helpers.assert_nil(lease.view())
		admitted, armed = false, false
		helpers.assert_nil(lease.view())
	end)
end)

helpers.describe("common publication lease: settlement", function()
	helpers.it("settles a matching, released receipt without retrying", function()
		local native = Fakes.native(true)
		local lease = Recovery.lease(options({ native = native }))
		helpers.assert_eq({ lease.matches_source(), lease.is_settled(), lease.settle(), native.retries },
			{ true, true, true, 0 })
	end)

	helpers.it("retries a release once and requires it to hold", function()
		local native = Fakes.native(true)
		native.settled = false
		helpers.assert_eq(Recovery.lease(options({ native = native })).settle(), true)
		helpers.assert_eq(native.retries, 1)
		for _, retry in ipairs({ function() return false end, function() return true end, 1 }) do
			local stuck = Fakes.native(true)
			stuck.settled, stuck.retry = false, retry
			helpers.assert_eq(Recovery.lease(options({ native = stuck })).settle(), false)
		end
	end)

	helpers.it("settles nothing when the source or the receipt is gone", function()
		for _, change in ipairs({ function(n) n.matched = false end, function(n) n.matched = "yes" end,
			function(n) n.matches_source = 1 end, function(n) n.receipt = 1 end }) do
			local native = Fakes.native(true)
			local lease = Recovery.lease(options({ native = native }))
			change(native)
			helpers.assert_eq({ lease.matches_source(), lease.settle(), native.retries }, { false, false, 0 })
		end
		local native = Fakes.native(true)
		local lease = Recovery.lease(options({ native = native }))
		native.is_settled = 1
		helpers.assert_eq(lease.is_settled(), false)
	end)
end)
