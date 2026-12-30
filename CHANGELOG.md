# Changelog

All notable changes to `logixa_cli` are documented here.

## 0.3.0

- **Project/package SDK range conflicts now block.** When the project's
  `environment.sdk` (or `environment.flutter`) range does not overlap a
  package's required range, `doctor` reports the package as `[BLOCKED]` /
  `incompatible` instead of `needsSetup`, because `pub get` cannot resolve
  such a pair. An unparsable project range is still a manual-review note, not
  a block. Range bounds (`^`, `>=`, `>`, `<=`, `<`, exact) are parsed strictly;
  unsupported syntax (for example `||`) no longer silently degrades.
- **`backend` is no longer a host platform.** `registry.json`,
  `schema/registry.schema.json` and `RegistryValidator` reject `"backend"` in
  `platforms`; backend connectivity is expressed with `requiresBackend: true`.
  `logixa_db_sync` is now `platforms: ["flutter"]` with `requiresBackend: true`,
  so a standalone Dart server is no longer told it can add it.
  `HostPlatform.backend` is deprecated for parsing legacy registries.
- **Wider `doctor` state matrix.** A missing `pubspec.yaml` blocks every
  package; a Flutter-shaped project without the Flutter SDK blocks Flutter
  packages; a project whose SDK constraint conflicts with a package is
  blocked. Human and `--json` output are tested to agree on every verdict.
- **`--registry <path>` global option.** Run `doctor` (and the other commands)
  against a local registry JSON file instead of the embedded snapshot. Missing
  or invalid files fail with a usage error (`exitCode: 64`) and a JSON error
  envelope when `--json` is passed — including when global option parsing
  itself fails.

## 0.2.1

- **pub.dev score 160/160.** Shortened the package description to the
  60–180 character window, added an `example/`, and documented the
  `BufferOutputSink` and `CancellationToken` constructors.

## 0.2.0

- **`doctor` now actually diagnoses instead of just listing.**
  - Per-package verdicts from the Compatibility Matrix: `[OK]` / `[BLOCKED]`
    with the blocking reason (Dart SDK constraint, Flutter SDK constraint,
    platform), plus `Can add:` and a `Result:` summary line.
  - Project kind detection gained `flutter plugin` and `dart package`, and
    plugin manifests are recognised before apps.
  - `--json` includes `compatibility.packages`, `recommendations` and `fixes`.
  - Exit code is `69` when the Dart SDK cannot be found, `0` otherwise.
- **SemVer fixes.** Pre-release precedence, `^0.0.z` ranges and hashCode
  normalisation now follow the spec.
- **Process runner.** `IoProcessRunner` takes a default 15 s timeout and exits
  with code `124` when a probe times out instead of hanging the CLI.
- **Registry validation.** `registry.json` is validated against the schema on
  every load (`RegistryValidator`, `RegistryFormatException`); a broken or
  hand-edited registry fails fast instead of yielding wrong verdicts. The
  embedded mirror is kept byte-identical and guarded by a test.
- **Typed pub.dev client.** `PubDevClient` now returns a sealed
  `PubDevResult` (`PubDevSuccess` / `PubDevError`) with a
  `PubDevFailureKind` (`offline`, `notFound`, `network`, `http`,
  `invalidResponse`), honours an `offline` setting, and supports a per-call
  timeout. `latestVersion` remains as the `String?` convenience wrapper.
- **Global options may appear anywhere** on the command line.
- **Publish workflow.** Added `.github/workflows/publish.yml` (pub.dev OIDC
  trusted publishing, tag `vX.Y.Z`, `flutter-release` approval environment).
- Tests: 63 total (new suites for the pub.dev client, registry validation and
  version precedence).

## 0.1.0

Initial CLI foundation (Phase 0) + vertical-slice first commands.

- Pure Dart CLI engine: command registry, global options
  (`--json`, `--verbose`, `--no-color`, `--offline`, `--version`, `--help`),
  stable exit codes, structured JSON output.
- Environment probe: Dart/Flutter version detection, project kind detection
  (Flutter app / pure Dart package / no project), Logixa dependency detection.
- Embedded Logixa registry (schema v1) with the five packages and the
  Compatibility Matrix; pub.dev client for published-version lookups.
- Commands: `list`, `info`, `doctor`.
- Tests: unit (versions, compatibility matrix, environment probe), command
  (in-process), and E2E (subprocess).
