import CryptoKit
import Foundation
import Security

/// Evdeki Orion ile konuşur. Yapay zeka telefonda değil, bilgisayarda çalışır.
struct OrionHatasi: LocalizedError {
    let yazi: String
    var girisGerekli = false
    var ulasilamadi = false
    var errorDescription: String? { yazi }
}

typealias Sozluk = [String: Any]

final class Baglanti {
    /// Bu adres hiç değişmez; Orion'un o anki linkini söyler.
    private let linkAdresi = "https://kadogamer6767-eng.github.io/orion/ai/link.json"
    private(set) var kok: URL?
    private(set) var jeton: String?
    /// Karşıdaki bilgisayar anahtarı tanıdığını kanıtladı mı? Kanıtlamadan anahtar hiçbir yere gönderilmez.
    private var onayli = false
    private let oturum: URLSession

    init() {
        let ayar = URLSessionConfiguration.ephemeral
        ayar.timeoutIntervalForRequest = 180
        ayar.timeoutIntervalForResource = 3600
        ayar.requestCachePolicy = .reloadIgnoringLocalCacheData
        ayar.httpCookieStorage = nil
        ayar.httpShouldSetCookies = false
        oturum = URLSession(configuration: ayar)
        jeton = Kasa.oku()
    }

    // MARK: Orion'u bulma

    func bul() async throws {
        let kapali = OrionHatasi(yazi: "Evdeki bilgisayar kapalı, uykuda veya Orion yeni açıldı. Yeni açıldıysa 1-2 dakika sonra tekrar dene.", ulasilamadi: true)
        guard let u = URL(string: linkAdresi + "?t=\(Int(Date().timeIntervalSince1970))") else { throw kapali }
        var r = URLRequest(url: u)
        r.timeoutInterval = 15
        let veri: Data
        do {
            veri = try await oturum.data(for: r).0
        } catch {
            throw OrionHatasi(yazi: "İnternet yok gibi görünüyor. Bağlantını kontrol edip tekrar dene.", ulasilamadi: true)
        }
        guard let j = try? JSONSerialization.jsonObject(with: veri) as? Sozluk,
              let link = j["link"] as? String, let adres = URL(string: link),
              adres.scheme == "https", let konak = adres.host, konak.hasSuffix(".trycloudflare.com") else { throw kapali }
        var d = URLRequest(url: adres.appendingPathComponent("orion.png"))
        d.timeoutInterval = 12
        guard let cevap = try? await oturum.data(for: d).1 as? HTTPURLResponse, cevap.statusCode == 200 else { throw kapali }
        if kok != adres { onayli = false }
        kok = adres
    }

    /// Kayıtlı anahtarı göndermeden önce, karşıdaki bilgisayar o anahtarı zaten tanıdığını kanıtlar.
    func anahtarTaniniyor() async throws -> Bool {
        guard let j = jeton else { return false }
        let ozet = SHA256.hash(data: Data(j.utf8)).onaltilik
        let no = (0..<16).map { _ in String(format: "%02x", UInt8.random(in: 0...255)) }.joined()
        let beklenen = HMAC<SHA256>.authenticationCode(for: Data(no.utf8), using: SymmetricKey(data: Data(ozet.utf8))).onaltilik
        let c = try await iste("/api/kanit", ["iz": String(ozet.prefix(16)), "no": no], anahtarla: false)
        onayli = c["kanit"] as? String == beklenen
        return onayli
    }

    // MARK: istekler

