/// Throws an [ArgumentError] named `defaultUserAgent` unless [value] is null
/// or a `User-Agent` value that MapLibre accepts: not empty, not only spaces
/// and horizontal tabs, and made of printable ASCII and horizontal tabs.
void checkDefaultUserAgent(String? value) {
  if (value == null) return;
  if (value.codeUnits.every((c) => c == 0x20 || c == 0x09)) {
    throw ArgumentError.value(
      value,
      'defaultUserAgent',
      'must contain a character other than space and horizontal tab',
    );
  }
  if (value.codeUnits.any((c) => c != 0x09 && (c < 0x20 || c > 0x7e))) {
    throw ArgumentError.value(
      value,
      'defaultUserAgent',
      'must contain only printable ASCII characters and horizontal tabs',
    );
  }
}
