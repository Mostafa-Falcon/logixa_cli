import 'package:logixa_cli/src/core/command.dart';
import 'package:logixa_cli/src/core/context.dart';
import 'package:logixa_cli/src/core/exit_codes.dart';

/// Lists every package known to the CLI registry.
class ListCommand extends CliCommand {
  /// Creates the list command.
  const ListCommand();

  @override
  String get name => 'list';

  @override
  String get description =>
      'List the Logixa packages known to this CLI with their capabilities.';

  @override
  Future<CommandResult> run(CliContext context, List<String> arguments) async {
    final packages = context.registry.packages;

    if (context.settings.json) {
      context.output.json({
        'schemaVersion': 1,
        'command': name,
        'packages': [
          for (final package in packages)
            {
              'id': package.id,
              'package': package.packageName,
              'title': package.title,
              'description': package.description,
              'capabilities': package.capabilities.toList()..sort(),
              'platforms': [
                for (final platform in package.platforms) platform.name,
              ]..sort(),
              'dart': package.dartConstraint,
              'flutter': package.flutterConstraint,
            },
        ],
      });
    } else {
      context.output.line(
        'Logixa packages (registry ${context.registry.schemaVersion}):',
      );
      context.output.line();
      for (final package in packages) {
        context.output.line(
          '${package.id.padRight(14)} ${package.packageName.padRight(22)} '
          '${package.title}',
        );
        context.output.line('  ${package.description}');
        context.output.line(
          '  platforms: ${package.platforms.map((platform) => platform.name).toList()..sort()}',
        );
      }
    }

    return const CommandResult.ok();
  }
}

/// Shows detailed metadata for one package.
class InfoCommand extends CliCommand {
  /// Creates the info command.
  const InfoCommand();

  @override
  String get name => 'info';

  @override
  String get description =>
      'Show metadata for one Logixa package (id or pub name).';

  @override
  String get usage => 'logixa info <package-id>';

  @override
  Future<CommandResult> run(CliContext context, List<String> arguments) async {
    if (arguments.isEmpty) {
      context.output.error('Missing package id. Usage: $usage');
      return const CommandResult(exitCode: ExitCodes.usage);
    }

    final descriptor = context.registry.findPackage(arguments.first);
    if (descriptor == null) {
      context.output.error(
        'Unknown package "${arguments.first}". Run "logixa list" to see '
        'available packages.',
      );
      return const CommandResult(exitCode: ExitCodes.usage);
    }

    if (context.settings.json) {
      context.output.json({
        'schemaVersion': 1,
        'command': name,
        'package': {
          'id': descriptor.id,
          'package': descriptor.packageName,
          'title': descriptor.title,
          'description': descriptor.description,
          'repository': descriptor.repository,
          'capabilities': descriptor.capabilities.toList()..sort(),
          'platforms': [
            for (final platform in descriptor.platforms) platform.name,
          ]..sort(),
          'environment': {
            'dart': descriptor.dartConstraint,
            if (descriptor.flutterConstraint != null)
              'flutter': descriptor.flutterConstraint,
          },
          'requiresBackend': descriptor.requiresBackend,
          'optional': descriptor.optional,
        },
      });
    } else {
      context.output.line('${descriptor.title} (${descriptor.packageName})');
      context.output.line();
      context.output.line(descriptor.description);
      context.output.line();
      context.output.line('id: ${descriptor.id}');
      context.output.line(
        'repository: https://github.com/${descriptor.repository}',
      );
      context.output.line(
        'capabilities: ${descriptor.capabilities.toList()..sort()}',
      );
      context.output.line(
        'platforms: ${descriptor.platforms.map((platform) => platform.name).toList()..sort()}',
      );
      context.output.line('dart: ${descriptor.dartConstraint}');
      final flutterConstraint = descriptor.flutterConstraint;
      if (flutterConstraint != null) {
        context.output.line('flutter: $flutterConstraint');
      }
      context.output.line('requires backend: ${descriptor.requiresBackend}');
    }

    return const CommandResult.ok();
  }
}
