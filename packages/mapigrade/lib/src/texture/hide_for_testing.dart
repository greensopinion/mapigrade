/// How `hideForTesting` hides the application on macOS.
enum HideForTesting {
  /// Restores the windows and shows the application.
  none,

  /// Minimizes the window of every engine that registered the plugin.
  minimizeWindows,

  /// Hides the application.
  hideApplication,
}
