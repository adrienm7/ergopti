--- tests/support/ai/models_mutation/manager_kit.lua

--- ==============================================================================
--- MODULE: Models Manager Suite Kit
--- DESCRIPTION:
--- The assertions and drivers the models manager suites share.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.models_mutation.manager_fixture")

local eq = helpers.assert_eq

local function catalogue_of(models)
	return { { families = { { models = models } } } }
end

local function raises(fn, fragment)
	local ok, err = pcall(fn)
	eq(ok, false, "expected an error containing " .. fragment)
	helpers.assert_true(tostring(err):find(fragment, 1, true) ~= nil, tostring(err))
end

local models = {
	"a string entry is ignored",
	{ name = "Both", urls = { ollama = "https://ollama.com/library/both:2b",
		mlx = "https://huggingface.co/mlx-community/Both-4bit" } },
	{ name = "Plain", urls = { ollama = "https://example.org/x/plain-tag", mlx = "no-slash" } },
	{ name = "Empty", urls = { ollama = "", mlx = "" } },
	{ name = "Numbers", urls = { ollama = 5, mlx = 5 } },
	{ name = "Trailing", urls = { ollama = "https://ollama.com/library/t/", mlx = "https://hf.co/o/t/" } },
	{ name = "Bare" },
}

local name_catalogue = { { label = "no families" }, { families = { { label = "no models" } } },
	{ families = { { models = models } } } }

helpers.it("resolves each backend's own URL, else keeps the display name", function()
	Fixture.with({ catalogue = name_catalogue }, function(f)
		local name = f.manager.backend_actual_model_name
		eq(name("ollama", "Both"), "both:2b")
		eq(name("mlx", "Both"), "Both-4bit")
		eq(name("ollama", "Plain"), "plain-tag")
		eq(name("mlx", "Plain"), "Plain")
		eq(name("ollama", "Empty"), "Empty")
		eq(name("mlx", "Empty"), "Empty")
		eq(name("ollama", "Numbers"), "Numbers")
		eq(name("mlx", "Numbers"), "Numbers")
		eq(name("ollama", "Trailing"), "Trailing")
		eq(name("mlx", "Trailing"), "Trailing")
		eq(name("ollama", "Bare"), "Bare")
		eq(name("mlx", "Bare"), "Bare")
		eq(name("ollama", "Unknown"), "Unknown")
		eq(name("ollama", ""), "")
		eq(name("ollama", nil), nil)
		eq(name("ollama", 42), 42)
	end)
end)

local function info_of(model, asked)
	local out
	Fixture.with({ catalogue = catalogue_of({ "skipped", model }) }, function(f)
		if asked == nil then asked = model.name end
		out = f.manager.get_model_info(asked or nil)
	end)
	return out
end

local ram_catalogue = { {}, { families = { {}, { models = {
	"skipped",
	{ name = 5, hardware_requirements = { ollama = { ram_gb = 99 } } },
	{ name = "text-ram", hardware_requirements = { ollama = { ram_gb = "7" } } },
	{ name = "bare" },
	{ name = "no-mlx", hardware_requirements = { ollama = { ram_gb = 21 } } },
	{ name = "no-ollama", hardware_requirements = { mlx = { ram_gb = 22 } } },
	{ name = "fam:4b:q", hardware_requirements = { ollama = { ram_gb = 3 }, mlx = { ram_gb = 13 } } },
	{ name = "fam:8b", hardware_requirements = { ollama = { ram_gb = 5 } } },
	{ name = "own", hardware_requirements = { ollama = { ram_gb = 4 } } },
	{ name = "own:2b", hardware_requirements = { ollama = { ram_gb = 2 } } },
} } } } }

local function same(a, b) helpers.assert_true(a == b, tostring(a) .. " ~= " .. tostring(b)) end

local preset_catalogue = {
	{ label = "Kept", families = {
		{ label = "F1", models = { { name = "a", urls = { mlx = "https://h/o/a" } },
			{ name = "b", urls = { mlx = "" } }, { name = "c", urls = { mlx = 3 } }, { name = "d", urls = {} },
			{ name = "e" } } },
		{ label = "F2 empty", models = { { name = "f" } } },
		{ label = "F3 none" },
	} },
	{ label = "Dropped", families = { { label = "x", models = {} } } },
	{ label = "No families" },
}

