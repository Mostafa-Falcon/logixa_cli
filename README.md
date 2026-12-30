# Logixa CLI

Unified developer experience for the Logixa package ecosystem.

Logixa CLI is a **pure Dart** command line tool. It does not depend on Flutter,
and it works with **any Dart or Flutter project** — Logixa packages are
optional additions, never a requirement.

## Quick start

```bash
dart pub global activate --source path .
logixa --help
```

Or run without activating:

```bash
dart run bin/logixa.dart --help
```

## Commands (0.3.0)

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
git tag v0.3.0 && git push origin v0.3.0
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

## License

MIT — Logixa Digital Systems.
