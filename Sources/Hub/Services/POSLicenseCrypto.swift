import Foundation
import CryptoKit
import Security
import UIKit
import CoreImage

// MARK: - Models
struct POSActivationQR: Equatable, Identifiable {
    let id = UUID()
    let rawPayload: String
    let machineCode: String
    let lanTargets: [String]
    let hostname: String

    static func parse(_ raw: String) -> POSActivationQR? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        // 1. Standard URI format: posact://v1?m=POS1-...&ip=192.168.1.50:3000&h=DESKTOP-XYZ
        if trimmed.lowercased().hasPrefix("posact://"),
           let comps = URLComponents(string: trimmed) {
            let items = comps.queryItems ?? []
            let rawM = items.first(where: { $0.name == "m" })?.value ?? ""
            let cleanM = extractMachineCode(from: rawM) ?? rawM.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            guard (try? POSLicenseCrypto.decodeMachineCode(cleanM)) != nil else { return nil }
            let ipStr = items.first(where: { $0.name == "ip" })?.value ?? ""
            let ips = ipStr.split(separator: ",").map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            let host = (items.first(where: { $0.name == "h" })?.value ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return POSActivationQR(rawPayload: trimmed, machineCode: cleanM, lanTargets: ips, hostname: host)
        }

        // 2. Fallback: find POS1-XXXXX-XXXXX-XXXXX-XXXXX-XXXXX-XXXXX anywhere in text/JSON
        if let extracted = extractMachineCode(from: trimmed),
           (try? POSLicenseCrypto.decodeMachineCode(extracted)) != nil {
            return POSActivationQR(rawPayload: trimmed, machineCode: extracted, lanTargets: [], hostname: "")
        }

        return nil
    }

    static func extractMachineCode(from text: String) -> String? {
        let upper = text.uppercased()
        let pattern = #"POS1-[A-Z2-9]{5}-[A-Z2-9]{5}-[A-Z2-9]{5}-[A-Z2-9]{5}-[A-Z2-9]{5}-[A-Z2-9]{5}"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: upper, range: NSRange(upper.startIndex..., in: upper)),
              let range = Range(match.range, in: upper) else {
            return nil
        }
        return String(upper[range])
    }
}

struct POSVendorVault: Codable {
    let curve: String?
    let pub_spki_b64: String
    let priv_raw32_b64: String
    let master_key_b64: String
    let tailscale_ip: String?
    let tailscale_url: String?
    let synced_at: String?
}

struct POSLicenseItem: Codable, Identifiable, Equatable {
    var id: String { license_id }
    let license_id: String
    let machine_code: String
    var store_name: String
    var phone: String?
    let issued_at: String?
    var expires_at: String?
    var max_devices: Int?
    var note: String?
    var hostname: String?
    var lan_ips: [String]?
    let license_key: String
    var compact_qr_key: String?
    var signed_offline: Bool?
    var updated_at: String?

    var isExpired: Bool {
        guard let exp = expires_at?.trimmingCharacters(in: .whitespacesAndNewlines), !exp.isEmpty else {
            return false
        }
        let isoStr = exp.count == 10 ? "\(exp)T23:59:59Z" : exp
        let fmt = ISO8601DateFormatter()
        fmt.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = fmt.date(from: isoStr) {
            return Date() > d
        }
        let fmt2 = ISO8601DateFormatter()
        fmt2.formatOptions = [.withInternetDateTime]
        if let d2 = fmt2.date(from: isoStr) {
            return Date() > d2
        }
        return false
    }

    var expiryDisplay: String {
        let exp = (expires_at ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return exp.isEmpty ? "Vĩnh viễn" : exp
    }
}

struct POSLicenseStats: Codable {
    let total: Int
    let active: Int
    let expired: Int
}

struct POSLicenseListResponse: Codable {
    let ok: Bool?
    let error: String?
    let items: [POSLicenseItem]?
    let stats: POSLicenseStats?
}

struct POSLicenseIssueResponse: Codable {
    let ok: Bool?
    let error: String?
    let item: POSLicenseItem?
}

struct POSLicenseVaultResponse: Codable {
    let ok: Bool?
    let error: String?
    let vault: POSVendorVault?
}

// MARK: - Crypto + Keychain + QR Tools
enum POSLicenseError: LocalizedError {
    case invalidMachineCode(String)
    case vaultUnavailable
    case cryptoFailure(String)

    var errorDescription: String? {
        switch self {
        case .invalidMachineCode(let msg): return msg
        case .vaultUnavailable: return "Chưa đồng bộ khóa ký từ Home Server! Hãy kết nối Tailscale/LAN 1 lần để nạp khóa vào iPhone Keychain."
        case .cryptoFailure(let msg): return msg
        }
    }
}

enum POSLicenseCrypto {
    static let b32Alphabet = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")
    private static let keychainService = "site.namhung.nexus.posvault"
    private static let keychainAccount = "vendor_v1"

