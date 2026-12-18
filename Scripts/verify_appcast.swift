// Checks an update the way an installed PrivacyLens will: is the DMG signed with the
// private key that belongs to the public key inside the app?
// Usage: swift verify_appcast.swift appcast.xml PrivacyLens.dmg PrivacyLens.app
import CryptoKit
import Foundation

func fail(_ message: String) -> Never { print("❌ \(message)"); exit(1) }

let paths = CommandLine.arguments.dropFirst().map { URL(fileURLWithPath: $0) }
let feed = try XMLDocument(contentsOf: paths[0])
let dmg = try Data(contentsOf: paths[1])
let info = NSDictionary(contentsOf: paths[2].appendingPathComponent("Contents/Info.plist"))

guard let key = Data(base64Encoded: info?["SUPublicEDKey"] as? String ?? ""), key.count == 32 else {
    fail("The app has no Sparkle public key: set SPARKLE_PUBLIC_KEY in the Xcode project.")
}
let signatures = try feed.nodes(forXPath: "//enclosure/@*[name()='sparkle:edSignature']")
guard signatures.count == 1, let signature = Data(base64Encoded: signatures[0].stringValue ?? "") else {
    fail("appcast.xml should hold exactly one signed update.")
}
guard try Curve25519.Signing.PublicKey(rawRepresentation: key).isValidSignature(signature, for: dmg) else {
    fail("The update isn't signed with the key that belongs to this app. Installed copies would refuse it.")
}
print("✅ Installed copies will accept this update.")
