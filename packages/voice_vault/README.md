# voice_vault

Encrypted storage for Voice Lab recordings. Wraps the vendored, unmodified
[Monocypher](https://monocypher.org) 4.0.2 (audited; BSD-2-Clause / CC0, see
`src/MONOCYPHER_LICENCE.md`), compiled by this package's build hook like the DSP
engine, so it needs no extra tools and works on every platform and in worker
isolates. In a browser it runs the same code compiled to WebAssembly
(`wasm/build.sh`); call `initVoiceVault()` once before using it there.

## Sealed file format (version 1)

```text
header  48 B  "VLSEAL01" | u32 chunk size | u32 reserved (0) | 32 B random salt
data    n × (16 B tag | ciphertext)   every chunk full except the last
end     16 B tag | 8 B ciphertext      u64 total plaintext length
```

- Per-file key: `BLAKE2b-keyed(recording key, "voice_vault/file/v1" | salt)`.
- Chunks: XChaCha20-Poly1305, nonce `u64 index | u8 kind (0 data, 1 end) | 0…`,
  associated data `header | kind`. Each (index, kind) is encrypted once per file
  key, so nonces never repeat, even across crash recovery.
- Reordered, truncated, extended, altered or spliced chunks, or a wrong key, fail
  to open (`SealedFileException`).
- Random access: chunk *i* starts at `48 + i × (16 + chunk size)`.
- `recoverSealedFile` makes an interrupted file readable: it keeps complete
  authentic chunks, drops a torn tail and appends an end chunk; it refuses to
  touch a file whose first chunk does not authenticate.

## API

`VaultKey`, `SealedChunker` (no IO, for async writers), `SealedFileWriter`,
`SealedFileReader` (random access), `sealBytes` / `openBytes`, `looksSealed`,
`isSealedFile`, `recoverSealedFile`.

10 minutes of 48 kHz mono audio (57.6 MB) seals in about 0.3 s and opens in about
0.2 s on an Apple M-series Mac.
