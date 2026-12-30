--- _shared/tests/lua/onboarding/publication_write_mutation_contract.lua

--- ==============================================================================
--- MODULE: Wizard Publication Write Contract
--- DESCRIPTION:
--- The forward write of the publication receiver: the source it captures and the
--- file record it retains.
--- ==============================================================================

local Fixture = require("tests.lua.onboarding.publication_mutation_fixture")

--- Capturing the source and reporting a write.
local function forward_write_cases(helpers, F)
	local PATH, with_inverse, host, receiver = F.PATH, F.with_inverse, F.host, F.receiver
	helpers.it("carries the captured source to the native batch and owes nothing on success", function()
		with_inverse(function()
			local h = host()
			local owner = receiver(h)
			local rows = { { key = "k" } }
			helpers.assert_eq({ owner.write(PATH, rows) }, { true })
			helpers.assert_eq(h.read_path, PATH)
			helpers.assert_eq(h.writes, { { PATH, rows, { status = "ok", content = "before" } } })
			helpers.assert_eq(owner.pending(), false)
			h.content, h.status = nil, "absent"
			helpers.assert_eq(owner.write(PATH, rows), true)
			helpers.assert_eq(h.writes[2][3], { status = "absent" })
		end)
	end)

	helpers.it("writes nothing when the source cannot be captured", function()
		with_inverse(function()
			for _, case in ipairs({
				{ nil, "error", "locked", "locked" },
				{ nil, "error", nil, "source capture refused" },
				{ nil, "ok", "no bytes", "no bytes" },
				{ "bytes", "absent", "ghost", "ghost" },
				{ "bytes", "other", "odd", "odd" },
			}) do
				local h = host()
				h.content, h.status, h.detail = case[1], case[2], case[3]
				local owner = receiver(h)
				helpers.assert_eq({ owner.write(PATH, {}) }, { false, case[4] })
				helpers.assert_eq(#h.writes, 0)
				helpers.assert_eq(owner.pending(), false)
			end
			local h = host()
			h.on_read = function() error("io gone", 0) end
			helpers.assert_eq({ receiver(h).write(PATH, {}) }, { false, "io gone" })
			h = host()
			h.on_read = function() h.admitted = false; return "before", "ok" end
			helpers.assert_eq(receiver(h).write(PATH, {}), false)
			helpers.assert_eq(#h.writes, 0)
		end)
	end)

	helpers.it("reports an unconfirmed write without any debt", function()
		with_inverse(function()
			for _, case in ipairs({ { false, "full", "full" }, { false, nil, "write was not confirmed" },
				{ "yes", nil, "write was not confirmed" } }) do
				local h = host()
				h.on_write = function() return case[1], case[2] end
				local owner = receiver(h)
				helpers.assert_eq({ owner.write(PATH, {}) }, { false, case[3] })
				helpers.assert_eq(owner.pending(), false)
			end
		end)
	end)
end

--- The record kept after a write that owes something.
local function retained_record_cases(helpers, F)
	local PATH, with_inverse, host, receiver = F.PATH, F.with_inverse, F.host, F.receiver
	--- One write's outcome and the file record it retained.
	--- @param arrange function arrange(host) before the receiver is built.
	local function record(arrange)
		local seen = {}
		with_inverse(function(spec)
			local h = host()
			arrange(h)
			local owner = receiver(h)
			seen.detail = { owner.write(PATH, {}) }
			seen.pending = owner.pending()
			h.admitted = true
			spec.on_settle = function() return false end
			owner.retry_restore()
			seen.file = spec.settled[1]
		end)
		return seen
	end

	local function writing(write)
		return record(function(h) h.on_write = write end)
	end

	local SOURCE = { status = "ok", content = "before" }

	helpers.it("retains the exact record of an unknown throwing writer", function()
		local r = writing(function() error("writer died", 0) end)
		helpers.assert_eq(r.detail, { false, "writer died" })
		helpers.assert_eq(r.file, { path = PATH, source = SOURCE, invalid = true })
	end)

	helpers.it("retains the exact record of a native receipt", function()
		local function cleanup() end
		local r = writing(function() return false, "pending", nil, cleanup, "cand" end)
		helpers.assert_eq(r.detail, { false, "pending" })
		helpers.assert_eq(r.file, { path = PATH, source = SOURCE, candidate = "cand", verify_absence = true,
			publication_cleanup = cleanup, invalid = false })
		r = writing(function() return true, nil, "p", cleanup, 7 end)
		helpers.assert_eq(r.detail, { false, "wizard native publication requires compensation" })
		helpers.assert_eq(r.file, { path = PATH, source = SOURCE, candidate = 7, verify_absence = true,
			publication_cleanup = cleanup, invalid = true })
		r = writing(function() return false, nil, nil, {}, "cand" end)
		helpers.assert_eq(r.file, { path = PATH, source = SOURCE, candidate = "cand", verify_absence = true,
			invalid = true })
	end)

	helpers.it("retains the published bytes when the owner was withdrawn during the write", function()
		for _, case in ipairs({ { "published", false }, { false, true } }) do
			local published = case[1] or nil
			local r = record(function(h)
				h.on_write = function()
					h.admitted = false
					return true, nil, published
				end
			end)
			helpers.assert_eq(r.detail, { false, "wizard native publication owner was withdrawn" })
			helpers.assert_eq(r.pending, true)
			helpers.assert_eq(r.file, { path = PATH, source = SOURCE, candidate = published, verify_absence = true,
				invalid = case[2] })
		end
	end)

	helpers.it("contains a provider that raises while it is checked, and stays usable", function()
		with_inverse(function()
			local h = host()
			local owner = receiver(h)
			h.on_read = function()
				setmetatable(h.files, { __index = function() error("hostile", 0) end })
				return "before", "ok"
			end
			helpers.assert_eq({ owner.write(PATH, {}) }, { false, "hostile" })
			helpers.assert_eq(owner.ready(), false)
			setmetatable(h.files, nil)
			h.on_read = nil
			helpers.assert_eq(owner.ready(), true)
			helpers.assert_eq(owner.write(PATH, {}), true)
		end)
	end)
end

--- Registers the cases in a driver suite.
--- @param helpers table Driver test API.
return function(helpers)
	local F = Fixture(helpers)
	helpers.describe("wizard publication forward write", function()
		forward_write_cases(helpers, F)
		retained_record_cases(helpers, F)
	end)
end
