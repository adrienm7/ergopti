--- tests/unit/ai/ui/menu/models/mutation_mlx_hf/test_mutation_mlx_hf_source.lua

--- ==============================================================================
--- MODULE: MLX Model Source Mutation Guards
--- DESCRIPTION:
--- Pins catalogue repository resolution and the owned, pausable navigation to a
--- model's HuggingFace page.
--- ==============================================================================

local helpers = require("tests.helpers")
local fixture = require("tests.support.ai.models_mutation.mlx_hf_fixture")
local with = fixture.with

local PRESETS = {
	{ name = "empty provider" },
	{ families = { { name = "empty family" } } },
	{ families = { { models = {
		{ name = "no urls" },
		{ name = "no mlx", urls = { gguf = "x" } },
		{ name = "https", urls = { mlx = "https://huggingface.co/org/https-model" } },
		{ name = "http", urls = { mlx = "http://huggingface.co/org/http-model" } },
		{ name = "bare", urls = { mlx = "org/bare-model" } },
		{ name = "lookalike", urls = { mlx = "https://huggingfaceXco/org/model" } },
		{ name = "org/preset-bad", urls = { mlx = "not a repository" } },
		{ name = "twice", urls = { mlx = "org/first" } },
		{ name = "twice", urls = { mlx = "org/second" } },
	} } } },
}

local INVALID = "Preset MLX repository identifier is invalid; entry refused."
local NAVIGATION = "HuggingFace model-source navigation"

local function resolve(name, expected, errors)
	with({ presets = PRESETS }, function(fx)
		helpers.assert_eq(fx.obj.get_mlx_repo(name), expected)
		helpers.assert_eq(fx.messages(), errors or {})
	end)
end

helpers.describe("MLX repository resolution", function()
	helpers.it("strips the https and http host of a preset URL", function()
		resolve("https", "org/https-model")
		resolve("http", "org/http-model")
		resolve("bare", "org/bare-model")
	end)

	helpers.it("takes the first preset of a name", function()
		resolve("twice", "org/first")
	end)

	helpers.it("refuses a look-alike host and an invalid preset without a fallback", function()
		resolve("lookalike", nil, { INVALID })
		resolve("org/preset-bad", nil, { INVALID })
		with({ presets = PRESETS }, function(fx)
			fx.obj.get_mlx_repo("lookalike")
			helpers.assert_eq(fx.errors[1].module, fixture.LOG)
		end)
	end)

	helpers.it("passes a custom repository through and refuses any other name", function()
		resolve("custom/model", "custom/model")
		resolve("no urls", nil)
		resolve("unknown", nil)
		resolve(nil, nil)
	end)
end)

local incomplete = {
	["a raising factory"] = function() error("factory") end,
	["a non-table operation"] = function() return 7 end,
}

local function operation_without(path)
	return function()
		local operation = {
			lifecycle = { adopt = function() return true end, settle = function() return true end },
			is_authorized = function() return true end,
			finish = function() return true end,
		}
		if path == "lifecycle" then operation.lifecycle = 7
		elseif path == "adopt" then operation.lifecycle.adopt = nil
		elseif path == "settle" then operation.lifecycle.settle = nil
		else operation[path] = nil end
		return operation
	end
end

for _, path in ipairs({ "lifecycle", "adopt", "settle", "is_authorized", "finish" }) do
	incomplete["an operation without " .. path] = operation_without(path)
end

local revocations = {
	["the authority is lost"] = function(fx) fx.authorized = false end,
	["the authority check raises"] = function(fx)
		fx.authorized_hook = function() error("authority") end
	end,
	["the authority check is not true"] = function(fx)
		fx.authorized_hook = function() return "yes" end
	end,
	["PAUSE revokes the boundary"] = function(fx)
		fx.paused_during = fx.pause_join()
	end,
}

