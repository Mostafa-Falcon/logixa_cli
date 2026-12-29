/// Whether an operation changed something or only inspected it.
enum ChangeMode {
  /// The operation reads state and never writes to the project.
  preview,

  /// The operation writes changes to the project.
  apply,
}
