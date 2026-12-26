--- tests/unit/hotstrings/engine/common/store/test_override_migration.lua

--- The one-time move of the old common autocorrection override onto its
--- sections, published only over the exact bytes that were read.
local helpers = require("tests.helpers")
local Migration = require("hotstrings.engine.catalogue.common_autocorrection_migration")
local Codec = require("core.text.engine.toml_codec")

local POLICY = require("core.fs.engine.paths").shared(Migration.POLICY_PATH)
local LEGACY = "[autocorrection.caps]\ndelay = 1\n"

local function shipped_policy()
	local file = assert(io.open(POLICY, "rb"))
	local text = file:read("*a")
	file:close()
	return text
end

--- Runs the migration over in-memory sources.
local function run(source, options)
	options = options or {}
	local policy = options.policy or shipped_policy()
	local adapter = { read_with_status = function(path)
		if path == "override" then return source, options.status or "ok" end
		return policy, options.policy_status or "ok"
	end }
	local published = {}
	local result = Migration.run("override", "policy", adapter, options.on_error,
		options.publish or function(path, candidate, _, expected)
			published[#published + 1] = { path = path, candidate = candidate, expected = expected }
			return true
		end)
	return result, published
end

helpers.describe("common autocorrection override migration", function()
	helpers.it("copies the old leaves to every section and publishes over the read bytes", function()
		local result, published = run(LEGACY)
		helpers.assert_eq({ result.status, result.content, result.publication }, { "migrated", published[1].candidate })
		helpers.assert_eq({ published[1].path, published[1].expected }, { "override", { status = "ok", content = LEGACY } })
		local out = Codec.decode(result.content)
		helpers.assert_eq(out.autocorrection.brands_dev.delay, 1)
		helpers.assert_nil((out.autocorrection.caps or {}).delay)
	end)

	helpers.it("keeps the native receipt of a publication, accepted or not", function()
		for _, accepted in ipairs({ true, false }) do
			local result = run(LEGACY, { publish = function() return accepted, nil, "receipt" end, on_error = print })
			helpers.assert_eq({ result.publication.native, result.publication.acknowledged, result.publication.on_error },
				{ "receipt", accepted, print })
			helpers.assert_eq(result.publication.expected.content, LEGACY)
			helpers.assert_contains(result.publication.candidate, "brands_dev")
			helpers.assert_eq(result.status, accepted and "migrated" or "failed")
		end
		helpers.assert_eq(run(LEGACY, { publish = function() return false end }).detail,
			"override publication was refused")
		helpers.assert_eq(run(LEGACY, { publish = function() return false, "busy" end }).detail, "busy")
	end)

	helpers.it("leaves a missing or already current file alone", function()
		helpers.assert_eq(run(nil, { status = "absent" }), { status = "absent" })
		helpers.assert_eq(run(nil, { status = "error" }).status, "failed")
		for _, source in ipairs({ "[rolls]\ndelay = 1\n", "autocorrection = 1\n",
			"[autocorrection.brands_dev]\ndelay = 1\n", "[autocorrection.caps]\nfuture = 1\n" }) do
			local result, published = run(source)
			helpers.assert_eq({ result.status, result.content, #published }, { "current", source, 0 }, source)
		end
	end)

	helpers.it("accepts an unsupported file only when it cannot hide the old owner", function()
		local result = run("[other]\nx = \n")
		helpers.assert_eq({ result.status, result.content, result.common_admitted },
			{ "current", "[other]\nx = \n", false })
		for _, source in ipairs({ "[autocorrection.caps]\nx = \n", "[autocorrection]\ncaps = { delay = 1 }\nx = \n",
			'x = """' }) do
			helpers.assert_eq(run(source).status, "failed", source)
		end
	end)

	helpers.it("refuses an unreadable or invalid policy and invalid callbacks", function()
		helpers.assert_contains(run(LEGACY, { policy_status = "absent" }).detail, "unreadable")
		for _, policy in ipairs({ "[broken", "x = 1", "[migration]\nops = 1\n" }) do
			helpers.assert_contains(run(LEGACY, { policy = policy }).detail, "policy is invalid")
		end
		helpers.assert_eq(run(LEGACY, { policy = '[migration]\nops = [{ op = "nope" }]\n' }).status, "failed")
		for _, args in ipairs({ { 1 }, { nil, 1 } }) do
			helpers.assert_contains(Migration.run("p", "q", {}, args[1], args[2]).detail, "callback")
		end
	end)

	helpers.it("plans only what a record can address", function()
		helpers.assert_eq(Migration.plan("", 1).detail, "operations must be an array")
		local ops = Codec.decode(shipped_policy()).migration.ops
		local hidden = Migration.plan("[autocorrection]\ncaps = { delay = 1 }\n", ops)
		helpers.assert_eq(hidden.outcome, "failed")
		helpers.assert_eq(Migration.plan("[other]\nx = \n", ops).outcome, "failed")
	end)
end)