    static func toBase64Url(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    static func fromBase64Url(_ str: String) -> Data? {
        var b64 = str
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let rem = b64.count % 4
        if rem > 0 {
            b64 += String(repeating: "=", count: 4 - rem)
        }
        return Data(base64Encoded: b64)
    }

    static func computeMachineChecksum(_ fp128: Data) -> [UInt8] {
        var hasher = SHA256()
        hasher.update(data: Data("POS1-HW|".utf8))
        hasher.update(data: fp128)
        let digest = Array(hasher.finalize())
        return [digest[0], digest[1]]
    }

    static func encodeMachineCode(_ fp128: Data) throws -> String {
        guard fp128.count == 16 else {
            throw POSLicenseError.invalidMachineCode("Fingerprint phải đúng 16 bytes")
        }
        let chk = computeMachineChecksum(fp128)
        var raw18 = [UInt8](repeating: 0, count: 18)
        for i in 0..<16 { raw18[i] = fp128[i] }
        raw18[16] = chk[0]
        raw18[17] = chk[1]

        var chars: [Character] = []
        chars.reserveCapacity(30)
        for i in 0..<30 {
            var val = 0
            for b in 0..<5 {
                let bitIdx = i * 5 + b
                let byteIdx = bitIdx >> 3
                let bitInByte = 7 - (bitIdx & 7)
                let bit = byteIdx < 18 ? Int((raw18[byteIdx] >> bitInByte) & 1) : 0
                val = (val << 1) | bit
            }
            chars.append(b32Alphabet[val])
        }
        var grouped: [String] = []
        for idx in stride(from: 0, to: 30, by: 5) {
            grouped.append(String(chars[idx..<(idx + 5)]))
        }
        return "POS1-" + grouped.joined(separator: "-")
    }

    static func decodeMachineCode(_ machineCode: String) throws -> Data {
        let s = machineCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard s.hasPrefix("POS1-") else {
            throw POSLicenseError.invalidMachineCode("Mã máy phải bắt đầu bằng POS1-")
        }
        let clean = s.dropFirst(5)
            .replacingOccurrences(of: "-", with: "")
            .replacingOccurrences(of: " ", with: "")
        guard clean.count == 30 else {
            throw POSLicenseError.invalidMachineCode("Độ dài Mã máy không hợp lệ (cần 30 ký tự Base32)")
        }
        let cleanChars = Array(clean)
        var raw19 = [UInt8](repeating: 0, count: 19)
        for i in 0..<30 {
            guard let idx = b32Alphabet.firstIndex(of: cleanChars[i]) else {
                throw POSLicenseError.invalidMachineCode("Ký tự Mã máy không hợp lệ: \(cleanChars[i])")
            }
            for b in 0..<5 {
                let bit = (idx >> (4 - b)) & 1
                let bitIdx = i * 5 + b
                let byteIdx = bitIdx >> 3
                let bitInByte = 7 - (bitIdx & 7)
                if bit != 0 {
                    raw19[byteIdx] |= UInt8(1 << bitInByte)
                }
            }
        }
        if (raw19[18] & 0xFC) != 0 {
            throw POSLicenseError.invalidMachineCode("Bit đệm Mã máy không hợp lệ")
        }
        let fp128 = Data(raw19[0..<16])
        let expectedChk = computeMachineChecksum(fp128)
        guard raw19[16] == expectedChk[0] && raw19[17] == expectedChk[1] else {
            throw POSLicenseError.invalidMachineCode("Mã máy sai checksum — vui lòng kiểm tra lại")
        }
        return fp128
    }

    static func saveVaultToKeychain(_ vault: POSVendorVault) throws {
        let data = try JSONEncoder().encode(vault)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: keychainAccount
        ]
        SecItemDelete(query as CFDictionary)
        var addQuery = query
        addQuery[kSecValueData as String] = data
        addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let status = SecItemAdd(addQuery as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw POSLicenseError.cryptoFailure("Lỗi lưu Keychain (OSStatus \(status))")
        }
    }

    static func loadVaultFromKeychain() -> POSVendorVault? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: keychainAccount,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else {
            return nil
        }
        return try? JSONDecoder().decode(POSVendorVault.self, from: data)
    }

