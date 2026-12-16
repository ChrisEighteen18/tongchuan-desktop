import Foundation
import CryptoKit
import CommonCrypto
import Darwin

/// Device-local identity. Only the password-wrapped random data key is persisted.
/// RecordStore owns the files under directory, never the account header.
struct LocalVault: Sendable {
    let account: String
    let directory: URL
    private let key: SymmetricKey

    private enum Issue: LocalizedError {
        case account, password, duplicate, missing, locked, damaged, storage, encryption, decryption
        var errorDescription: String? {
            switch self {
            case .account: return "请输入有效邮箱或 11 位中国大陆手机号。"
            case .password: return "密码至少需要 8 个字符，不能全是空格。"
            case .duplicate: return "此账号已在本机注册，请直接登录。"
            case .missing: return "本机未找到此账号，请先注册本地账号。"
            case .locked: return "密码错误或本地账号文件已损坏。"
            case .damaged: return "无法读取本地账号，请检查账号文件或备份。"
            case .storage: return "无法保存本地账号，请检查可用空间和文件夹权限。"
            case .encryption: return "加密失败，数据未保存。"
            case .decryption: return "无法解密，此记录已损坏或属于其他账号。"
            }
        }
    }

    private struct Header: Codable {
        let version: Int
        let rounds: UInt32
        let salt: Data
        let wrappedKey: Data
    }

    private static let rounds: UInt32 = 600_000
    private static let headerName = "vault.json"
    private static let permissions: [FileAttributeKey: Any] = [.posixPermissions: 0o700]

    private struct Identity {
        let name: String
        let folder: URL

        init(_ raw: String, root: URL?) throws {
            let input = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if input.contains("@") {
                let parts = input.split(separator: "@", omittingEmptySubsequences: false)
                let pattern = #"^[a-z0-9.!#$%&'*+/=?^_{`|}~-]+@[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?(?:\.[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?)+$"#
                guard input.utf8.count <= 254, parts.count == 2, parts[0].count <= 64,
                      !parts[0].hasPrefix("."), !parts[0].hasSuffix("."), !input.contains(".."),
                      input.range(of: pattern, options: .regularExpression) != nil else { throw Issue.account }
                name = input
            } else {
                let number = input.hasPrefix("+86") ? String(input.dropFirst(3)).trimmingCharacters(in: .whitespaces) : input
                guard number.range(of: #"^1[3-9][0-9]{9}$"#, options: .regularExpression) != nil else { throw Issue.account }
                name = number
            }
            let base: URL
            if let root { base = root }
            else {
                guard let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                else { throw Issue.storage }
                base = support.appendingPathComponent("InnAIO Live/Accounts", isDirectory: true)
            }
            let digest = SHA256.hash(data: Data(name.utf8)).map { String(format: "%02x", $0) }.joined()
            folder = base.appendingPathComponent(digest, isDirectory: true)
        }

        // Bind the wrapper to this account even if somebody moves a header.
        var context: Data { Data("InnAIO/account/v1/\(name)".utf8) }
    }

    private init(_ id: Identity, key: SymmetricKey) {
        self.account = id.name
        self.directory = id.folder.appendingPathComponent("Records", isDirectory: true)
        self.key = key
    }

