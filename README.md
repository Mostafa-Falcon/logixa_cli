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

## Commands (0.1.0)

| Command | What it does |
| --- | --- |
| `logixa list` | List every Logixa package known to the CLI with its capabilities. |
| `logixa info <package>` | Show metadata for one package (`design-system`, `logixa_math`, ...). |
| `logixa doctor` | Diagnose the Dart/Flutter environment and the current project. |

Global options: `--json`, `--verbose` / `-v`, `--no-color`, `--offline`,
`--version`, `--help` / `-h`.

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
├── lib/src/registry/          # embedded registry, pub.dev metadata client
├── lib/src/commands/          # list, info, doctor
├── registry.json              # schema-validated registry source
├── schema/registry.schema.json
├── test/                      # unit, command, E2E tests
└── .github/workflows/         # CI (Linux + Windows)
```

## Development

```bash
dart pub get
dart format --output=none --set-exit-if-changed lib test bin
dart analyze --fatal-infos
dart test
```

## License

MIT — Logixa Digital Systems.
