--- tests/unit/metrics/ui/apps/test_apps_saved_copy_faults.lua

--- ==============================================================================
--- MODULE: Apps Dashboard, A Copy That Cannot Be Kept
--- DESCRIPTION:
--- The copy of the figures only makes the next opening faster. When it cannot be
--- written or read the figures still show; the log says at which step, once per
--- outage, since the copy is written after every refresh.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.support.metrics.ui.apps_desk")

--- Runs refreshes while the copy is opened by `open`, and returns the warnings.
--- @param opens table One opener per refresh; `false` writes normally.
local function refresh_with(opens)
	local warnings
	Desk.open(function(dashboard, desk)
		local real, step = io.open, 1
		io.open = function(path, mode)
			if not tostring(path):find("metrics_apps_cache", 1, true) or not opens[step] then return real(path, mode) end
			return opens[step](path, mode)
		end
		local ok, err = xpcall(function()
			for index = 1, #opens do
				step = index
				if index > 1 then dashboard.push_live_update() end
				desk.settle()
				helpers.assert_eq(#Desk.publications(desk), index, "the figures are shown all the same")
			end
		end, debug.traceback)
		io.open = real
		if not ok then error(err, 0) end
		warnings = desk.logs.warn
	end)
	return warnings
end

--- A file whose writing and closing answer as told.
local function file_that(write, close)
	return function()
		local file = {}
		function file:write() return write(self) end
		function file:close() return close() end
		return file
	end
end

local function fine(self) return self or true end
local function nothing() return nil end
local function broken() error("the disk is gone") end

local function warning(step)
	return "Metrics disk cache save refused at " .. step .. "; live publication continues."
end

helpers.describe("apps dashboard: a copy that cannot be written", function()
	for _, case in ipairs({
		{ name = "the file does not open", open = nothing, step = "open" },
		{ name = "opening raises", open = broken, step = "open" },
		{ name = "writing answers nothing", open = file_that(nothing, fine), step = "write" },
		{ name = "writing raises", open = file_that(broken, fine), step = "write" },
		{ name = "closing answers nothing", open = file_that(fine, nothing), step = "close" },
		{ name = "closing raises", open = file_that(fine, broken), step = "close" },
		{ name = "nothing works any more", open = file_that(broken, broken), step = "write and close" },
		{ name = "nothing answers any more", open = file_that(nothing, nothing), step = "write and close" },
	}) do
		helpers.it("is reported once, by its step, when " .. case.name, function()
			helpers.assert_eq(refresh_with({ case.open, case.open }), { warning(case.step) })
		end)
	end

	helpers.it("is reported again when the outage comes back after a good copy", function()
		helpers.assert_eq(refresh_with({ nothing, false, nothing }), { warning("open"), warning("open") })
	end)

	helpers.it("is reported when the figures cannot be encoded for it", function()
		Desk.open(function(_, desk)
			local json = package.loaded["hs.json"]
			local encode = json.encode
			json.encode = function(value)
				if type(value) == "table" and value.app_icons then error("not a value") end
				return encode(value)
			end
			desk.settle()
			helpers.assert_eq(desk.logs.warn, { warning("encoding") })
			helpers.assert_eq(#desk.cache_writes, 0)
		end)
	end)
end)

helpers.describe("apps dashboard: a copy that cannot be read", function()
	local function read_warning(step)
		return "Metrics disk cache read refused at " .. step .. "; fresh data loading continues."
	end

	--- Opens twice over a copy read by `read`, and returns the warnings.
	local function open_twice(read)
		local warnings
		Desk.load(function(dashboard, desk)
			local files = package.loaded["core.fs.adapters.file_system"]
			local real = files.read_with_status
			files.read_with_status = function(path, on_error)
				if path:find("metrics_apps_cache", 1, true) then return read(on_error) end
				return real(path, on_error)
			end
			for _ = 1, 2 do
				helpers.assert_eq(dashboard.show(), true)
				desk.turn()
				helpers.assert_eq(desk.timers[#desk.timers].delay, 0.05, "the fresh figures come at once")
				helpers.assert_eq(dashboard.close(), true)
			end
			warnings = desk.logs.warn
		end)
		return warnings
	end

	for _, case in ipairs({
		{ name = "raises", read = broken, step = "dependency" },
		{ name = "fails", read = function() return nil, "error" end, step = "read" },
		{ name = "fails halfway", read = function() return '{"manifest":"{}"}', "error" end, step = "read" },
		{ name = "holds no text", read = function() return 12, "ok" end, step = "read" },
		{ name = "names its own step", read = function(on_error)
			on_error("seek")
			return nil, "error"
		end, step = "seek" },
		{ name = "is no JSON", read = function() return "{broken", "ok" end, step = "decode" },
		{ name = "is no table", read = function() return "12", "ok" end, step = "decode" },
	}) do
		helpers.it("is reported once, by its step, when it " .. case.name, function()
			helpers.assert_eq(open_twice(case.read), { read_warning(case.step) })
		end)
	end

	helpers.it("is no fault when there is none yet", function()
		helpers.assert_eq(open_twice(function() return nil, "absent" end), {})
	end)

	helpers.it("is reported again when the outage comes back after a good reading", function()
		local reads = 0
		Desk.load(function(dashboard, desk)
			for _, cache in ipairs({ "{broken", '{"manifest":"{}"}', "{broken" }) do
				desk.cache = cache
				dashboard.show()
				desk.turn()
				dashboard.close()
				reads = reads + 1
			end
			helpers.assert_eq(desk.logs.warn, { read_warning("decode"), read_warning("decode") })
		end)
		helpers.assert_eq(reads, 3)
	end)
end)
