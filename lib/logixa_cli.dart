/// Logixa Developer CLI — unified developer experience for the Logixa
/// package ecosystem.
///
/// Import this library to embed the CLI in another Dart tool or to test its
/// commands in-process:
///
/// ```dart
/// final cli = LogixaCli();
/// final exitCode = await cli.run(['doctor', '--json']);
/// ```
library;

export 'src/app.dart' show LogixaCli;
export 'src/commands/add.dart' show AddCommand;
export 'src/commands/create.dart'
    show CreateCommand, ParsedScaffoldArguments, parseScaffoldArguments;
export 'src/commands/doctor.dart'
    show
        CompatibilityEngine,
        CompatibilityStatus,
        CompatibilityVerdict,
        DoctorCommand,
        PackageCompatibility,
        PubRanges;
export 'src/commands/doctor_report.dart'
    show DoctorCheck, DoctorReport, printDoctorReport;
export 'src/commands/generate.dart' show GenerateCommand;
export 'src/commands/init.dart'
    show
        InitCommand,
        PubspecUpdate,
        declaredDependencyNames,
        updatePubspecDependencies;
export 'src/commands/inventory.dart' show InfoCommand, ListCommand;
export 'src/commands/lx_tools.dart'
    show
        LxToolsCommand,
        LxToolsEvent,
        LxToolsSummary,
        LxToolsTransition,
        formatSummary,
        formatTimeline,
        parseExport,
        renderTraceHtml;
export 'src/commands/upgrade.dart'
    show
        UpgradeCommand,
        UpgradeEntry,
        UpgradeWriteResult,
        classifyConstraint,
        rewriteLogixaConstraint;
export 'src/core/cancellation.dart' show CancellationToken;
export 'src/core/change_mode.dart' show ChangeMode;
export 'src/core/cli_log.dart' show CliLog, mirrorRecordToOutput;
export 'src/core/command.dart' show CliCommand, CommandResult, GlobalOptions;
export 'src/core/context.dart' show CliContext, CliSettings;
export 'src/core/errors.dart'
    show CliError, EnvironmentError, ProjectError, UsageError;
export 'src/core/exit_codes.dart' show ExitCodeName, ExitCodes;
export 'src/core/output.dart'
    show BufferOutputSink, ConsoleOutputSink, OutputSink;
export 'src/environment/environment.dart'
    show EnvironmentProbe, HostEnvironment, ProjectKind;
export 'src/environment/process_runner.dart'
    show IoProcessRunner, ProcessResultData, ProcessRunner;
export 'src/environment/version.dart'
    show
        AnyVersion,
        CaretConstraint,
        ComparisonConstraint,
        IntersectionConstraint,
        ToolVersion,
        UnsupportedConstraint,
        VersionConstraint;
export 'src/registry/pub_dev_client.dart'
    show
        PubDevClient,
        PubDevError,
        PubDevFailure,
        PubDevFailureKind,
        PubDevResult,
        PubDevSuccess;
export 'src/registry/registry.dart'
    show
        CompatibilityRow,
        EcosystemInfo,
        HostPlatform,
        LogixaRegistry,
        PackageDescriptor,
        platformFromName;
export 'src/registry/registry_validator.dart'
    show RegistryFormatException, RegistryValidator;

export 'src/scaffold/scaffold_options.dart'
    show ScaffoldFeatures, ScaffoldKind, ScaffoldOptions;
export 'src/scaffold/scaffold_plan.dart'
    show
        ScaffoldFile,
        ScaffoldPlan,
        ScaffoldWriteResult,
        ScaffoldWriter,
        directoryHasContent,
        resolveProjectRoot;
export 'src/templates/feature_templates.dart'
    show
        FeatureKind,
        FeaturePlan,
        FeatureRequest,
        InvalidFeatureName,
        buildFeaturePlan,
        camelCase,
        pascalCase,
        validateFeatureName;
export 'src/templates/generate_templates.dart'
    show
        GenerateKind,
        GenerateNotSupported,
        GeneratePlan,
        GenerateRequest,
        InvalidGenerateName,
        buildGeneratePlan,
        generatedModelTemplate,
        i18nTemplate,
        routeTemplate,
        validateGenerateName;