    static func issueLicenseKeyOffline(
        vault: POSVendorVault,
        machineCode: String,
        storeName: String,
        expiresAt: String = "",
        maxDevices: Int = 0,
        note: String = ""
    ) throws -> (licenseId: String, issuedAt: String, canonicalMachine: String, licenseKey: String, compactQRKey: String) {
        let fp128 = try decodeMachineCode(machineCode)
        let canonicalMachine = try encodeMachineCode(fp128)

        guard let raw32Data = Data(base64Encoded: vault.priv_raw32_b64), raw32Data.count == 32 else {
            throw POSLicenseError.cryptoFailure("Khóa riêng P-256 trong Keychain không hợp lệ")
        }
        guard let masterKey = Data(base64Encoded: vault.master_key_b64), masterKey.count == 32 else {
            throw POSLicenseError.cryptoFailure("Master Key giải mã trong Keychain không hợp lệ")
        }

        let privKey = try P256.Signing.PrivateKey(rawRepresentation: raw32Data)
        let now = Date()
        let isoFmt = ISO8601DateFormatter()
        isoFmt.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let issuedAt = isoFmt.string(from: now)

        let dateFmt = DateFormatter()
        dateFmt.calendar = Calendar(identifier: .gregorian)
        dateFmt.timeZone = TimeZone(secondsFromGMT: 0)
        dateFmt.dateFormat = "yyyyMMdd"
        let randBytes = (0..<3).map { _ in UInt8.random(in: 0...255) }
        let randHex = randBytes.map { String(format: "%02X", $0) }.joined()
        let licenseId = "LIC-\(dateFmt.string(from: now))-\(randHex)"

        var wrapHasher = SHA256()
        wrapHasher.update(data: Data("POS-WRAP-V1|".utf8))
        wrapHasher.update(data: fp128)
        wrapHasher.update(data: Data("|\(licenseId)".utf8))
        let mask = Array(wrapHasher.finalize())
        let wrappedBytes = zip([UInt8](masterKey), mask).map { $0 ^ $1 }
        let wrappedB64 = Data(wrappedBytes).base64EncodedString()

        let machineSha256Hex = SHA256.hash(data: fp128).map { String(format: "%02x", $0) }.joined()
        let certDict: [String: Any] = [
            "v": 1,
            "license_id": licenseId,
            "machine_sha256": String(machineSha256Hex.prefix(24)),
            "store_name": storeName.trimmingCharacters(in: .whitespacesAndNewlines),
            "issued_at": issuedAt,
            "expires_at": expiresAt.trimmingCharacters(in: .whitespacesAndNewlines),
            "max_devices": max(0, maxDevices)
        ]
        let certJsonData = try JSONSerialization.data(withJSONObject: certDict, options: [.sortedKeys, .withoutEscapingSlashes])
        let certB64Url = toBase64Url(certJsonData)
        let certSigDer = try privKey.signature(for: Data("POSCERT1.\(certB64Url)".utf8)).derRepresentation
        let licenseCert = "POSCERT1.\(certB64Url).\(toBase64Url(certSigDer))"

        let cleanStore = storeName.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanExp = expiresAt.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanNote = note.trimmingCharacters(in: .whitespacesAndNewlines)

        let payloadDict: [String: Any] = [
            "v": 1,
            "license_id": licenseId,
            "machine_code": canonicalMachine,
            "store_name": cleanStore.isEmpty ? "Cửa hàng POS" : cleanStore,
            "issued_at": issuedAt,
            "expires_at": cleanExp,
            "max_devices": max(0, maxDevices),
            "note": cleanNote,
            "wrapped_key_b64": wrappedB64,
            "license_cert": licenseCert
        ]
        let payloadJsonData = try JSONSerialization.data(withJSONObject: payloadDict, options: [.sortedKeys, .withoutEscapingSlashes])
        guard let payloadStr = String(data: payloadJsonData, encoding: .utf8),
              let certRange = payloadStr.range(of: licenseCert) else {
            throw POSLicenseError.cryptoFailure("Không thể đóng gói payload bản quyền")
        }
        let payloadB64Url = toBase64Url(payloadJsonData)
        let sigDer = try privKey.signature(for: Data("POSKEY1.\(payloadB64Url)".utf8)).derRepresentation
        let licenseKey = "POSKEY1.\(payloadB64Url).\(toBase64Url(sigDer))"

        // Compact binary QR payload PK1.<deflate_b64url> matching Node & Go bit-for-bit
        var templatedStr = payloadStr
        templatedStr.replaceSubrange(certRange, with: "__POSCERT1__")
        guard let templatedData = templatedStr.data(using: .utf8),
              sigDer.count < 255, certSigDer.count < 255 else {
            throw POSLicenseError.cryptoFailure("Không thể nén dữ liệu QR bản quyền")
        }
        var rawCompact = Data()
        rawCompact.append(UInt8(sigDer.count))
        rawCompact.append(sigDer)
        rawCompact.append(UInt8(certSigDer.count))
        rawCompact.append(certSigDer)
        rawCompact.append(templatedData)
        rawCompact.append(0x00)
        rawCompact.append(certJsonData)

        let compressed = try (rawCompact as NSData).compressed(using: .zlib) as Data
        let compactQRKey = "PK1." + toBase64Url(compressed)

        return (licenseId, issuedAt, canonicalMachine, licenseKey, compactQRKey)
    }