    private func hazirla(_ yol: String, _ govde: Sozluk?, yontem: String?, anahtarla: Bool) throws -> URLRequest {
        guard let kok, let u = URL(string: yol, relativeTo: kok) else {
            throw OrionHatasi(yazi: "Orion'a bağlı değil.", ulasilamadi: true)
        }
        var r = URLRequest(url: u)
        r.httpMethod = yontem ?? (govde == nil ? "GET" : "POST")
        r.setValue("1", forHTTPHeaderField: "X-Orion-Kasa")
        if anahtarla {
            guard onayli, let jeton else { throw OrionHatasi(yazi: "Orion'a yeniden bağlanılıyor.", ulasilamadi: true) }
            r.setValue(jeton, forHTTPHeaderField: "X-Orion-Jeton")
        }
        if let govde {
            r.httpBody = try JSONSerialization.data(withJSONObject: govde)
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        return r
    }

    private func kontrol(_ cevap: URLResponse, _ j: Sozluk?) throws {
        let kod = (cevap as? HTTPURLResponse)?.statusCode ?? 0
        if (200..<300).contains(kod) { return }
        if kod == 401 { throw OrionHatasi(yazi: "Yeniden giriş yapman gerekiyor.", girisGerekli: true) }
        if let yazi = j?["hata"] as? String { throw OrionHatasi(yazi: yazi) }
        if kod >= 500 { throw OrionHatasi(yazi: "Evdeki Orion'a ulaşılamadı.", ulasilamadi: true) }
        throw OrionHatasi(yazi: "Bir sorun oldu (\(kod)).")
    }

    private func ham(_ r: URLRequest) async throws -> Data {
        do {
            let (veri, cevap) = try await oturum.data(for: r)
            try kontrol(cevap, (try? JSONSerialization.jsonObject(with: veri)) as? Sozluk)
            return veri
        } catch let e as URLError where e.code != .cancelled {
            throw OrionHatasi(yazi: "Evdeki Orion'a ulaşılamadı.", ulasilamadi: true)
        }
    }

    @discardableResult
    func iste(_ yol: String, _ govde: Sozluk? = nil, yontem: String? = nil, anahtarla: Bool = true) async throws -> Sozluk {
        let veri = try await ham(hazirla(yol, govde, yontem: yontem, anahtarla: anahtarla))
        return (try? JSONSerialization.jsonObject(with: veri)) as? Sozluk ?? [:]
    }

    func liste(_ yol: String) async throws -> [Sozluk] {
        let veri = try await ham(hazirla(yol, nil, yontem: nil, anahtarla: true))
        return (try? JSONSerialization.jsonObject(with: veri)) as? [Sozluk] ?? []
    }

    func resim(_ ad: String) async throws -> Data {
        try await ham(hazirla("/api/ek/" + ad, nil, yontem: nil, anahtarla: true))
    }

    /// Mesajı yollar; Orion yazdıkça her olay için `olay` çağrılır.
    @MainActor
    func gonder(_ govde: Sozluk, olay: (Sozluk) -> Void) async throws {
        let r = try hazirla("/api/gonder", govde, yontem: nil, anahtarla: true)
        do {
            let (akis, cevap) = try await oturum.bytes(for: r)
            let kod = (cevap as? HTTPURLResponse)?.statusCode ?? 0
            for try await satir in akis.lines {
                let j = (try? JSONSerialization.jsonObject(with: Data(satir.utf8))) as? Sozluk
                if kod != 200 { try kontrol(cevap, j) }
                if let j { olay(j) }
            }
            try kontrol(cevap, nil)
        } catch let e as URLError where e.code != .cancelled {
            throw OrionHatasi(yazi: "Bağlantı koptu.", ulasilamadi: true)
        }
    }

    // MARK: giriş anahtarı

    func anahtarYaz(_ j: String?) {
        jeton = j
        onayli = j != nil   // anahtarı az önce bu bilgisayarın kendisi verdi
        Kasa.yaz(j)
    }
}

extension Sequence where Element == UInt8 {
    var onaltilik: String { map { String(format: "%02x", $0) }.joined() }
}

/// Giriş anahtarı iPhone'un şifreli Anahtar Zinciri'nde durur; başka cihaza veya yedeğe geçmez. Şifre hiç saklanmaz.
enum Kasa {
    private static let kimlik: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "orion.oturum",
        kSecAttrAccount as String: "sahip",
    ]

    static func oku() -> String? {
        var s = kimlik
        s[kSecReturnData as String] = true
        s[kSecMatchLimit as String] = kSecMatchLimitOne
        var sonuc: CFTypeRef?
        guard SecItemCopyMatching(s as CFDictionary, &sonuc) == errSecSuccess, let d = sonuc as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }

    static func yaz(_ deger: String?) {
        SecItemDelete(kimlik as CFDictionary)
        guard let deger else { return }
        var s = kimlik
        s[kSecValueData as String] = Data(deger.utf8)
        s[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        SecItemAdd(s as CFDictionary, nil)
    }
}
