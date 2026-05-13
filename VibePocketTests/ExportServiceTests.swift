//  ExportServiceTests.swift
//  Vibe Pocket — Licensed under the MIT License.

import Testing
import Foundation
@testable import VibePocket

@Suite("ExportService")
struct ExportServiceTests {

    @Test("Encoded envelope decodes back to the same data")
    func roundTrip() throws {
        let svc = ExportService()
        let salt = Data((0..<16).map { _ in UInt8.random(in: 0...255) })

        let profile = Profile(name: "Personal", sfSymbol: "person.crop.circle.fill", colorHex: "#339AF0")
        let p = Project(name: "Alpha", sfSymbol: "star.fill", colorHex: "#FF0000", sortOrder: 0, profile: profile)
        let k = APIKey(
            name: "Stripe",
            encryptedValue: Data([1, 2, 3, 4]),
            nonce: Data((0..<12).map { _ in UInt8.random(in: 0...255) }),
            tag: Data((0..<16).map { _ in UInt8.random(in: 0...255) }),
            environment: .custom,
            provider: "Stripe",
            accountEmail: "billing@example.com",
            customEnvironmentLabel: "edge",
            keyDescription: "Payments",
            serviceURL: "https://stripe.com",
            sortOrder: 0,
            project: p
        )
        p.keys = [k]

        let data = try svc.encode(projects: [p], salt: salt)
        let envelope = try svc.decode(data)

        #expect(envelope.version == ExportEnvelope.currentVersion)
        #expect(envelope.algorithm == "AES-256-GCM")
        #expect(envelope.kdf == "PBKDF2-SHA256")
        #expect(envelope.kdfIterations == 100_000)
        #expect(envelope.salt == salt)
        #expect(envelope.projects.count == 1)
        #expect(envelope.projects[0].keys.count == 1)
        #expect(envelope.projects[0].keys[0].environment == "custom")
        #expect(envelope.projects[0].keys[0].customEnvironmentLabel == "edge")
        #expect(envelope.projects[0].keys[0].encryptedValue == Data([1, 2, 3, 4]))
        #expect(envelope.projects[0].keys[0].provider == "Stripe")
        #expect(envelope.projects[0].keys[0].accountEmail == "billing@example.com")
        #expect(envelope.projects[0].profile?.name == "Personal")
        #expect(envelope.projects[0].profile?.id == profile.id)
    }

    @Test("APIKey.environmentDisplayLabel honors customEnvironmentLabel")
    func environmentDisplayLabel() {
        let withCustom = APIKey(
            name: "K",
            encryptedValue: Data(),
            nonce: Data(),
            tag: Data(),
            environment: .custom,
            customEnvironmentLabel: "preview"
        )
        #expect(withCustom.environmentDisplayLabel == "preview")

        let withCustomButEmpty = APIKey(
            name: "K",
            encryptedValue: Data(),
            nonce: Data(),
            tag: Data(),
            environment: .custom,
            customEnvironmentLabel: "  "
        )
        #expect(withCustomButEmpty.environmentDisplayLabel == "custom")  // falls back

        let withProd = APIKey(
            name: "K",
            encryptedValue: Data(),
            nonce: Data(),
            tag: Data(),
            environment: .prod,
            customEnvironmentLabel: "ignored"
        )
        // Built-in environments ignore the custom label.
        #expect(withProd.environmentDisplayLabel == "prod")
    }

    @Test("Older envelopes without provider/email decode cleanly (nil fields)")
    func backwardCompatibleDecode() throws {
        // Simulate a .vp file produced by an older app version that didn't
        // know about provider / accountEmail. Codable should leave those
        // optionals nil rather than fail.
        let json = """
        {
          "version": "1.0",
          "app": "Vibe Pocket",
          "exported_at": "2026-01-01T00:00:00Z",
          "encrypted": true,
          "algorithm": "AES-256-GCM",
          "kdf": "PBKDF2-SHA256",
          "kdf_iterations": 100000,
          "salt": "AAAA",
          "projects": [{
            "id": "AAAAAAAA-AAAA-AAAA-AAAA-AAAAAAAAAAAA",
            "name": "Old",
            "sfSymbol": "folder.fill",
            "colorHex": "#000000",
            "sortOrder": 0,
            "createdAt": "2026-01-01T00:00:00Z",
            "updatedAt": "2026-01-01T00:00:00Z",
            "keys": [{
              "id": "BBBBBBBB-BBBB-BBBB-BBBB-BBBBBBBBBBBB",
              "name": "Legacy",
              "encryptedValue": "AAAA",
              "nonce": "AAAAAAAA",
              "tag": "AAAA",
              "environment": "dev",
              "sortOrder": 0,
              "createdAt": "2026-01-01T00:00:00Z",
              "updatedAt": "2026-01-01T00:00:00Z"
            }]
          }]
        }
        """
        let svc = ExportService()
        let envelope = try svc.decode(Data(json.utf8))
        #expect(envelope.projects[0].keys[0].provider == nil)
        #expect(envelope.projects[0].keys[0].accountEmail == nil)
    }

    @Test("Garbage data fails to decode")
    func corruptData() {
        let svc = ExportService()
        #expect(throws: ExportError.self) {
            _ = try svc.decode(Data("not really json".utf8))
        }
    }
}
