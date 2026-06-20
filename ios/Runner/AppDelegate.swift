import Flutter
import UIKit
import LocalAuthentication
import Security

@main
@objc class AppDelegate: FlutterAppDelegate {

  private let channelName = "ghostkey/security"
  // Tag identifying our Secure Enclave key in the keychain.
  private let keyTag = "com.ghostkey.ghostkey.biometric.kek.v1".data(using: .utf8)!
  // ECIES: ephemeral-static ECDH + AES-GCM. Encrypt uses the public key (no
  // biometric); decrypt uses the Secure Enclave private key (biometric-gated).
  private let algorithm: SecKeyAlgorithm = .eciesEncryptionCofactorVariableIVX963SHA256AESGCM

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    if let controller = window?.rootViewController as? FlutterViewController {
      let channel = FlutterMethodChannel(
        name: channelName,
        binaryMessenger: controller.binaryMessenger
      )
      channel.setMethodCallHandler { [weak self] call, result in
        guard let self = self else { return }
        switch call.method {
        case "biometricKeyAvailable":
          result(self.isBiometricKeyAvailable())
        case "wrapKey":
          self.wrapKey(call, result)
        case "unwrapKey":
          self.unwrapKey(call, result)
        case "clearBiometricKey":
          self.clearBiometricKey(result)
        default:
          // Developer-mode probes are Android-only; Dart never calls them here.
          result(FlutterMethodNotImplemented)
        }
      }
    }
    GeneratedPluginRegistrant.register(with: self)
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  // MARK: - Hardware-backed biometric key wrapping

  private func isBiometricKeyAvailable() -> Bool {
    var error: NSError?
    return LAContext().canEvaluatePolicy(
      .deviceOwnerAuthenticationWithBiometrics,
      error: &error
    )
  }

  /// Loads the existing Secure Enclave private key, optionally attaching an
  /// LAContext so a private-key operation shows our reason string.
  private func loadPrivateKey(reason: String?) -> SecKey? {
    var query: [String: Any] = [
      kSecClass as String: kSecClassKey,
      kSecAttrApplicationTag as String: keyTag,
      kSecAttrKeyType as String: kSecAttrKeyTypeECSECPrimeRandom,
      kSecReturnRef as String: true,
    ]
    if let reason = reason {
      let context = LAContext()
      context.localizedReason = reason
      query[kSecUseAuthenticationContext as String] = context
    }
    var item: CFTypeRef?
    let status = SecItemCopyMatching(query as CFDictionary, &item)
    guard status == errSecSuccess, let item = item else { return nil }
    // Safe: the query constrains the result to a key reference.
    return (item as! SecKey)
  }

  private func createPrivateKey() -> SecKey? {
    var error: Unmanaged<CFError>?
    guard let access = SecAccessControlCreateWithFlags(
      kCFAllocatorDefault,
      kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
      [.privateKeyUsage, .biometryCurrentSet],
      &error
    ) else { return nil }

    let privateKeyAttrs: [String: Any] = [
      kSecAttrIsPermanent as String: true,
      kSecAttrApplicationTag as String: keyTag,
      kSecAttrAccessControl as String: access,
    ]

    var attributes: [String: Any] = [
      kSecAttrKeyType as String: kSecAttrKeyTypeECSECPrimeRandom,
      kSecAttrKeySizeInBits as String: 256,
      kSecPrivateKeyAttrs as String: privateKeyAttrs,
    ]
    // The Secure Enclave only exists on real hardware; on the simulator we fall
    // back to a software-backed key so debug builds still run.
    #if !targetEnvironment(simulator)
    attributes[kSecAttrTokenID as String] = kSecAttrTokenIDSecureEnclave
    #endif

    guard let key = SecKeyCreateRandomKey(attributes as CFDictionary, &error) else {
      return nil
    }
    return key
  }

  private func ensurePrivateKey() -> SecKey? {
    return loadPrivateKey(reason: nil) ?? createPrivateKey()
  }

  private func wrapKey(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    guard
      let args = call.arguments as? [String: Any],
      let typed = args["key"] as? FlutterStandardTypedData
    else {
      result(FlutterError(code: "bad_args", message: "missing key", details: nil))
      return
    }
    guard
      let privateKey = ensurePrivateKey(),
      let publicKey = SecKeyCopyPublicKey(privateKey)
    else {
      result(FlutterError(code: "no_key", message: "could not create key", details: nil))
      return
    }
    guard SecKeyIsAlgorithmSupported(publicKey, .encrypt, algorithm) else {
      result(FlutterError(code: "algo", message: "algorithm unsupported", details: nil))
      return
    }
    var error: Unmanaged<CFError>?
    guard let cipher = SecKeyCreateEncryptedData(
      publicKey, algorithm, typed.data as CFData, &error
    ) else {
      let msg = error?.takeRetainedValue().localizedDescription ?? "encrypt failed"
      result(FlutterError(code: "wrap_failed", message: msg, details: nil))
      return
    }
    result((cipher as Data).base64EncodedString())
  }

  private func unwrapKey(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    guard
      let args = call.arguments as? [String: Any],
      let wrapped = args["wrapped"] as? String,
      let cipherData = Data(base64Encoded: wrapped)
    else {
      result(FlutterError(code: "bad_args", message: "missing wrapped", details: nil))
      return
    }
    // SecKeyCreateDecryptedData blocks while the biometric sheet is shown, so
    // run it off the main thread and hop back to deliver the result.
    DispatchQueue.global(qos: .userInitiated).async {
      guard let privateKey = self.loadPrivateKey(reason: "Unlock your GhostKey vault") else {
        DispatchQueue.main.async {
          result(FlutterError(code: "no_key", message: "biometric key missing", details: nil))
        }
        return
      }
      guard SecKeyIsAlgorithmSupported(privateKey, .decrypt, self.algorithm) else {
        DispatchQueue.main.async {
          result(FlutterError(code: "algo", message: "algorithm unsupported", details: nil))
        }
        return
      }
      var error: Unmanaged<CFError>?
      let plain = SecKeyCreateDecryptedData(
        privateKey, self.algorithm, cipherData as CFData, &error
      )
      DispatchQueue.main.async {
        if let plain = plain {
          result(FlutterStandardTypedData(bytes: plain as Data))
        } else {
          let cfError = error?.takeRetainedValue()
          let msg = cfError?.localizedDescription ?? "decrypt failed"
          let code = cfError.map { Int(CFErrorGetCode($0)) } ?? -1
          result(FlutterError(code: "unwrap_failed", message: msg, details: code))
        }
      }
    }
  }

  private func clearBiometricKey(_ result: @escaping FlutterResult) {
    let query: [String: Any] = [
      kSecClass as String: kSecClassKey,
      kSecAttrApplicationTag as String: keyTag,
    ]
    SecItemDelete(query as CFDictionary)
    result(nil)
  }
}
