import 'dart:io';

/// One file to be written by a scaffold plan.
class ScaffoldFile {
  /// Creates a planned file.
  const ScaffoldFile({
    required this.path,
    required this.content,
    this.overwrite = false,
    this.executable = false,
  });

  /// Path relative to the project root, using `/` separators.
  final String path;

  /// Full file content.
  final String content;

  /// Whether an existing file may be replaced.
  ///
  /// `create` refuses to touch an existing non-empty directory at all, while
  /// `init` uses this flag to protect files the user already customised
  /// (for example `pubspec.yaml` is merged instead of overwritten).
  final bool overwrite;

  /// Whether the file should be marked executable (POSIX).
  final bool executable;

  /// Normalized path with platform separators.
  String platformPath(String root) =>
      '$root${Platform.pathSeparator}${path.replaceAll('/', Platform.pathSeparator)}';
}

/// Ordered set of files produced by a scaffolder.
class ScaffoldPlan {
  /// Creates a plan.
  ScaffoldPlan({
    required this.files,
    required this.summary,
    this.notes = const <String>[],
  });

  /// Files to write, in creation order.
  final List<ScaffoldFile> files;

  /// One-line human summary of the plan.
  final String summary;

  /// Optional follow-up notes printed after the write.
  final List<String> notes;

  /// Relative paths of every planned file.
  List<String> get paths => [for (final file in files) file.path];

  /// Machine-readable plan description (paths only, no file contents).
  Map<String, Object?> toJson() => <String, Object?>{
    'summary': summary,
    'files': [for (final file in files) file.path],
    'notes': notes,
  };
}

/// Outcome of applying a [ScaffoldPlan] to disk.
class ScaffoldWriteResult {
  /// Creates a write result.
  const ScaffoldWriteResult({
    required this.written,
    required this.skipped,
    required this.root,
  });

  /// Relative paths actually written.
  final List<String> written;

  /// Relative paths skipped because they already existed and the plan did not
  /// allow overwriting them.
  final List<String> skipped;

  /// Absolute project root the plan was applied to.
  final String root;

  /// Whether any file was written.
  bool get changed => written.isNotEmpty;
}

/// Applies a [ScaffoldPlan] to disk with conflict protection.
class ScaffoldWriter {
  /// Creates a writer.
  const ScaffoldWriter();

  /// Writes every file in [plan] under [root].
  ///
  /// Files whose target already exists are skipped unless the file allows
  /// [ScaffoldFile.overwrite]. Directories are created on demand. Writing is
  /// performed in plan order so `pubspec.yaml` lands before sources that
  /// reference it.
  ScaffoldWriteResult apply(ScaffoldPlan plan, String root) {
    final written = <String>[];
    final skipped = <String>[];
    for (final file in plan.files) {
      final target = File(file.platformPath(root));
      if (target.existsSync() && !file.overwrite) {
        skipped.add(file.path);
        continue;
      }
      target.parent.createSync(recursive: true);
      target.writeAsStringSync(file.content);
      written.add(file.path);
    }
    return ScaffoldWriteResult(written: written, skipped: skipped, root: root);
  }
}

/// Resolves the absolute target directory for a new project named [name]
/// under [baseDirectory].
String resolveProjectRoot(String baseDirectory, String name) {
  final separator = Platform.pathSeparator;
  final trimmed = baseDirectory.endsWith(separator)
      ? baseDirectory.substring(0, baseDirectory.length - 1)
      : baseDirectory;
  return '$trimmed$separator$name';
}

/// Whether [directory] exists and already contains entries.
bool directoryHasContent(Directory directory) {
  if (!directory.existsSync()) {
    return false;
  }
  return directory.listSync().isNotEmpty;
}
