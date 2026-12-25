--- tests/unit/ai/ui/menu/models/mutation_mlx_hf/test_mutation_mlx_hf_bridge.lua

--- ==============================================================================
--- MODULE: MLX HuggingFace Token Bridge Mutation Guards
--- DESCRIPTION:
--- Pins the messages of the token window: the token they yield, the single
--- action they allow, and what a retired bridge ignores.
--- ==============================================================================

local helpers = require("tests.helpers")
local fixture = require("tests.support.ai.models_mutation.mlx_hf_fixture")
local with = fixture.with

local TOKEN_URL = "https://huggingface.co/settings/tokens"
local CANCEL = "HuggingFace prompt cancellation"
local EMPTY = "HuggingFace empty-token result"

local DETECTED = { "t:mlx.token_detected", "t:mlx.token_detected_body", "success" }
local CORRECTED = { "t:mlx.token_corrected", "t:mlx.token_corrected_body", "success" }
local MISSING = { "t:mlx.token_missing", "t:mlx.token_missing_body", "error" }

helpers.describe("MLX HuggingFace token window messages (1)", function()
	helpers.it("opens the token page without consuming the prompt", function()
		with(nil, function(fx)
			fx.open_prompt()
			fx.send("open_link")
			fx.send("open_link")
			helpers.assert_eq(fx.of("openURL"), { { "openURL", TOKEN_URL }, { "openURL", TOKEN_URL } })
			helpers.assert_eq(fx.webview.deletes, 0)
			fx.open_url_hook = function() error("url") end
			fx.send("open_link")
			helpers.assert_eq(fx.errors, {})
			fx.open_url_hook = nil
			fx.send("cancel")
			helpers.assert_eq(fx.terminals, { false })
		end)
	end)

	helpers.it("ignores foreign messages without consuming the prompt", function()
		with(nil, function(fx)
			local seen = fx.capture_token()
			fx.open_prompt()
			fx.bridge("cancel")
			fx.bridge(nil)
			fx.send("other")
			fx.send({ type = "other", token = "hf_x" })
			fx.send(7)
			helpers.assert_eq(fx.webview.deletes, 0)
			helpers.assert_eq(fx.errors, {})
			fx.validate("hf_kept")
			helpers.assert_eq(seen[1].token, "hf_kept")
		end)
	end)

	helpers.it("ignores messages after authority is revoked", function()
		with(nil, function(fx)
			fx.open_prompt()
			fx.authorized = false
			fx.send("open_link")
			fx.send("cancel")
			helpers.assert_eq(fx.of("openURL"), {})
			helpers.assert_eq(fx.webview.deletes, 0)
			helpers.assert_eq(fx.errors, {})
		end)
	end)

	helpers.it("consumes exactly one prompt action", function()
		for _, first in ipairs({ "cancel", "validate" }) do
			with(nil, function(fx)
				local seen = fx.capture_token()
				fx.open_prompt()
				fx.delete_hook = function() return true end
				if first == "cancel" then fx.send("cancel") else fx.validate("hf_one") end
				fx.delete_hook = function() error("a second action reached the window") end
				fx.send("cancel")
				fx.validate("hf_two")
				fx.options.on_close()
				helpers.assert_eq(fx.webview.deletes, 1)
				helpers.assert_eq(fx.errors, {})
				if first == "cancel" then
					helpers.assert_eq(seen, {})
					helpers.assert_eq(fx.labels(), { CANCEL })
				else
					helpers.assert_eq(#seen, 1)
					helpers.assert_eq(seen[1].token, "hf_one")
					helpers.assert_true(seen[1].on_done == fx.on_done)
					helpers.assert_true(seen[1].flow == fx.child)
				end
			end)
		end
	end)
end)

helpers.describe("MLX HuggingFace token window messages (2)", function()
	helpers.it("logs a raising message handler and terminates once", function()
		with(nil, function(fx)
			fx.open_prompt()
			local body = setmetatable({}, { __index = function() error("body boom") end })
			fx.bridge({ body = body })
			fixture.assert_logged(fx.messages(), "HuggingFace webview message raised: ", "body boom")
			helpers.assert_eq(fx.terminals, {}, "the open window still owns the flow")
			helpers.assert_eq(fx.settles, 0)
			fx.options.on_close()
			helpers.assert_eq(fx.terminals, { false })
			helpers.assert_eq(fx.labels(), { "HuggingFace webview message failure" })
		end)
	end)

	helpers.it("ignores a retired bridge", function()
		with(nil, function(fx)
			fx.open_prompt()
			fx.options.on_close()
			helpers.assert_eq(fx.settles, 1)
			fx.send("open_link")
			helpers.assert_eq(fx.of("openURL"), {})
		end)
		with(nil, function(fx)
			fx.open_prompt()
			fx.set_callback_hook = function() return false end
			fx.options.on_close()
			fx.send("open_link")
			helpers.assert_eq(fx.of("openURL"), {}, "retired even when release is refused")
		end)
	end)
end)

--- Validates `typed` with a clipboard and token file, then returns the token and notes.
local function validate(clipboard, file, typed, check)
	with(nil, function(fx)
		local seen = fx.capture_token()
		fx.clipboard, fx.token_file = clipboard, file
		fx.open_prompt()
		fx.validate(typed)
		check(seen[1] and seen[1].token, fx.notes(), fx)
	end)
end

helpers.describe("MLX HuggingFace token selection (1)", function()
	helpers.it("trims the typed token", function()
		validate("", nil, "  hf_typed \n", function(token, notes)
			helpers.assert_eq(token, "hf_typed")
			helpers.assert_eq(notes, {})
		end)
	end)

	helpers.it("seeds an empty field from a clipboard token before the file", function()
		validate("  hf_Clip-1_x  ", "hf_file", "", function(token, notes, fx)
			helpers.assert_eq(token, "hf_Clip-1_x")
			helpers.assert_eq(notes, { DETECTED })
			helpers.assert_eq(fx.file_opens, {})
		end)
	end)

	helpers.it("reads the saved token file when the clipboard holds no token", function()
		for index, clipboard in ipairs({ "", "xhf_nope", "hf_nope!", "hf_", "plain text", 42 }) do
			validate(clipboard, "  hf_file\n", 99, function(token, notes, fx)
				helpers.assert_eq(token, "hf_file", "clipboard " .. index)
				helpers.assert_eq(notes, { DETECTED })
				helpers.assert_eq(#fx.file_opens, 1)
				helpers.assert_eq(fx.file_opens[1].mode, "r")
				helpers.assert_eq(fx.file_opens[1].path, os.getenv("HOME") .. "/.huggingface/token")
				helpers.assert_eq(fx.of("token_read"), { { "token_read", "*a" } })
				helpers.assert_eq(#fx.of("token_close"), 1)
			end)
		end
	end)

	helpers.it("seeds without any pasteboard capability", function()
		for _, pasteboard in ipairs({ false, {} }) do
			with(nil, function(fx)
				fx.token_file = "hf_saved"
				fx.hs.pasteboard = pasteboard or nil
				local seen = fx.capture_token()
				fx.open_prompt()
				fx.validate("")
				helpers.assert_eq(seen[1].token, "hf_saved")
			end)
		end
	end)

	helpers.it("reports a missing token when nothing supplies one", function()
		for _, file in ipairs({ false, "  \n " }) do
			validate("", file or nil, "   ", function(token, notes, fx)
				helpers.assert_nil(token)
				helpers.assert_eq(notes, { MISSING })
				helpers.assert_eq(fx.labels(), { EMPTY })
				helpers.assert_eq(fx.errors, {})
			end)
		end
	end)

	helpers.it("completes a truncated paste from the seed", function()
		validate("hf_abcdef", nil, "cdef", function(token, notes)
			helpers.assert_eq(token, "hf_abcdef")
			helpers.assert_eq(notes, { CORRECTED })
		end)
	end)

	helpers.it("keeps a typed token that is not a shorter suffix of the seed", function()
		for _, typed in ipairs({ "hf_ab", "hf_abcdeg", "hf_abcdef", "xxhf_abcdef" }) do
			validate("hf_abcdef", nil, typed, function(token, notes)
				helpers.assert_eq(token, typed)
				helpers.assert_eq(notes, {})
			end)
		end
	end)
end)

helpers.describe("MLX HuggingFace token selection (2)", function()
	helpers.it("proceeds when a token notification raises", function()
		for _, typed in ipairs({ "", "cdef" }) do
			with(nil, function(fx)
				local seen = fx.capture_token()
				fx.clipboard = "hf_abcdef"
				fx.notify_hook = function() error("notify") end
				fx.open_prompt()
				fx.validate(typed)
				helpers.assert_eq(seen[1].token, "hf_abcdef")
				helpers.assert_eq(fx.errors, {})
			end)
		end
		with(nil, function(fx)
			fx.notify_hook = function() error("notify") end
			fx.open_prompt()
			fx.validate("")
			helpers.assert_eq(fx.labels(), { EMPTY })
		end)
	end)
end)
