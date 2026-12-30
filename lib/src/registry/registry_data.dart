/// Embedded Logixa registry snapshot (source of truth: registry.json).
library;

/// JSON snapshot of the embedded registry.
const String embeddedRegistryJson = '''
{
  "schemaVersion": 1,
  "source": "embedded",
  "packages": [
    {
      "id": "design-system",
      "packageName": "logixa_design_system",
      "title": "Logixa Design System",
      "description": "Brand-aware, responsive, RTL-ready Flutter UI system with 130+ widgets and theme tokens.",
      "repository": "Mostafa-Falcon/logixa_design_system",
      "platforms": [
        "flutter"
      ],
      "capabilities": [
        "ui",
        "theming",
        "responsive",
        "rtl",
        "widgets"
      ],
      "environment": {
        "dart": "^3.13.0",
        "flutter": ">=3.47.0"
      },
      "requiresBackend": false,
      "optional": true
    },
    {
      "id": "state",
      "packageName": "logixa_state",
      "title": "Logixa State",
      "description": "Scoped reactive state primitives for Dart and Flutter.",
      "repository": "Mostafa-Falcon/logixa_state",
      "platforms": [
        "dart",
        "flutter"
      ],
      "capabilities": [
        "state",
        "reactive",
        "scoped"
      ],
      "environment": {
        "dart": "^3.8.0",
        "flutter": ">=3.24.0"
      },
      "requiresBackend": false,
      "optional": true
    },
    {
      "id": "db-sync",
      "packageName": "logixa_db_sync",
      "title": "Logixa DB Sync",
      "description": "Offline-first local-to-cloud sync for Flutter with Supabase, durable retry queue and realtime changes.",
      "repository": "Mostafa-Falcon/logixa_db_sync",
      "platforms": [
        "flutter"
      ],
      "capabilities": [
        "offline-first",
        "sync",
        "storage",
        "realtime",
        "requires-backend"
      ],
      "environment": {
        "dart": "^3.13.0",
        "flutter": ">=3.24.0"
      },
      "requiresBackend": true,
      "optional": true
    },
    {
      "id": "math",
      "packageName": "logixa_math",
      "title": "Logixa Math",
      "description": "Pure Dart math: linear algebra, calculus, statistics, finance and geospatial helpers.",
      "repository": "Mostafa-Falcon/logixa_math",
      "platforms": [
        "dart",
        "flutter"
      ],
      "capabilities": [
        "math",
        "finance",
        "algorithms"
      ],
      "environment": {
        "dart": "^3.13.0"
      },
      "requiresBackend": false,
      "optional": true
    },
    {
      "id": "router",
      "packageName": "logixa_router",
      "title": "Logixa Router",
      "description": "Typed, predictable routing and navigation foundation for Dart and Flutter with route guards and deep-link matching.",
      "repository": "Mostafa-Falcon/logixa_router",
      "platforms": [
        "dart",
        "flutter"
      ],
      "capabilities": [
        "routing",
        "navigation",
        "deep-links"
      ],
      "environment": {
        "dart": "^3.13.0",
        "flutter": ">=3.24.0"
      },
      "requiresBackend": false,
      "optional": true
    },
    {
      "id": "logger",
      "packageName": "logixa_logger",
      "title": "Logixa Logger",
      "description": "Structured, non-blocking, privacy-redacting logging for Dart and Flutter.",
      "repository": "Mostafa-Falcon/logixa_logger",
      "platforms": [
        "dart",
        "flutter"
      ],
      "capabilities": [
        "logging",
        "observability",
        "diagnostics"
      ],
      "environment": {
        "dart": "^3.13.0"
      },
      "requiresBackend": false,
      "optional": true
    }
  ],
  "ecosystem": {
    "packageName": "logixa_ecosystem",
    "repository": "Mostafa-Falcon/logixa_ecosystem",
    "role": "Integration guide and verification suite; never a CLI runtime dependency.",
    "publishToPubDev": false
  }
}
''';
