import 'h3_service_interface.dart';

/// Stub factory — thrown when the platform cannot be determined.
/// Critical for CI/CD stability: prevents silent failures during automated builds.
H3ServiceBase createH3Service() => throw UnsupportedError(
      '[H3Service] Cannot instantiate: '
      'current platform is not supported (neither dart:io nor dart:js_interop detected). '
      'Ensure you are building for Android, iOS, Web, or Desktop.',
    );
