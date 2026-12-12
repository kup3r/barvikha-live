import Foundation
import CryptoKit

enum ResourceError: Error { case unsafePath }
enum LegacyTextureAdapter {
    struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }
}
let fixture = try JSONDecoder().decode([String: String].self, from: Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1])))
let sourcePeds = fixture["originalPeds"]!, sourceVehicles = fixture["originalVehicles"]!, skin = fixture["skinDefinition"]!
for (data, expected) in [(sourcePeds,fixture["sourcePedsSHA256"]!), (sourceVehicles,fixture["sourceVehiclesSHA256"]!)] {
    let actual = SHA256.hash(data: Data(data.utf8)).map { String(format: "%02x", $0) }.joined()
    guard actual == expected else { fatalError("Actual source fixture hash mismatch") }
}
var reproduced = false
do { _ = try OfflineTestContent.replaceDefinition(in: sourcePeds, id: 8, replacement: skin) }
catch { reproduced = error.localizedDescription.contains("8") }
guard reproduced else { fatalError("Old missing-ped failure was not reproduced") }
let fm = FileManager.default
let root = fm.temporaryDirectory.appendingPathComponent("offline-model-test-"+UUID().uuidString)
defer { try? fm.removeItem(at: root) }
for directory in ["data","SAMP"] { try fm.createDirectory(at: root.appendingPathComponent(directory), withIntermediateDirectories: true) }
try sourcePeds.write(to: root.appendingPathComponent("data/peds.ide"), atomically: true, encoding: .utf8)
try sourceVehicles.write(to: root.appendingPathComponent("data/vehicles.ide"), atomically: true, encoding: .utf8)
try "peds\n\(skin)\nend\n".write(to: root.appendingPathComponent("SAMP/peds.ide"), atomically: true, encoding: .utf8)
try "cars\n\(fixture["divoDefinition"]!)\nend\n".write(to: root.appendingPathComponent("SAMP/vehicles.ide"), atomically: true, encoding: .utf8)
try OfflineTestContent.installModelDefinitions(root: root)
let installed = try String(contentsOf: root.appendingPathComponent("data/peds.ide"), encoding: .utf8)
let rows = installed.components(separatedBy: .newlines).filter { $0.split(separator: ",").first?.trimmingCharacters(in: .whitespaces) == "8" }
guard rows == [skin], installed.components(separatedBy: .newlines).filter({ $0 != skin }) == sourcePeds.components(separatedBy: .newlines) else { fatalError("Ped insertion changed unrelated definitions") }
let vehicles = try String(contentsOf: root.appendingPathComponent("data/vehicles.ide"), encoding: .utf8)
try OfflineTestContent.installModelDefinitions(root: root)
guard try String(contentsOf: root.appendingPathComponent("data/peds.ide"), encoding: .utf8) == installed,
      try String(contentsOf: root.appendingPathComponent("data/vehicles.ide"), encoding: .utf8) == vehicles else { fatalError("Second installation was not idempotent") }
let result: [String: Any] = ["oldMissingModel8FailureReproduced":true,"actualSourceFixtureHashesVerified":true,"insertedPed8Rows":rows.count,
                           "otherPedRowsUnchanged":true,"secondInstallationIdempotent":true,"physicalGameLaunchConfirmed":false]
try JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted,.sortedKeys]).write(to: URL(fileURLWithPath: CommandLine.arguments[2]))
print("PASS actual cache: old model 8 failure reproduced; one Barvikha ped inserted; other rows unchanged; second install identical")
