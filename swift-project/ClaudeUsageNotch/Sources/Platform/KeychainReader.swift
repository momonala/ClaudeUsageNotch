import Foundation

/// Reads generic-password Keychain items through `/usr/bin/security`.
///
/// Calling `SecItemCopyMatching` in-process prompts for the login password: the items
/// allow Apple's tools, and a self-signed build is only remembered until its next rebuild.
enum KeychainReader {
    static func read(service: String, account: String? = nil) -> Data? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/security")
        process.arguments = ["find-generic-password", "-s", service]
            + (account.map { ["-a", $0] } ?? [])
            + ["-w"]
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return nil }

        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { return nil }
        return Data(String(decoding: data, as: UTF8.self).trimmingCharacters(in: .newlines).utf8)
    }
}
