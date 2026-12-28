import CryptoKit
import Foundation

// A working signing key can still belong to a different app.
func verifyUpdate() throws -> Bool {
    let args = CommandLine.arguments
    guard args.count == 6, let key = Data(base64Encoded: args[3]) else { return false }
    let feed = try XMLDocument(contentsOf: URL(fileURLWithPath: args[1]), options: .nodeLoadExternalEntitiesNever)
    let archive = URL(fileURLWithPath: args[2])
    let data = try Data(contentsOf: archive)
    let items = try feed.nodes(forXPath: "/rss/channel/item")
    guard items.count == 1, let item = items.first as? XMLElement,
          item.elements(forName: "sparkle:version").first?.stringValue == args[4],
          item.elements(forName: "sparkle:shortVersionString").first?.stringValue == args[4],
          item.elements(forName: "enclosure").count == 1,
          let enclosure = item.elements(forName: "enclosure").first,
          enclosure.attribute(forName: "url")?.stringValue == args[5] + archive.lastPathComponent,
          enclosure.attribute(forName: "length")?.stringValue == String(data.count),
          let encoded = enclosure.attribute(forName: "sparkle:edSignature")?.stringValue,
          let signature = Data(base64Encoded: encoded) else { return false }
    return try Curve25519.Signing.PublicKey(rawRepresentation: key).isValidSignature(signature, for: data)
}

guard (try? verifyUpdate()) == true else {
    FileHandle.standardError.write(Data("Sparkle feed missing or mismatched with the app version, public key or ZIP.\n".utf8))
    exit(1)
}
