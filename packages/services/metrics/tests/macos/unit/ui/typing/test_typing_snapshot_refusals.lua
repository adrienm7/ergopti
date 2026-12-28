--- tests/unit/metrics/ui/typing/test_typing_snapshot_refusals.lua

--- ==============================================================================
--- MODULE: Typing Snapshot Refusals
--- DESCRIPTION:
--- Why a stored typing snapshot is discarded, why a save is refused, and that
--- neither ever passes for a success: the reason is logged once, under the
--- snapshot's own name, and nothing invalid is painted or published.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "metrics.ui.metrics_typing.snapshot"
local TAG = "metrics_typing.snapshot"
local PAYLOAD = '{"manifest":{}}'
local MAGIC = "ERGOPTI_TYPING_METRICS_SNAPSHOT"

--- Loads the snapshot over a scripted disk, whose answers the body changes.
local function with_snapshot(body)
	helpers.with_stub_scope({ MODULE, "core.logger.engine.logger", "core.fs.adapters.file_system",
		"metrics.adapters.private_copies" }, function()
		local world = { records = {}, status = "ok", removals = 0, written = {}, write = true, close = true, rename = true,
			open = true }
		local logger = helpers.make_logger_stub()
		for _, level in ipairs({ "warn", "debug" }) do
			logger[level] = function(tag, message, ...)
				helpers.assert_eq(tag, TAG)
				world.records[#world.records + 1] = level .. ": " .. string.format(message, ...)
			end
		end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.fs.adapters.file_system"] = { read_with_status = function() return world.content, world.status end }
		package.loaded["metrics.adapters.private_copies"] = { typing_path = function() return "/t/snapshot" end,
			may_save = function() return true end }
		local snapshot = helpers.load_with_stubs(MODULE)
		local open, rename, remove = io.open, os.rename, os.remove
		io.open = function()
			if not world.open then return nil, "refused" end
			local file = {}
			function file:write(...) world.written = { ... }; return world.write and self or nil end
			function file:close() return world.close or nil end
			return file
		end
		os.rename = function() return world.rename or nil end
		os.remove = function() world.removals = world.removals + 1; return true end
		local ok, failure = xpcall(body, debug.traceback, snapshot, world)
		io.open, os.rename, os.remove = open, rename, remove
		if not ok then error(failure, 0) end
	end)
end

--- A stored snapshot with some header fields replaced.
local function stored(fields)
	local payload = fields.payload or PAYLOAD
	return string.format("%s %s %s %s\n%s", fields.magic or MAGIC, fields.version, fields.stamp or 5,
		fields.length or #payload, payload)
end

helpers.describe("typing snapshot discarded", function()
	helpers.it("names what was wrong with it, once, and deletes it", function()
		with_snapshot(function(snapshot, world)
			local version = snapshot.FORMAT_VERSION
			for _, case in ipairs({
				{ "", "missing header" }, { "no line feed", "missing header" },
				{ "\n" .. PAYLOAD, "unknown or legacy format" },
				{ stored({ version = version, magic = "OTHER" }), "unknown or legacy format" },
				{ stored({ version = version - 1 }), "format version " .. version - 1 },
				{ stored({ version = version, length = #PAYLOAD + 1 }), "payload length mismatch" },
				{ stored({ version = version, payload = '{"other":{}}' }), "payload is not a publication object" },
				{ stored({ version = version, payload = '{"manifest":{' }), "payload is not a publication object" },
				{ stored({ version = version, stamp = 0 }), "invalid timestamp" },
			}) do
				world.content, world.records, world.removals = case[1], {}, 0
				helpers.assert_nil(snapshot.load(), case[2])
				helpers.assert_eq(world.records,
					{ "warn: Typing metrics snapshot discarded (" .. case[2] .. "); removal committed=true." })
				helpers.assert_eq(world.removals, 1)
			end
		end)
	end)

	helpers.it("deletes nothing when the disk did not give the file", function()
		with_snapshot(function(snapshot, world)
			world.content = stored({ version = snapshot.FORMAT_VERSION })
			for _, case in ipairs({ { world.content, "error" }, { nil, "ok" } }) do
				world.content, world.status = case[1], case[2]
				helpers.assert_nil(snapshot.load())
			end
			helpers.assert_eq(world.removals, 0)
			helpers.assert_eq(world.records,
				{ "warn: Typing metrics snapshot read refused at read; fresh data loading continues." })
		end)
	end)

	helpers.it("paints a valid one and says its size", function()
		with_snapshot(function(snapshot, world)
			world.content = stored({ version = snapshot.FORMAT_VERSION })
			helpers.assert_eq(snapshot.load(), { payload = PAYLOAD, generated_at = 5 })
			helpers.assert_eq(world.records, { "debug: Typing metrics snapshot loaded (" .. #PAYLOAD .. " bytes)." })
		end)
	end)
end)

helpers.describe("typing snapshot not saved", function()
	local function refusal(step) return "warn: Typing metrics snapshot save refused at " .. step .. "; live publication continues." end

	helpers.it("names the step that refused", function()
		for step, answers in pairs({ open = { open = false }, write = { write = false }, close = { close = false },
			["write and close"] = { write = false, close = false }, rename = { rename = false } }) do
			with_snapshot(function(snapshot, world)
				for name, answer in pairs(answers) do world[name] = answer end
				helpers.assert_eq(snapshot.save(PAYLOAD, 5), false, step)
				helpers.assert_eq(snapshot.save(PAYLOAD, 5), false, step)
				helpers.assert_eq(world.records, { refusal(step) }, "said once")
			end)
		end
	end)

	helpers.it("writes nothing that is no publication or has no time", function()
		for _, case in ipairs({ { 5, 5 }, { '{"other":{}}', 5 }, { '{"manifest":{', 5 }, { PAYLOAD, "5" }, { PAYLOAD, 0 / 0 },
			{ PAYLOAD, 0.5 }, { PAYLOAD, math.huge }, { PAYLOAD, 1e300 } }) do
			with_snapshot(function(snapshot, world)
				helpers.assert_eq({ pcall(snapshot.save, case[1], case[2]) }, { true, false })
				helpers.assert_eq(world.records, { refusal("validation") })
				helpers.assert_eq(world.written, {})
			end)
		end
	end)

	helpers.it("says what it saved, and warns again about a later refusal", function()
		with_snapshot(function(snapshot, world)
			world.rename = false
			snapshot.save(PAYLOAD, 5)
			world.rename = true
			helpers.assert_eq(snapshot.save(PAYLOAD, 5), true)
			helpers.assert_eq(world.written[2], PAYLOAD)
			world.rename = false
			snapshot.save(PAYLOAD, 5)
			helpers.assert_eq(world.records, { refusal("rename"),
				"debug: Typing metrics snapshot saved (" .. #PAYLOAD .. " bytes).", refusal("rename") })
		end)
	end)
end)