helpers.describe("MLX model-source navigation ownership (1)", function()
	helpers.it("opens the page, notifies and settles in that order", function()
		with(nil, function(fx)
			helpers.assert_eq(fx.obj.open_model_source_page("org/model"), true)
			helpers.assert_eq(fx.events, {
				{ "begin_direct", NAVIGATION },
				{ "adopt", "HuggingFace model-source navigation callback" },
				{ "openURL", "https://huggingface.co/org/model" },
				{ "notify", "t:mlx.hf_login_title", "t:mlx.hf_page_opened", "info" },
				{ "settle" },
				{ "finish", "HuggingFace model-source navigation terminal", nil, false },
			})
			helpers.assert_true(fx.settled_child == fx.child)
		end)
	end)

	helpers.it("refuses without a direct-operation factory", function()
		with({ direct = false }, function(fx)
			helpers.assert_eq(fx.obj.open_model_source_page("org/model"), false)
			helpers.assert_eq(fx.messages(),
				{ "HuggingFace model-source navigation has no registered pause provenance." })
			helpers.assert_eq(#fx.of("openURL"), 0)
		end)
	end)

	for label, factory in pairs(incomplete) do
		helpers.it("refuses " .. label, function()
			with(nil, function(fx)
				fx.direct_hook = factory
				helpers.assert_eq(fx.obj.open_model_source_page("org/model"), false)
				helpers.assert_eq(fx.messages(),
					{ "HuggingFace model-source navigation ownership was refused." })
				helpers.assert_eq(#fx.of("openURL"), 0)
			end)
		end)
	end

	for label, hook in pairs({
		["false"] = function() return false end,
		["truthy"] = function() return "yes" end,
		["raising"] = function() error("adopt") end,
	}) do
		helpers.it("finishes a " .. label .. " adoption without opening", function()
			with(nil, function(fx)
				fx.adopt_hook = hook
				helpers.assert_eq(fx.obj.open_model_source_page("org/model"), false)
				helpers.assert_eq(#fx.of("openURL"), 0)
				helpers.assert_eq(#fx.of("settle"), 0)
				helpers.assert_eq(fx.of("finish"), { { "finish",
					"HuggingFace model-source navigation adoption refusal", nil, false } })
				helpers.assert_eq(fx.pause_join(), true,
					"a refused boundary holds nothing")
			end)
		end)
	end

	helpers.it("reports an unresolved model below the boundary", function()
		with(nil, function(fx)
			local during
			fx.notify_hook = function() during = fx.pause_join() end
			helpers.assert_eq(fx.obj.open_model_source_page("unknown"), false)
			helpers.assert_eq(during, false)
			helpers.assert_eq(fx.pause_join(), true)
			helpers.assert_eq(fx.notes(),
				{ { "t:mlx.source_not_found", "t:mlx.source_not_found_body", "error" } })
			helpers.assert_eq(fx.of("finish")[1][2], "HuggingFace model-source lookup refusal")
			helpers.assert_eq(#fx.of("settle"), 1)
			helpers.assert_eq(#fx.of("openURL"), 0)
		end)
	end)
end)

helpers.describe("MLX model-source navigation ownership (2)", function()
	helpers.it("settles even when the lookup notification raises", function()
		with(nil, function(fx)
			fx.notify_hook = function() error("notify") end
			helpers.assert_eq(fx.obj.open_model_source_page("unknown"), false)
			helpers.assert_eq(#fx.of("settle"), 1)
		end)
	end)

	for label, hook in pairs({
		["returns false"] = function() return false end,
		["returns a non-boolean"] = function() return "opened" end,
		["raises"] = function() error("url") end,
	}) do
		helpers.it("reports a URL open that " .. label, function()
			with(nil, function(fx)
				fx.open_url_hook = hook
				helpers.assert_eq(fx.obj.open_model_source_page("org/model"), false)
				helpers.assert_eq(fx.notes(),
					{ { "t:mlx.source_not_found", "t:mlx.open_source_failed", "error" } })
				helpers.assert_eq(fx.of("finish")[1][2],
					"HuggingFace model-source navigation refusal")
				helpers.assert_eq(#fx.of("settle"), 1)
			end)
		end)
	end

	for label, revoke in pairs(revocations) do
		helpers.it("stays silent when " .. label .. " while opening", function()
			with(nil, function(fx)
				fx.open_url_hook = function() revoke(fx) end
				helpers.assert_eq(fx.obj.open_model_source_page("org/model"), false)
				helpers.assert_true(fx.paused_during ~= true, "PAUSE stays pending on-stack")
				helpers.assert_eq(fx.notes(), {})
				helpers.assert_eq(fx.of("finish")[1][2],
					"HuggingFace model-source navigation refusal")
			end)
		end)

		helpers.it("reports revocation when " .. label .. " during the notification", function()
			with(nil, function(fx)
				fx.notify_hook = function() revoke(fx) end
				helpers.assert_eq(fx.obj.open_model_source_page("org/model"), false)
				helpers.assert_eq(#fx.notes(), 1)
				helpers.assert_eq(fx.of("finish")[1][2],
					"HuggingFace model-source notification revocation")
				helpers.assert_eq(#fx.of("settle"), 1)
			end)
		end)
	end
end)
