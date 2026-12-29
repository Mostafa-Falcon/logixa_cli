# Registry policy

`registry.json` is the **single source** for the embedded snapshot in
`lib/src/registry/registry_data.dart`. When you edit `registry.json`:

1. Update `lib/src/registry/registry_data.dart` (the `embeddedRegistryJson`
   string) with the same content.
2. Run `dart test` — `test/registry_test.dart` checks that the embedded copy
   matches `registry.json` byte for byte.
3. Validate the document against `schema/registry.schema.json`.

Rules:

- **No published versions.** Versions live on pub.dev; the registry only
  stores identity, capabilities, environment ranges, and the Compatibility
  Matrix. A command that needs a published version asks pub.dev at run time.
- **No scripts, no tokens.** The registry never carries executable content or
  credentials.
- **Every package is optional.** A project that uses no Logixa package is
  still a first-class target for the CLI.
