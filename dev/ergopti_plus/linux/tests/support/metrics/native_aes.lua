--- tests/support/metrics/native_aes.lua

--- The AES ports of the metrics vault over this driver's native cipher, for the
--- shared contracts that seal real values.

local Native = require("core.network.engine.openssl_cipher")

return {
	encrypt = function(key_hex, iv_hex, text) return Native.encode_base64(Native.encrypt(key_hex, iv_hex, text)) end,
	decrypt = function(key_hex, iv_hex, payload) return Native.decrypt(key_hex, iv_hex, Native.decode_base64(payload)) end,
}
