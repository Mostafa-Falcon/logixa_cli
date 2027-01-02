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
  logixa_cli: ^0.6.0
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

## Commands (0.6.0)

| Command | What it does |
| --- | --- |
| `logixa list` | List every Logixa package known to the CLI with its capabilities. |
| `logixa info <package>` | Show metadata for one package (`design-system`, `logixa_math`, ...). |
| `logixa doctor` | Diagnose the Dart/Flutter environment, the current project and every Logixa package against it. |
| `logixa check` | Run the project doctor checks and summarise pass/warn/block results. |
| `logixa graph` | Render the package/feature dependency graph from the registry. |
| `logixa create project <name>` | Scaffold a new Flutter app or Dart package wired with the selected Logixa libraries. |
| `logixa init` | Add Logixa scaffolding and dependencies to an existing Dart/Flutter project without overwriting files. |
| `logixa add <kind> <name>` | Generate a new `store`, `screen`, `service` or `model` inside the current project. |
| `logixa generate <kind> <name>` | Generate a `model`, `route` or `i18n` file inside the current project. |
| `logixa upgrade` | Compare the project's `logixa_*` dependencies with pub.dev and optionally bump them. |
| `logixa lx-tools <export.json>` | Render an `LxDevTools` JSON export as a text timeline, summary or standalone HTML viewer. |

### `logixa create project`

```bash
logixa create project todo_app --router --logger --design-system
logixa create project calc --kind dart --math --logger
logixa create project todo_app --dry-run        # preview the file list only
```

| Option | Meaning |
| --- | --- |
| `--kind flutter\|dart` | Project kind (default: `flutter`). |
| `--description <text>` | One-line description written to `pubspec.yaml` and the README. |
| `--org <reverse.dns>` | Organization prefix for bundle identifiers. |
| `--state` / `--no-state` | Include `logixa_state` (default: on). |
| `--design-system` | Include `logixa_design_system` (Flutter only). |
| `--router` | Include `logixa_router`. |
| `--logger` | Include `logixa_logger` and wire it to `LxStateEngine.observer`. |
| `--math` | Include `logixa_math`. |
| `--db-sync` | Include `logixa_db_sync` (needs a backend at runtime). |
| `--features a,b,c` | Comma list of feature names; `none` builds a plain starter. |
| `--no-tests` / `--no-analysis` | Skip the starter test / `analysis_options.yaml`. |
| `--dry-run` / `--apply` | Preview without writing / write explicitly (apply is the default). |

Every generated project is a working starter: `lib/main.dart` runs as-is,
`lib/home_page.dart` shows a scoped `LxStore` + `LxWatch` counter, `lib/i18n.dart`
carries English and Arabic translations, and `test/app_test.dart` passes with
`flutter test` / `dart test`. `--json` returns the written file list, selected
packages and feature map. Existing non-empty directories are refused with exit
code `78`.

### `logixa init`

Run inside an existing project that already has a `pubspec.yaml`. `init` reads
the project kind from `environment.flutter`, appends any missing Logixa
dependencies to the `dependencies:` block (preserving comments and formatting),
and writes only files that do not exist yet. Running it twice changes nothing.

### `logixa add`

Run inside a project that has a `pubspec.yaml`. `add` writes one feature slice
using the same naming rules as `create` (lower `snake_case`, no reserved
words):

```bash
logixa add store cart            # lib/stores/cart_store.dart + test (Flutter)
logixa add screen checkout       # lib/screens/checkout_screen.dart (Flutter only)
logixa add service api_client    # lib/services/api_client_service.dart
logixa add model order_item      # lib/models/order_item.dart
logixa add store cart --dry-run  # preview the files only
```

| Target | Output | Notes |
| --- | --- | --- |
| `store` | `LxStore` subclass with a `signal<int>` counter, `increment()` and `reset()` | Also writes `test/stores/<name>_store_test.dart` in Flutter projects. |
| `screen` | `StatelessWidget` page with an `LxScope<...Store>` + `LxWatch` | Refused in pure Dart projects (exit `78`). |
| `service` | Plain Dart service class with a `Future<String> fetch()` stub | — |
| `model` | Immutable data class with `copyWith`, `==`, `hashCode`, `toString` | — |

Existing files are never overwritten: a conflicting path fails with exit code
`78` before anything is written. `--json` returns
`{kind, name, dryRun, files, written, skipped}`.

### `logixa generate`

Generate one focused artefact inside an existing project:

```bash
logixa generate model order_item     # lib/models/order_item.dart (all projects)
logixa generate route cart           # lib/routes/cart_route.dart (Flutter only)
logixa generate i18n ar              # lib/i18n/ar.dart (Flutter only)
logixa generate route cart --dry-run # preview the files only
```

| Target | Output | Notes |
| --- | --- | --- |
| `model` | Immutable class with `fromJson`, `toJson`, `copyWith`, `==`, `hashCode`, `toString` | Works in pure Dart and Flutter projects. |
| `route` | `const LxRoute` with typed name/path constants | Flutter only; adds `logixa_router` to `pubspec.yaml` unless `--no-pubspec` is passed. |
| `i18n` | `const Map<String, LxTranslation>` for one locale (`ar`, `en`, ...) | Flutter only; locale must match `^[a-z]{2,3}$`. |

Existing files are never overwritten (exit `78`), and `--json` returns
`{kind, name, dryRun, files, written, pubspec: {changed, added}}`.

### `logixa upgrade`

Reads the `logixa_*` entries in `dependencies:` and compares each constraint
with the latest version on pub.dev:

```bash
logixa upgrade                  # preview: up-to-date / outdated / ahead / unresolved
logixa upgrade --apply          # rewrite outdated constraints to ^<latest>
logixa upgrade --offline        # skip the network; every entry is reported offline
```

`--apply` only rewrites plain `pkg: constraint` lines and keeps comments and
formatting; `path`/`git`/`sdk` entries are never touched. `--json` returns
`{dryRun, applied, entries: [{package, declared, latest, status, error}]}`.

### `logixa lx-tools`

Reads the file written by `LxDevTools.exportJson()` and turns it into a
readable timeline (or a viewer you can open in a browser):

```bash
logixa lx-tools devtools.json              # timeline + summary
logixa lx-tools devtools.json --summary    # counts per kind and label
logixa lx-tools devtools.json --kind error # one kind only
logixa lx-tools devtools.json --limit 20   # last 20 events
logixa lx-tools devtools.json --html trace.html  # self-contained HTML
logixa lx-tools devtools.json --json       # machine-readable payload
```

```dart
// In the app under test or on a debug screen:
final devtools = LxDevTools(capacity: 500)..install();
// ... exercise the app ...
File('devtools.json').writeAsStringSync(devtools.exportJson());
```

### Structured logging and `--verbose`

Every command run is traced through the `logixa_logger` pipeline. With
`--verbose` (`-v`) the records (`command.start`, `add.plan`, `command.done`,
...) are mirrored to the debug stream; without it the debug stream stays
empty and `--json` stdout is never polluted.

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
├── lib/src/commands/          # list, info, doctor, check, graph, create, init, add
├── lib/src/scaffold/          # scaffold options, plans and file writer
├── lib/src/templates/         # project, feature and file templates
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
