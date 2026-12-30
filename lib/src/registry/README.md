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

- **`platforms` is about resolution, `requiresBackend` is about runtime.**
  `platforms` lists the host project shapes the package's pub dependencies can
  resolve in (`dart`, `flutter`). A Flutter package that talks to Supabase is
  still `flutter`-only: a standalone Dart server cannot `pub get` it. The
  backend need is expressed with `requiresBackend: true` and never with a
  `backend` platform entry (the validator rejects it).