local function with_owners(body)
	Fixture.with({}, function(f)
		local made = {}
		for _, name in ipairs({ "mlx", "ollama" }) do
			f.managers[name].create_requirement_owner = function(label)
				made[#made + 1] = label
				if f.refuse == name then return nil end
				return { backend = name }
			end
			f.managers[name].pause_requirements = function(token)
				f.paused = f.paused or {}
				f.paused[#f.paused + 1] = { name, token }
				local mode = f["pause_" .. name]
				if mode == "throw" then error(name .. " boom") end
				if mode then return mode[1], mode[2] end
				return true, false
			end
		end
		body(f, made)
	end)
end

--- Replaces the registry's observation with a scripted one.
local function with_registry(script, body)
	with_owners(function(f)
		local watched = {}
		local Registry = require("ai.ui.menu.requirement_operation_registry")
		Registry.when_owner_settled = function(owner, callback)
			local entry = { owner = owner, callback = callback, cancelled = 0 }
			entry.lease = { cancel = function() entry.cancelled = entry.cancelled + 1; return true end }
			watched[#watched + 1] = entry
			return script(#watched, entry)
		end
		body(f, f.manager.create_requirement_owner("job"), watched)
	end)
end

local function accept(_, entry) return entry.lease, true end

local wrappers = {
	{ "reattach_download", 2 }, { "has_reattached_download", 0 },
	{ "pause_reattached_download", 0 }, { "resume_reattached_download", 1 },
}

local GIB = Fixture.GIB

local function with(body, opts) Fixture.with(opts, body) end

--- The labels Logger.callback saw for the caller's cancellation.
local function cancel_labels(f)
	local out = {}
	for _, label in ipairs(f.labels) do
		if label:find("[Cc]ancel") or label:find("failure") or label:find("refusal") then out[#out + 1] = label end
	end
	return out
end

local function cancelled(f, label, reason)
	eq(cancel_labels(f), { label })
	eq(#f.cancels, 1)
	eq(f.cancels[1][1], reason)
end

local function has_error(f, prefix)
	for _, line in ipairs(Fixture.lines(f, "error")) do
		if line:sub(1, #prefix) == prefix then return line end
	end
	error("no error line starting " .. prefix .. " in " .. helpers.inspect(Fixture.lines(f, "error")))
end

--- Runs a check to its dialog and returns the message block of the body.
local function warnings(model, engine, ram, disk, catalogue)
	local out
	Fixture.with({ catalogue = catalogue }, function(f)
		f.run_check(model, engine, nil, ram, disk)
		local call = f.dialogs[1]
		local message = call[2]
		if call[1] ~= "menu.llm.download_failed" then
			local rule = string.rep("─", 25)
			message = message:match("^" .. rule .. "\n(.-)\n" .. rule .. "\n")
		end
		out = { message = message, call = call, f = f }
	end)
	return out
end

local function df(gb) return "h\nfs 1 2 " .. gb .. "\n" end

local function bytes(gb) return string.format("%.0f", gb * GIB) end

-- The Nth freshness read guards: 1 probing, 2 preparing, 3 arming, 4 delivering,
-- 5 activating, 6 the dialog, 7 asking, 8 reading the choice, 9 downloading.
local BOUNDARIES = {
	{ runs = 0, timers = 0, apps = 0, focus = 0, dialogs = 0, downloads = 0 },
	{ runs = 2, timers = 0, apps = 0, focus = 0, dialogs = 0, downloads = 0 },
	{ runs = 2, timers = 0, apps = 0, focus = 0, dialogs = 0, downloads = 0 },
	{ runs = 2, timers = 1, apps = 0, focus = 0, dialogs = 0, downloads = 0 },
	{ runs = 2, timers = 1, apps = 1, focus = 0, dialogs = 0, downloads = 0 },
	{ runs = 2, timers = 1, apps = 1, focus = 1, dialogs = 0, downloads = 0 },
	{ runs = 2, timers = 1, apps = 1, focus = 1, dialogs = 0, downloads = 0 },
	{ runs = 2, timers = 1, apps = 1, focus = 1, dialogs = 1, downloads = 0 },
	{ runs = 2, timers = 1, apps = 1, focus = 1, dialogs = 1, downloads = 0 },
}

local function drive(f)
	f.start()
	if #f.runs == 2 then f.finish_probes() end
	if #f.timers == 1 and f.timers[1].handle.observer then
		f.settle_timer()
		f.fire()
	end
end

local function check_boundary(f, expected, label)
	eq({ runs = #f.runs, timers = #f.timers, apps = f.app_calls, focus = f.focus, dialogs = #f.dialogs,
		downloads = f.downloads }, expected, label)
end

return {
	eq = eq, catalogue_of = catalogue_of, raises = raises, models = models,
	name_catalogue = name_catalogue, info_of = info_of, ram_catalogue = ram_catalogue, same = same,
	preset_catalogue = preset_catalogue, with_owners = with_owners, with_registry = with_registry,
	accept = accept, wrappers = wrappers, GIB = GIB, with = with, cancel_labels = cancel_labels,
	cancelled = cancelled, has_error = has_error, warnings = warnings, df = df, bytes = bytes,
	BOUNDARIES = BOUNDARIES, drive = drive, check_boundary = check_boundary,
}
