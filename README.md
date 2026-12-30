# logixa_cli

<!-- LOGIXA:BADGES -->
[![pub.dev](https://img.shields.io/pub/v/logixa_cli.svg)](https://pub.dev/packages/logixa_cli)
[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)
[![Dart](https://img.shields.io/badge/Dart-%5E3.13.0-0175C2?logo=dart)](https://dart.dev)
[![Logixa Digital Systems](https://img.shields.io/badge/Logixa-Digital%20Systems-111827?logo=github)](https://logixa-ds.vercel.app/)
<!-- /LOGIXA:BADGES -->

<!-- LOGIXA:COMPANY -->
Built and maintained by **Logixa Digital Systems** — Lead Architect: Eng. Mostafa Mousa (أبو رحيم / Abu Raheem).

The Logixa Developer CLI: diagnostics, compatibility checks and code generation for the Logixa package ecosystem.

> [logixa-ds.vercel.app](https://logixa-ds.vercel.app/)  ·  MIT licensed  ·  Dart ^3.13.0
<!-- /LOGIXA:COMPANY -->

Unified developer experience for the Logixa package ecosystem.

Logixa CLI is a **pure Dart** command line tool. It does not depend on Flutter,
and it works with **any Dart or Flutter project** — Logixa packages are
optional additions, never a requirement.

## Installation

```yaml
dependencies:
  logixa_cli: ^0.3.1
```

Or activate it globally as a developer tool:

```bash
dart pub global activate logixa_cli
logixa --help
```

## Quick start

```bash
dart pub global activate --source path .
logixa --help
```

Or run without activating:

```bash
dart run bin/logixa.dart --help
```

## Commands (0.3.1)

| Command | What it does |
| --- | --- |
| `logixa list` | List every Logixa package known to the CLI with its capabilities. |
| `logixa info <package>` | Show metadata for one package (`design-system`, `logixa_math`, ...). |
| `logixa doctor` | Diagnose the Dart/Flutter environment, the current project and every Logixa package against it. |

Global options: `--json`, `--verbose` / `-v`, `--no-color`, `--offline`,
`--registry <path>`, `--version`, `--help` / `-h`. Global options may appear
before or after the command name. `--registry` points the CLI at a local
registry JSON file instead of the embedded snapshot (for example
`logixa doctor --registry ./registry.json`).

## `logixa doctor`

`doctor` prints one verdict per package from the Compatibility Matrix:

- The detected toolchain (`dart`, `flutter`) and project kind
  (`flutter app`, `flutter plugin`, `dart package`, or none).
- For every Logixa package: `[OK]` when it can be added to this project,
  `[SETUP]` when it can be used after configuration (for example a backend),
  `[BLOCKED]` when an SDK constraint, project shape or missing `pubspec.yaml`
  makes it incompatible, with the exact reason and fix.
- A project `environment.sdk` / `environment.flutter` range that does not
  overlap a package's range is a hard block, because `pub get` cannot resolve
  it.
- `Can add:` — packages that are compatible right now.
- `Result:` — a one-line summary; the process exits `69` when the Dart SDK is
  missing and `0` otherwise.

`--json` returns the same data as a machine-readable envelope, including
`compatibility.packages`, `recommendations` and `fixes`. The command never
touches the network: version checks use only the embedded registry and the
local project's `pubspec.yaml`.

The registry (`registry.json`) is validated against
`schema/registry.schema.json` on every load; a broken or hand-edited registry
fails fast with `RegistryFormatException` instead of producing wrong verdicts.

## Pub.dev metadata client

`PubDevClient` (exported from `package:logixa_cli/logixa_cli.dart`) is the
optional network client for querying latest published versions:

```dart
final client = PubDevClient();
final result = await client.latestVersionDetailed('logixa_state');
switch (result) {
  case PubDevSuccess(:final version): // latest version string
  case PubDevError(:final failure):   // failure.kind: offline / notFound / network / http / invalidResponse
}
```

`PubDevClient(offline: true)` (or `client.withOffline(true)`) makes every call
return a `PubDevError` with `PubDevFailureKind.offline` without touching the
network. `latestVersion(name)` is the convenience wrapper that returns
`null` instead of a failure.

## Design rules

- **Works without Logixa.** `logixa doctor` diagnoses any Dart or Flutter
  project, including one with zero Logixa dependencies.
- **Pub.dev is the source of versions.** The embedded registry stores identity,
  capabilities, environment ranges and the Compatibility Matrix — not version
  lists.
- **Compatibility Matrix.** Each package is evaluated against the host
  platform (pure Dart / Flutter / backend) and both Dart and Flutter SDK
  constraints, independently.
- **Machine-readable.** Every command supports `--json`; errors are JSON
  envelopes on stdout and human text on stderr.
- **Stable exit codes.** `0` success, `1` failure, `64` usage, `69` missing
  tool, `78` project problem, `130` cancelled.

## Repository layout

```
logixa_cli/
├── bin/logixa.dart            # entry point
├── lib/logixa_cli.dart        # public library surface
├── lib/src/app.dart           # command table + run loop
├── lib/src/core/              # command contract, options, output, errors
├── lib/src/environment/       # Dart/Flutter probing, version constraints
├── lib/src/registry/          # embedded registry, validator, pub.dev client
├── lib/src/commands/          # list, info, doctor
├── registry.json              # schema-validated registry source
├── schema/registry.schema.json
├── test/                      # unit, command, E2E tests
└── .github/workflows/         # CI (Linux + Windows) and publish
```

## Development

```bash
dart pub get
dart format --output=none --set-exit-if-changed lib test bin
dart analyze --fatal-infos
dart test
dart pub publish --dry-run
```

## Publishing to pub.dev

Publishing is done by `.github/workflows/publish.yml` using pub.dev trusted
publishing (OIDC). Push a semver tag:

```bash
git tag v0.3.1 && git push origin v0.3.1
```

or run the workflow manually from the Actions tab (`workflow_dispatch`, choose
the ref). The workflow runs format, analyze, tests and a
`dart pub publish --dry-run` before the real publish, and it is bound to the
`flutter-release` GitHub environment, so the run pauses until a maintainer
approves it. Configure the trusted publisher on pub.dev for repository
`Mostafa-Falcon/logixa_cli`, workflow `publish.yml` and environment
`flutter-release` before the first tag push.

Do not expect `dart pub publish --force` from a local terminal to complete
unattended: it opens an interactive browser OAuth flow and prints
`Waiting for your authorization...`. Use the tag workflow instead.

<!-- LOGIXA:ECOSYSTEM -->
## Part of the Logixa ecosystem

Every Logixa package is **standalone by default** — adopt only what you
need. They are also designed to compose: no package depends on another,
so you can mix and match freely without version lock-in.

| Package | Use it for |
| :--- | :--- |
| [`logixa_design_system`](https://pub.dev/packages/logixa_design_system) | UI kit, theming and ERP widgets |
| [`logixa_state`](https://pub.dev/packages/logixa_state) | Signals, BLoC, commands and Arabic i18n |
| [`logixa_db_sync`](https://pub.dev/packages/logixa_db_sync) | Offline-first SQLite to Supabase sync |
| [`logixa_math`](https://pub.dev/packages/logixa_math) | ERP, payroll, finance and geodesy math |
| [`logixa_logger`](https://pub.dev/packages/logixa_logger) | Structured, privacy-redacting telemetry |
| [`logixa_router`](https://pub.dev/packages/logixa_router) | Typed pure-Dart routing and navigation |
| **`logixa_cli`** (this package) | Developer CLI: diagnostics, compatibility and codegen |
| [`logixa_ecosystem`](https://pub.dev/packages/logixa_ecosystem) | Integration guide and verification suite |

Integrations are opt-in and live in the host app, not in the libraries:
bridge `logixa_state` to `logixa_logger` through `LxStateEngine.observer`,
and feed `logixa_db_sync` (`SyncTelemetry.onEvent` / `SyncConfig.logger`),
`logixa_math` (`LxMathTelemetry.onEvent`) and `logixa_router`
(route/guard events) into `logixa_logger` with `LxTelemetryBridge`. See the
[ecosystem guide](https://github.com/Mostafa-Falcon/logixa_ecosystem#readme)
for end-to-end wiring, including the `LogPipeline.minLevel` gotcha that
silently drops `debug` records.

<!-- /LOGIXA:ECOSYSTEM -->

<!-- LOGIXA:FOOTER -->
## License & changelog

MIT — see the [LICENSE](LICENSE) file and the [CHANGELOG](CHANGELOG.md) for release history.

## Credits

Developed by **Logixa Digital Systems** — Lead Architect:
Eng. Mostafa Mousa (أبو رحيم / Abu Raheem).

- **Official showcase**: [logixa-ds.vercel.app](https://logixa-ds.vercel.app/)
- **pub.dev**: [pub.dev/packages/logixa_cli](https://pub.dev/packages/logixa_cli)
- **Source**: [github.com/Mostafa-Falcon/logixa_cli](https://github.com/Mostafa-Falcon/logixa_cli)

<!-- /LOGIXA:FOOTER -->
