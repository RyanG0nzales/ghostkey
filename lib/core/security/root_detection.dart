/// Root/jailbreak detection — currently a stub.
///
/// The canonical Flutter plugin (`flutter_jailbreak_detection`) is
/// unmaintained and breaks AGP 8+ / JVM 21 builds. Until a maintained
/// replacement is wired in, this returns `false` so the unlock UI never
/// shows the rooted-device banner.
///
/// Any client-side check is bypassable by design — it is a *warning signal*,
/// not a security boundary. The vault's protection comes from Argon2id +
/// AES-GCM, not from refusing to run on a rooted device.
class RootDetection {
  const RootDetection();

  Future<bool> isCompromised() async => false;
}
