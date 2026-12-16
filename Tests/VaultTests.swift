#if VAULT_TESTS
import Foundation

@main
enum VaultTests {
    struct Failure: Error, CustomStringConvertible {
        let description: String
        init(_ description: String) { self.description = description }
    }

    static func check(_ condition: Bool, _ reason: String) throws {
        if !condition { throw Failure(reason) }
    }

    static func rejects<T>(_ reason: String, _ call: () throws -> T) throws {
        do { _ = try call() }
        catch {
            guard let error = error as? LocalizedError, let message = error.errorDescription,
                  !message.isEmpty else { throw Failure("Missing localized error: " + reason) }
            return
        }
        throw Failure("Accepted: " + reason)
    }

    static func main() async throws {
        let fm = FileManager.default
        let root = URL(fileURLWithPath: "/tmp/innvault-test-" + UUID().uuidString, isDirectory: true)
        defer { try? fm.removeItem(at: root) }
        let password = "中文音诺 Pāss\u{0}尾"
        let email = "user+demo@example.com"

        for bad in ["", "+8612345678901", "12345678901", "1abc8888666", "user@example", "@a.cn",
                    "u@@demo.com", ".user@example.com", "u@a..cn", "x@-a.cn", "x @a.cn"] {
            try rejects("invalid account") { try LocalVault.register(account: bad, password: password, root: root) }
        }
        for bad in ["x", "1234567", "        "] {
            try rejects("weak password") { try LocalVault.register(account: email, password: bad, root: root) }
        }
        try rejects("missing local login") { try LocalVault.login(account: email, password: password, root: root) }
        try check(!fm.fileExists(atPath: root.path), "Invalid inputs created data")
        let a = try LocalVault.register(account: "  User+Demo@EXAMPLE.COM  ", password: password, root: root)
        try check(a.account == email, "Email normalization")
        try rejects("duplicate") { try LocalVault.register(account: email, password: "password-2", root: root) }
        try rejects("wrong password after NUL") {
            try LocalVault.login(account: email, password: "中文音诺 Pāss\u{0}另", root: root)
        }
        let a2 = try LocalVault.login(account: email, password: password, root: root)
        let text = Data("同传记录：这是一条机密内容，必须加密。".utf8)
        let cipher = try a.seal(text)
        try check(try a2.open(cipher) == text, "Login could not recover records")
        try check(try a.seal(text) != cipher, "Repeated nonce")
        try check(cipher.range(of: text) == nil, "Record stored in plaintext")
        let empty = try a.seal(Data())
        try check(try a2.open(empty).isEmpty, "Empty data roundtrip")
        for index in [0, 12, cipher.count - 1] {
            var altered = cipher
            altered[index] ^= 1
            try rejects("tampered ciphertext") { try a2.open(altered) }
        }
        try rejects("truncated ciphertext") { try a.open(cipher.prefix(9)) }

        let b = try LocalVault.register(account: "+86 13800138000", password: password, root: root)
        let b2 = try LocalVault.login(account: "13800138000", password: password, root: root)
        try check(b.account == "13800138000" && b2.directory == b.directory, "Phone normalization")
        try check(b.directory != a.directory, "Shared folders")
        try rejects("cross-account reuse") { try b2.open(cipher) }
        let ah = a.directory.deletingLastPathComponent().appendingPathComponent("vault.json")
        let bh = b.directory.deletingLastPathComponent().appendingPathComponent("vault.json")
        let aData = try Data(contentsOf: ah)
        let bData = try Data(contentsOf: bh)
        try check(aData.range(of: Data(password.utf8)) == nil && aData.range(of: Data(email.utf8)) == nil,
                  "Credential persisted in account header")
        let aJSON = try JSONSerialization.jsonObject(with: aData) as? [String: Any]
        let bJSON = try JSONSerialization.jsonObject(with: bData) as? [String: Any]
        try check((aJSON?["salt"] as? String) != (bJSON?["salt"] as? String), "Repeated salt")
        for (url, mode) in [(a.directory, 0o700), (a.directory.deletingLastPathComponent(), 0o700), (ah, 0o600)] {
            let attrs = try fm.attributesOfItem(atPath: url.path)
            try check(attrs[.posixPermissions] as? Int == mode, "Unexpected permissions")
        }
        try bData.write(to: ah)
        try rejects("cross-account header substitution") {
            try LocalVault.login(account: email, password: password, root: root)
        }
        try Data("{}".utf8).write(to: ah)
        try rejects("damaged header") { try LocalVault.login(account: email, password: password, root: root) }
        try rejects("overwrite damaged account") { try LocalVault.register(account: email, password: password, root: root) }
        let race = "race@example.com"
        let first = Task.detached { try? LocalVault.register(account: race, password: "concurrent1", root: root) }
        let second = Task.detached { try? LocalVault.register(account: race, password: "concurrent2", root: root) }
        let candidates = await [first.value, second.value]
        try check(candidates.compactMap { $0 }.count == 1, "Registration was not exclusive")
        let winningPassword = candidates[0] != nil ? "concurrent1" : "concurrent2"
        _ = try LocalVault.login(account: race, password: winningPassword, root: root)
        try check(try fm.contentsOfDirectory(atPath: root.path).count == 3, "Uncommitted folder left behind")
        print("PASS LocalVault: registration, password, phone, isolation, tampering, permissions, concurrent creation")
    }
}
#endif
