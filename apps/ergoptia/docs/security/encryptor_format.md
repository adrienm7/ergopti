# Encryptor file format

**Scope:** the `.enc` files the bundled Encryptor writes and reads on Windows
(`packages/features/apps/src/windows/encryptor_core.ahk`), macOS
(`packages/features/apps/src/macos/Encryptor.app/Contents/Resources/encryptor_convert.sh`) and Linux
(`packages/features/apps/src/linux/encryptor_core.lua`). The constants live in
`packages/features/apps/catalog/common/encryptor/format.json`; the vectors every driver decrypts
are `packages/features/apps/tests/common/unit/encryptor/vectors.json`.

## Why the container is authenticated

The Encryptor first wrote OpenSSL's bare `enc` envelope: AES-256-CBC with
PKCS#7 padding and no integrity check. A wrong password was refused only when
the padding it decrypted to was invalid, which a random key produces about
255 times in 256. In the remaining case OpenSSL reported success, and the
garbage it decoded replaced the destination the user had approved to
overwrite. The current container carries an HMAC-SHA256 tag that every reader
checks before it writes anything, so a wrong password is always refused.

AES-GCM was not used: `openssl enc` does not support AEAD modes, and the
macOS Encryptor has only the system OpenSSL (LibreSSL) command line.
Encrypt-then-MAC over the same CBC envelope uses only `openssl enc`,
`openssl dgst -sha256` and POSIX shell builtins, so the three drivers build
the same bytes.

## Layout

All integers are big-endian.

| Offset   | Bytes | Content                                               |
| -------- | ----- | ----------------------------------------------------- |
| 0        | 10    | ASCII `ErgoptiEnc` (`magic`)                          |
| 10       | 1     | `version`: 2                                          |
| 11       | 1     | `kdf_id`: 1, PBKDF2-HMAC-SHA256                       |
| 12       | 4     | PBKDF2 `iterations`: 600000                           |
| 16       | 8     | ASCII `Salted__` (`envelope_magic`), OpenSSL's header |
| 24       | 8     | random salt                                           |
| 32       | 16·n  | AES-256-CBC ciphertext with PKCS#7 padding, n ≥ 1     |
| end − 32 | 32    | HMAC-SHA256 tag of every byte before it               |

Bytes 16 to end − 32 are exactly what `openssl enc -e -aes-256-cbc -pbkdf2
-iter 600000 -md sha256` writes with a random salt.

## Keys

- `material` = PBKDF2-HMAC-SHA256(UTF-8 password, salt, iterations, 48 bytes).
- AES key = `material[0..32)`, IV = `material[32..48)`, as `openssl enc`
  derives them.
- Tag key = HKDF-Expand-SHA256 with one block: HMAC-SHA256(`material`,
  `ergopti-encryptor-v2-mac` ‖ 0x01) (`mac_key_info`).
- Tag = HMAC-SHA256(tag key, bytes 0 to end − 32).

The password is one non-empty line: OpenSSL's `-pass file:` reads only the
first line, and the three drivers must derive the same key.

## Reading

1. A file starting with the 16-byte header is current. A reader refuses any
   other version, KDF or iteration count, and a body that is not at least one
   whole AES block.
2. The tag is compared before the plaintext is published. Windows checks it
   before decrypting; macOS and Linux decrypt into a stage beside the
   destination (OpenSSL prints the derived key with `-p`), check the tag, and
   delete the stage on a mismatch. The destination is replaced (write, then
   rename) only once the tag matched.
3. A file starting with `Salted__` is the former container. It still
   decrypts with its padding check, but nothing proves its password, so its
   result never replaces an existing file: the reader refuses with
   `apps.encryptor.err_legacy_keeps_destination` (macOS helper exit 65, Linux
   reason `legacy_keeps_destination`, Windows status
   `legacy_keeps_destination`). Decrypting it to a free name always works.
   Encrypting the file again writes the current container.
4. Anything else is refused as a foreign or corrupted file.

## Secrets on the command line

No password or derived key reaches a process argument. macOS and Linux give
OpenSSL the password as `-pass file:` in a private folder; the key OpenSSL
prints comes back through a pipe (macOS) or that folder (Linux), and the HMAC
pads are built with the shell's `printf` builtin (macOS) or written into the
folder (Linux) and fed to `openssl dgst` on standard input. Windows keeps
everything in process through CNG.