    // MARK: - Image QR Detection & Generation
    static func detectQRStrings(in image: UIImage) -> [String] {
        guard let ciImg = CIImage(image: image) ?? image.cgImage.map({ CIImage(cgImage: $0) }) else {
            return []
        }
        let detector = CIDetector(
            ofType: CIDetectorTypeQRCode,
            context: nil,
            options: [CIDetectorAccuracy: CIDetectorAccuracyHigh]
        )
        let features = detector?.features(in: ciImg) ?? []
        return features.compactMap { ($0 as? CIQRCodeFeature)?.messageString }
    }

    static func generateQRImage(from text: String, targetSize: CGFloat = 620) -> UIImage? {
        guard let data = text.data(using: .utf8),
              let filter = CIFilter(name: "CIQRCodeGenerator") else {
            return nil
        }
        filter.setValue(data, forKey: "inputMessage")
        filter.setValue("L", forKey: "inputCorrectionLevel")
        guard let outputImage = filter.outputImage else { return nil }
        let extent = outputImage.extent.integral
        let scaleX = targetSize / max(extent.width, 1)
        let scaleY = targetSize / max(extent.height, 1)
        let scale = max(1, min(scaleX, scaleY))
        let transformed = outputImage.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let context = CIContext()
        guard let cgImg = context.createCGImage(transformed, from: transformed.extent) else {
            return nil
        }
        return UIImage(cgImage: cgImg)
    }

    static func renderShareableLicenseCard(
        storeName: String,
        machineCode: String,
        expiresLabel: String,
        compactQRKey: String
    ) -> UIImage? {
        guard let qrImg = generateQRImage(from: compactQRKey, targetSize: 560) else { return nil }
        let width: CGFloat = 720
        let height: CGFloat = 880
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: width, height: height))
        return renderer.image { ctx in
            let gc = ctx.cgContext
            UIColor.white.setFill()
            gc.fill(CGRect(x: 0, y: 0, width: width, height: height))

            let headerRect = CGRect(x: 0, y: 0, width: width, height: 112)
            UIColor(red: 0.0, green: 0.184, blue: 0.529, alpha: 1.0).setFill()
            gc.fill(headerRect)

            let titleAttr: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 28, weight: .black),
                .foregroundColor: UIColor.white
            ]
            NSString(string: "MA QR KICH HOAT BAN QUYEN POS").draw(
                in: CGRect(x: 30, y: 24, width: width - 60, height: 36),
                withAttributes: titleAttr
            )

            let subAttr: [NSAttributedString.Key: Any] = [
                .font: UIFont.monospacedSystemFont(ofSize: 18, weight: .bold),
                .foregroundColor: UIColor(red: 0.99, green: 0.93, blue: 0.1, alpha: 1.0)
            ]
            NSString(string: "\(storeName) • Han: \(expiresLabel)").draw(
                in: CGRect(x: 30, y: 66, width: width - 60, height: 28),
                withAttributes: subAttr
            )

            qrImg.draw(in: CGRect(x: (width - 520) / 2, y: 140, width: 520, height: 520))

            let pStyle = NSMutableParagraphStyle()
            pStyle.alignment = .center
            let codeAttr: [NSAttributedString.Key: Any] = [
                .font: UIFont.monospacedSystemFont(ofSize: 16, weight: .bold),
                .foregroundColor: UIColor(red: 0.06, green: 0.09, blue: 0.16, alpha: 1.0),
                .paragraphStyle: pStyle
            ]
            NSString(string: "Ma may: \(machineCode)").draw(
                in: CGRect(x: 30, y: 690, width: width - 60, height: 30),
                withAttributes: codeAttr
            )

            let guideAttr: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 20, weight: .semibold),
                .foregroundColor: UIColor(red: 0.2, green: 0.25, blue: 0.33, alpha: 1.0),
                .paragraphStyle: pStyle
            ]
            NSString(string: "Chon anh nay trong man hinh kich hoat POS (hoac dua truoc Webcam)\nde mo khoa phan mem tu dong khong can go tay.").draw(
                in: CGRect(x: 36, y: 735, width: width - 72, height: 95),
                withAttributes: guideAttr
            )
        }
    }
}
