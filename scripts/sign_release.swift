// Ed25519 signatures for release archives. The app's Updater checks `LumaIME.zip.sig` against the
// public key in Sources/App/Updater.swift (`releasePublicKey`) before it installs anything.
//
//   swift scripts/sign_release.swift keygen <keyfile>
//       Makes a key pair: writes the private key to <keyfile> (owner-only) and prints the public
//       key for releasePublicKey. Keep a copy of <keyfile> somewhere safe: without it no later
//       release will install itself, and users would have to reinstall by hand.
//   swift scripts/sign_release.swift sign <keyfile> <zip> [<expected public key>]
//       Writes <zip>.sig: the base64 signature over the archive's SHA-256 digest. With an expected
//       public key, refuses to sign with any other key.
import CryptoKit
import Foundation

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

func readKey(_ path: String) -> Curve25519.Signing.PrivateKey {
    guard let text = try? String(contentsOfFile: path, encoding: .utf8),
          let raw = Data(base64Encoded: text.trimmingCharacters(in: .whitespacesAndNewlines)),
          let key = try? Curve25519.Signing.PrivateKey(rawRepresentation: raw) else {
        fail("cannot read a signing key from \(path)")
    }
    return key
}

let args = CommandLine.arguments
switch args.count > 1 ? args[1] : "" {
case "keygen" where args.count == 3:
    let path = args[2]
    guard !FileManager.default.fileExists(atPath: path) else { fail("\(path) exists; not overwriting it") }
    try? FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent,
                                             withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    let key = Curve25519.Signing.PrivateKey()
    let text = Data((key.rawRepresentation.base64EncodedString() + "\n").utf8)
    guard FileManager.default.createFile(atPath: path, contents: text, attributes: [.posixPermissions: 0o600]) else {
        fail("cannot write \(path)")
    }
    print(key.publicKey.rawRepresentation.base64EncodedString())

case "sign" where args.count == 4 || args.count == 5:
    let key = readKey(args[2])
    let publicKey = key.publicKey.rawRepresentation.base64EncodedString()
    if args.count == 5, args[4] != publicKey {
        fail("this key's public half (\(publicKey)) isn't the app's releasePublicKey (\(args[4]))")
    }
    let zip = URL(fileURLWithPath: args[3])
    guard let data = try? Data(contentsOf: zip, options: .mappedIfSafe) else { fail("cannot read \(zip.path)") }
    let digest = Data(SHA256.hash(data: data))
    guard let signature = try? key.signature(for: digest), key.publicKey.isValidSignature(signature, for: digest) else {
        fail("signing failed")
    }
    let sig = zip.appendingPathExtension("sig")
    do {
        try (signature.base64EncodedString() + "\n").write(to: sig, atomically: true, encoding: .utf8)
    } catch {
        fail("cannot write \(sig.path)")
    }
    print("signed → \(sig.path)")

default:
    fail("usage: sign_release.swift keygen <keyfile> | sign <keyfile> <zip> [<expected public key>]")
}