    static func register(account: String, password: String, root: URL? = nil) throws -> LocalVault {
        let id = try Identity(account, root: root)
        let fm = FileManager.default
        guard !fm.fileExists(atPath: id.folder.path) else { throw Issue.duplicate }
        let salt = SymmetricKey(size: .bits128).withUnsafeBytes { Data($0) }
        let wrapping = try derive(password, salt: salt)
        let dataKey = SymmetricKey(size: .bits256)
        var raw = dataKey.withUnsafeBytes { Data($0) }
        defer { raw.resetBytes(in: 0..<raw.count) }
        guard let wrapped = try? AES.GCM.seal(raw, using: wrapping, authenticating: id.context).combined
        else { throw Issue.encryption }
        let header = Header(version: 1, rounds: rounds, salt: salt, wrappedKey: wrapped)

        // Publish a complete account in a single exclusive rename. A crash cannot
        // create a visible half-account, nor can concurrent registrations replace it.
        let base = id.folder.deletingLastPathComponent()
        let stage = base.appendingPathComponent(".new-" + UUID().uuidString, isDirectory: true)
        do {
            try fm.createDirectory(at: base, withIntermediateDirectories: true, attributes: permissions)
            try fm.createDirectory(at: stage, withIntermediateDirectories: false, attributes: permissions)
            defer { try? fm.removeItem(at: stage) }
            try fm.createDirectory(at: stage.appendingPathComponent("Records", isDirectory: true),
                                   withIntermediateDirectories: false, attributes: permissions)
            let path = stage.appendingPathComponent(headerName)
            try JSONEncoder().encode(header).write(to: path, options: .withoutOverwriting)
            try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: path.path)
            guard renamex_np(stage.path, id.folder.path, UInt32(RENAME_EXCL)) == 0 else {
                throw errno == EEXIST ? Issue.duplicate : Issue.storage
            }
        } catch let issue as Issue { throw issue }
        catch { throw Issue.storage }
        return LocalVault(id, key: dataKey)
    }

    static func login(account: String, password: String, root: URL? = nil) throws -> LocalVault {
        let id = try Identity(account, root: root)
        let fm = FileManager.default
        guard fm.fileExists(atPath: id.folder.path) else { throw Issue.missing }
        let file = id.folder.appendingPathComponent(headerName)
        guard let attrs = try? fm.attributesOfItem(atPath: file.path),
              attrs[.type] as? FileAttributeType == .typeRegular,
              let size = attrs[.size] as? NSNumber, size.intValue <= 4096,
              let bytes = try? Data(contentsOf: file),
              let header = try? JSONDecoder().decode(Header.self, from: bytes),
              header.version == 1, header.rounds == rounds, header.salt.count == 16,
              header.wrappedKey.count == 12 + 32 + 16,
              let box = try? AES.GCM.SealedBox(combined: header.wrappedKey) else { throw Issue.damaged }
        let wrapping = try derive(password, salt: header.salt)
        guard var raw = try? AES.GCM.open(box, using: wrapping, authenticating: id.context)
        else { throw Issue.locked }
        defer { raw.resetBytes(in: 0..<raw.count) }
        return LocalVault(id, key: SymmetricKey(data: raw))
    }

    private static func derive(_ password: String, salt: Data) throws -> SymmetricKey {
        guard password.count >= 8, !password.allSatisfy({ $0.isWhitespace }) else { throw Issue.password }
        // Use the explicit byte count. Unicode and embedded NULs are significant.
        var bytes = Array(password.precomposedStringWithCanonicalMapping.utf8)
        var output = [UInt8](repeating: 0, count: 32)
        defer {
            bytes.withUnsafeMutableBytes { _ = memset_s($0.baseAddress, $0.count, 0, $0.count) }
            output.withUnsafeMutableBytes { _ = memset_s($0.baseAddress, $0.count, 0, $0.count) }
        }
        let result = bytes.withUnsafeBytes { pass in
            salt.withUnsafeBytes { saltBytes in
                output.withUnsafeMutableBufferPointer { key in
                    CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2),
                        pass.bindMemory(to: Int8.self).baseAddress, pass.count,
                        saltBytes.bindMemory(to: UInt8.self).baseAddress, saltBytes.count,
                        CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), rounds, key.baseAddress, key.count)
                }
            }
        }
        guard result == kCCSuccess else { throw Issue.encryption }
        return SymmetricKey(data: output)
    }

    private var context: Data { Data("InnAIO/record/v1/\(account)".utf8) }

    func seal(_ plain: Data) throws -> Data {
        guard let combined = try? AES.GCM.seal(plain, using: key, authenticating: context).combined
        else { throw Issue.encryption }
        return combined
    }

    func open(_ cipher: Data) throws -> Data {
        guard let box = try? AES.GCM.SealedBox(combined: cipher),
              let plain = try? AES.GCM.open(box, using: key, authenticating: context)
        else { throw Issue.decryption }
        return plain
    }
}
