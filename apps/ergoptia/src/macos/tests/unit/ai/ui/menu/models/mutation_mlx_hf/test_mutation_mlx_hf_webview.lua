--- tests/unit/ai/ui/menu/models/mutation_mlx_hf/test_mutation_mlx_hf_webview.lua

--- ==============================================================================
--- MODULE: MLX HuggingFace Token Window Mutation Guards
--- DESCRIPTION:
--- Pins the token window's construction arguments, its authority re-checks and
--- the failures of its bridge and factory.
--- ==============================================================================

local helpers = require("tests.helpers")
local fixture = require("tests.support.ai.models_mutation.mlx_hf_fixture")
local with = fixture.with

local CLOSE = "HuggingFace prompt close"
local BRIDGE_FAILURE = "HuggingFace prompt bridge construction failure"
local CALLBACK_REFUSAL = "HuggingFace prompt bridge callback refusal"
local VIEW_FAILURE = "HuggingFace prompt webview construction failure"
local IDENTITY = "HuggingFace prompt webview identity refusal"
local EXCEPTION = "HuggingFace prompt construction exception"

helpers.describe("MLX HuggingFace token window construction (1)", function()
	helpers.it("activates, builds the bridge, then the window, in order", function()
		with(nil, function(fx)
			fx.open_prompt()
			local wanted = { activate = true, pasteboard = true, usercontent = true,
				setCallback = true, title = true, show_webview = true }
			local order = {}
			for _, kind in ipairs(fx.kinds()) do
				if wanted[kind] then order[#order + 1] = kind end
			end
			helpers.assert_eq(order, { "activate", "pasteboard", "usercontent",
				"setCallback", "title", "show_webview" })
			helpers.assert_eq(fx.of("activate")[1][2], true)
			helpers.assert_eq(fx.of("usercontent")[1][2], "token_bridge")
			helpers.assert_eq(fx.of("title")[1], { "title", "token_prompt", "hf_login" })
			helpers.assert_eq(fx.errors, {})
		end)
	end)

	helpers.it("passes the exact window options", function()
		with(nil, function(fx)
			fx.open_prompt()
			local options = fx.options
			helpers.assert_eq(options.frame, { x = 320, y = 350, w = 1560, h = 400 })
			helpers.assert_eq(options.app_id, "token_prompt")
			helpers.assert_eq(options.presentation_id, "hf_login")
			helpers.assert_true(options.presentation_receipt == fx.title_receipt)
			helpers.assert_eq(options.style_masks, { "titled", "closable", "nonactivating" })
			helpers.assert_eq(options.allow_new_windows, false)
			helpers.assert_eq(options.delete_on_close, true)
			helpers.assert_true(options.usercontent == fx.ucc)
			helpers.assert_eq(options.assets_dir, "/shared/ui/token_prompt/")
			helpers.assert_eq(options.is_current(), true)
			fx.authorized = false
			helpers.assert_eq(options.is_current(), false)
		end)
	end)

	helpers.it("accepts only the first created window", function()
		with(nil, function(fx)
			local receipts = {}
			fx.show_hook = function(options)
				local first = fixture.new_webview(fx, options)
				receipts[1] = options.on_webview_created(first)
				receipts[2] = options.on_webview_created({})
				return first
			end
			fx.open_prompt()
			helpers.assert_eq(receipts, { true, false })
			helpers.assert_eq(fx.terminals, {})
		end)
	end)

	helpers.it("tells the factory a window created under revoked authority", function()
		with(nil, function(fx)
			local receipt
			fx.show_hook = function(options)
				fx.authorized = false
				receipt = options.on_webview_created(fixture.new_webview(fx, options))
				return nil
			end
			fx.open_prompt()
			helpers.assert_eq(receipt, false)
		end)
	end)
end)

helpers.describe("MLX HuggingFace token window construction (2)", function()
	helpers.it("falls back to a full HD frame without a usable screen", function()
		for _, screen in ipairs({ false, {} }) do
			with(nil, function(fx)
				fx.screen_hook = function() return screen or nil end
				fx.shared_hook = function() return nil end
				fx.open_prompt()
				helpers.assert_eq(fx.options.frame, { x = 180, y = 340, w = 1560, h = 400 })
				helpers.assert_eq(fx.options.assets_dir, "/")
			end)
		end
	end)

	helpers.it("floors a fractional centre", function()
		with(nil, function(fx)
			fx.screen_hook = function()
				return { frame = function() return { x = 0.75, y = 0.75, w = 1561, h = 401 } end }
			end
			fx.open_prompt()
			helpers.assert_eq(fx.options.frame.x, 1)
			helpers.assert_eq(fx.options.frame.y, 1)
		end)
	end)

	for label, app in pairs({
		["no application"] = function() return nil end,
		["an application without activate"] = function() return { activate = false } end,
		["a raising activation"] = function() return { activate = function() error("activate") end } end,
	}) do
		helpers.it("opens the window with " .. label, function()
			with(nil, function(fx)
				fx.app_hook = app
				fx.open_prompt()
				helpers.assert_not_nil(fx.webview)
				helpers.assert_eq(fx.errors, {})
			end)
		end)
	end
end)

--- Opens a prompt whose authority is revoked inside one boundary.
local function revoked(arrange, check)
	with(nil, function(fx)
		arrange(fx)
		fx.open_prompt()
		helpers.assert_eq(fx.settles, 1, "the flow settles")
		helpers.assert_eq(fx.terminals, {}, "without a business terminal")
		helpers.assert_eq(fx.errors, {})
		check(fx)
	end)
end

helpers.describe("MLX HuggingFace token window authority re-checks", function()
	helpers.it("skips activation when the application lookup revokes", function()
		revoked(function(fx)
			fx.app_hook = function()
				fx.authorized = false
				return { activate = function() fx.event("activate") end }
			end
		end, function(fx)
			helpers.assert_eq(#fx.of("activate"), 0)
			helpers.assert_eq(#fx.of("usercontent"), 0)
		end)
	end)

	helpers.it("builds no bridge after the clipboard read revokes", function()
		revoked(function(fx)
			fx.clipboard_hook = function()
				fx.authorized = false
				return ""
			end
		end, function(fx)
			helpers.assert_eq(#fx.of("usercontent"), 0)
		end)
	end)

	helpers.it("installs no callback after bridge construction revokes", function()
		revoked(function(fx)
			fx.ucc_hook = function() fx.authorized = false end
		end, function(fx)
			helpers.assert_eq(fx.of("setCallback"), { { "setCallback", "nil" } })
		end)
	end)

	helpers.it("reads no screen after callback installation revokes", function()
		local reads = 0
		revoked(function(fx)
			fx.set_callback_hook = function(_, fn) if fn then fx.authorized = false end end
			fx.screen_hook = function() reads = reads + 1 end
		end, function(fx)
			helpers.assert_eq(reads, 0)
			helpers.assert_eq(fx.of("setCallback")[2], { "setCallback", "nil" })
		end)
	end)

	helpers.it("builds no window after the asset lookup revokes", function()
		revoked(function(fx)
			fx.shared_hook = function()
				fx.authorized = false
				return "/x"
			end
		end, function(fx)
			helpers.assert_eq(#fx.of("title"), 0)
			helpers.assert_eq(#fx.of("show_webview"), 0)
		end)
	end)

	helpers.it("deletes a window returned after authority was revoked", function()
		revoked(function(fx)
			fx.show_hook = function(options)
				local view = fixture.new_webview(fx, options)
				options.on_webview_created(view)
				fx.authorized = false
				return view
			end
		end, function(fx)
			helpers.assert_eq(fx.webview.deletes, 1)
		end)
	end)
end)

helpers.describe("MLX HuggingFace token window failures (1)", function()
	for label, hook in pairs({
		["nil"] = function() return nil end,
		["false"] = function() return false end,
		["raising"] = function() error("bridge") end,
	}) do
		helpers.it("terminates on a " .. label .. " bridge", function()
			with(nil, function(fx)
				fx.ucc_hook = hook
				fx.open_prompt()
				helpers.assert_eq(fx.labels(), { BRIDGE_FAILURE })
				helpers.assert_eq(fx.terminals, { false })
				helpers.assert_eq(#fx.of("show_webview"), 0)
				helpers.assert_eq(#fx.of("setCallback"), 0)
				helpers.assert_eq(fx.settles, 1)
			end)
		end)

		helpers.it("terminates on a " .. label .. " callback installation", function()
			with(nil, function(fx)
				fx.set_callback_hook = function(_, fn) if fn then return hook() end end
				fx.open_prompt()
				helpers.assert_eq(fx.labels(), { CALLBACK_REFUSAL })
				helpers.assert_eq(fx.terminals, { false })
				helpers.assert_eq(#fx.of("show_webview"), 0)
				helpers.assert_eq(fx.settles, 1)
			end)
		end)

		helpers.it("deletes the acquired window on a " .. label .. " factory", function()
			with(nil, function(fx)
				fx.show_hook = function(options)
					options.on_webview_created(fixture.new_webview(fx, options))
					return hook()
				end
				fx.open_prompt()
				helpers.assert_eq(fx.webview.deletes, 1)
				helpers.assert_eq(fx.terminals, { false })
				helpers.assert_eq(fx.settles, 1)
			end)
		end)

		helpers.it("terminates on a " .. label .. " factory that acquired nothing", function()
			with(nil, function(fx)
				fx.show_hook = hook
				fx.open_prompt()
				helpers.assert_eq(fx.labels(), { VIEW_FAILURE })
				helpers.assert_eq(fx.terminals, { false })
				local kinds = {}
				for _, kind in ipairs(fx.kinds()) do
					if kind == "on_done" or kind == "settle" then kinds[#kinds + 1] = kind end
				end
				helpers.assert_eq(kinds, { "on_done", "settle" }, "the terminal precedes settlement")
				helpers.assert_eq(fx.errors, {})
				helpers.assert_eq(fx.settles, 1)
			end)
		end)
	end

	helpers.it("keeps a refused factory window owned and says so", function()
		with(nil, function(fx)
			fx.show_hook = function(options)
				options.on_webview_created(fixture.new_webview(fx, options))
				return nil
			end
			fx.delete_hook = function() return false end
			fx.open_prompt()
			fixture.assert_logged(fx.messages(), "HuggingFace failed webview factory remains owned: false.")
			helpers.assert_eq(fx.settles, 0)
			helpers.assert_eq(fx.terminals, {})
			fx.delete_hook = nil
			helpers.assert_eq(fx.pause(), true)
		end)
	end)
end)

helpers.describe("MLX HuggingFace token window failures (2)", function()
	helpers.it("rolls back again when reporting a factory refusal raises", function()
		with(nil, function(fx)
			fx.show_hook = function(options)
				options.on_webview_created(fixture.new_webview(fx, options))
				return nil
			end
			fx.delete_hook = function() return false end
			fx.error_hook = function(text)
				if text:find("failed webview factory", 1, true) then error("sink down") end
			end
			fx.open_prompt()
			fixture.assert_logged(fx.messages(), "HuggingFace prompt construction raised: ", "sink down")
			fixture.assert_logged(fx.messages(), "HuggingFace prompt rollback remains unsettled: false.")
			helpers.assert_eq(fx.webview.deletes, 2)
			helpers.assert_eq(fx.settles, 0)
		end)
	end)

	helpers.it("terminates once a raising factory report is rolled back", function()
		with(nil, function(fx)
			fx.show_hook = function(options)
				options.on_webview_created(fixture.new_webview(fx, options))
				return nil
			end
			local deletes = 0
			fx.delete_hook = function(_, options)
				deletes = deletes + 1
				if deletes == 1 then return false end
				options.on_close()
				return true
			end
			fx.error_hook = function(text)
				if text:find("failed webview factory", 1, true) then error("sink down") end
			end
			fx.open_prompt()
			helpers.assert_eq(fx.webview.deletes, 2)
			helpers.assert_eq(#fx.errors, 3, "a settled rollback reports nothing more")
			helpers.assert_eq(fx.terminals, { false })
			helpers.assert_eq(fx.settles, 1)
		end)
	end)

	helpers.it("names the construction failure once the retained window closes", function()
		with(nil, function(fx)
			fx.show_hook = function(options)
				options.on_webview_created(fixture.new_webview(fx, options))
				return nil
			end
			fx.delete_hook = function() return false end
			fx.open_prompt()
			fx.options.on_close()
			helpers.assert_eq(fx.labels(), { VIEW_FAILURE })
			helpers.assert_eq(fx.settles, 1)
		end)
	end)

	helpers.it("names the construction exception once the retained window closes", function()
		with(nil, function(fx)
			fx.show_hook = function(options)
				options.on_webview_created(fixture.new_webview(fx, options))
				return nil
			end
			fx.delete_hook = function() return false end
			fx.error_hook = function(text)
				if text:find("failed webview factory", 1, true) then error("sink down") end
			end
			fx.open_prompt()
			fx.options.on_close()
			helpers.assert_eq(fx.labels(), { EXCEPTION })
		end)
	end)
end)

helpers.describe("MLX HuggingFace token window failures (3)", function()
	helpers.it("refuses a window other than the one created", function()
		for _, create in ipairs({ true, false }) do
			with(nil, function(fx)
				fx.show_hook = function(options)
					if create then options.on_webview_created(fixture.new_webview(fx, options)) end
					return {}
				end
				fx.open_prompt()
				if create then
					helpers.assert_eq(fx.labels(), {})
					helpers.assert_eq(fx.settles, 0, "the real window is still owned")
					fx.options.on_close()
				end
				helpers.assert_eq(fx.labels(), { IDENTITY })
				helpers.assert_eq(fx.settles, 1)
			end)
		end
	end)

	helpers.it("honours a close reported before the window was published", function()
		with(nil, function(fx)
			local early
			fx.show_hook = function(options)
				local view = fixture.new_webview(fx, options)
				options.on_close()
				early = { fx.settles, #fx.of("setCallback"), #fx.terminals }
				options.on_webview_created(view)
				return view
			end
			fx.open_prompt()
			helpers.assert_eq(early, { 0, 1, 0 }, "nothing is released before publication")
			helpers.assert_eq(fx.labels(), { CLOSE })
			helpers.assert_eq(fx.settles, 1)
		end)
	end)

	helpers.it("releases at once a window closed after publication", function()
		with(nil, function(fx)
			local released
			fx.show_hook = function(options)
				local view = fixture.new_webview(fx, options)
				options.on_webview_created(view)
				options.on_close()
				released = fx.of("setCallback")[2]
				return view
			end
			fx.open_prompt()
			helpers.assert_eq(released, { "setCallback", "nil" })
			helpers.assert_eq(fx.settles, 1)
			helpers.assert_eq(#fx.labels(), 1)
		end)
	end)

	for label, arrange in pairs({
		["screen"] = function(fx) fx.screen_hook = function() error("boundary boom") end end,
		["application"] = function(fx) fx.app_hook = function() error("boundary boom") end end,
	}) do
		helpers.it("turns a raising " .. label .. " lookup into one terminal", function()
			with(nil, function(fx)
				arrange(fx)
				fx.open_prompt()
				fixture.assert_logged(fx.messages(), "HuggingFace prompt construction raised: ", "boundary boom")
				helpers.assert_eq(fx.labels(), { EXCEPTION })
				helpers.assert_eq(fx.settles, 1)
			end)
		end)
	end
end)
