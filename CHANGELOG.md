# Changelog

All notable changes to `logixa_cli` are documented here.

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
