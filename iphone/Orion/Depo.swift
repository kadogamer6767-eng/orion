import SwiftUI
import UIKit

enum Parca: Equatable {
    case yazi(String)
    case sunucuResmi(String)
    case yeniResim(Data)
    case not(String)
    case hata(String)
}

struct Mesaj: Identifiable, Equatable {
    let id = UUID()
    var benim: Bool
    var parcalar: [Parca] = []

    var yazisi: String {
        parcalar.compactMap { if case .yazi(let x) = $0 { return x } else { return nil } }.joined(separator: "\n\n")
    }
}

struct Sohbet: Identifiable, Equatable {
    let id: String
    var baslik: String
    var zaman: Date
}

struct Soru: Equatable {
    let id: String
    let yazi: String
    let secenekler: [String]
}

/// Uygulamanın bütün durumu.
@MainActor
final class Depo: ObservableObject {
    enum Ekran: Equatable {
        case araniyor
        case kapali(String)
        case giris
        case kod(bilet: String, adres: String)
        case hazir
    }

    @Published var ekran: Ekran = .araniyor
    @Published var sohbetler: [Sohbet] = []
    @Published var mesajlar: [Mesaj] = []
    @Published var acikId: String?
    @Published var baslik = "Orion"
    @Published var yaziyor = false
    @Published var durumYazisi = ""
    @Published var soru: Soru?
    @Published var uyari: String?
    @Published var mesgul = false

    let baglanti = Baglanti()
    private var is_: Task<Void, Never>?
    private let resimler = NSCache<NSString, NSData>()

    // MARK: bağlanma ve giriş

    func baglan() async {
        ekran = .araniyor
        do {
            try await baglanti.bul()
            if try await baglanti.anahtarTaniniyor() {
                try await listeyiAl()
                ekran = .hazir
            } else {
                ekran = .giris
            }
        } catch {
            hataya(error)
        }
    }

    private func hataya(_ e: Error) {
        guard let o = e as? OrionHatasi else { ekran = .kapali(e.localizedDescription); return }
        if o.girisGerekli {
            baglanti.anahtarYaz(nil)
            ekran = .giris
        } else {
            ekran = .kapali(o.yazi)
        }
    }

    func girisYap(eposta: String, sifre: String) async {
        await girisIste("/api/giris", ["eposta": eposta.trimmingCharacters(in: .whitespaces).lowercased(), "sifre": sifre])
    }

    func koduYolla(bilet: String, kod: String) async {
        await girisIste("/api/kod", ["bilet": bilet, "kod": kod])
    }

    private func girisIste(_ yol: String, _ govde: Sozluk) async {
        mesgul = true
        defer { mesgul = false }
        do {
            let c = try await baglanti.iste(yol, govde, anahtarla: false)
            if c["kod"] as? Bool == true, let bilet = c["bilet"] as? String {
                ekran = .kod(bilet: bilet, adres: c["adres"] as? String ?? "e-postana")
                return
            }
            guard let j = c["jeton"] as? String else { throw OrionHatasi(yazi: "Giriş yapılamadı, tekrar dene.") }
            guard c["sahip"] as? Bool == true else {
                throw OrionHatasi(yazi: "Bu uygulama şimdilik sadece Orion'un sahibi için.")
            }
            baglanti.anahtarYaz(j)
            try await listeyiAl()
            ekran = .hazir
        } catch {
            uyari = error.localizedDescription
        }
    }

    func cikis() async {
        dur()
        _ = try? await baglanti.iste("/api/cikis", [:])
        baglanti.anahtarYaz(nil)
        yeniSohbet()
        sohbetler = []
        resimler.removeAllObjects()
        ekran = .giris
    }

    // MARK: sohbetler

    func listeyiAl() async throws {
        sohbetler = try await baglanti.liste("/api/sohbetler").compactMap { s in
            guard let id = s["id"] as? String else { return nil }
            return Sohbet(id: id, baslik: s["baslik"] as? String ?? "Sohbet",
                          zaman: Date(timeIntervalSince1970: (s["zaman"] as? NSNumber)?.doubleValue ?? 0))
        }
    }

    func listeyiYenile() async {
        do { try await listeyiAl() } catch { uyariYaDaCik(error) }
    }

    func yeniSohbet() {
        dur()
        acikId = nil
        baslik = "Orion"
        mesajlar = []
    }

    func ac(_ s: Sohbet) async {
        dur()
        acikId = s.id
        baslik = s.baslik
        mesajlar = []
        await sohbetiOku(s.id)
    }

    private func sohbetiOku(_ id: String) async {
        do {
            let c = try await baglanti.iste("/api/sohbet/" + id)
            guard acikId == id, !yaziyor else { return }
            mesajlar = (c["gorunum"] as? [Sozluk] ?? []).map { Depo.mesaj($0) }
        } catch {
            uyariYaDaCik(error)
        }
    }

    func sil(_ s: Sohbet) async {
        do {
            try await baglanti.iste("/api/sohbet/" + s.id, yontem: "DELETE")
            sohbetler.removeAll { $0.id == s.id }
            if acikId == s.id { yeniSohbet() }
        } catch {
            uyariYaDaCik(error)
        }
    }

    private func uyariYaDaCik(_ e: Error) {
        if e is CancellationError { return }
        if let o = e as? OrionHatasi, o.girisGerekli { hataya(o); return }
        uyari = e.localizedDescription
        if let o = e as? OrionHatasi, o.ulasilamadi { yenidenBul() }
    }

    /// Orion bilgisayarda yeniden açıldıysa linki değişmiştir: ekranı bozmadan yenisini bulur.
    private func yenidenBul() {
        Task {
            do {
                try await baglanti.bul()
                if try await !baglanti.anahtarTaniniyor() { ekran = .giris }
            } catch {}
        }
    }

    func oneGeldi() async {
        if case .kapali = ekran { await baglan() }
    }

    /// Bilgisayarda saklanan sohbeti ekrandaki mesaja çevirir.
    private static func mesaj(_ g: Sozluk) -> Mesaj {
        var m = Mesaj(benim: g["rol"] as? String == "kullanici")
        if m.benim {
            for e in g["ekler"] as? [Sozluk] ?? [] {
                if let d = e["dosya"] as? String, e["tur"] as? String == "resim" {
                    m.parcalar.append(.sunucuResmi(d))
                } else {
                    m.parcalar.append(.not(e["ad"] as? String ?? "Dosya"))
                }
            }
            if let x = g["metin"] as? String, !x.isEmpty { m.parcalar.append(.yazi(x)) }
        } else {
            for p in g["parcalar"] as? [Sozluk] ?? [] { if let x = parca(p) { m.parcalar.append(x) } }
        }
        return m
    }

    private static func parca(_ p: Sozluk) -> Parca? {
        switch p["t"] as? String {
        case "metin":
            guard let x = p["x"] as? String, !x.isEmpty else { return nil }
            return .yazi(x)
        case "foto":
            return (p["resim"] as? String).map { .sunucuResmi($0) }
        case "3d":
            return .not("3D model yapıldı. Görmek için bilgisayardaki Orion'u aç.")
        case "arac":
            return (p["yol"] as? String).map { yol in
                .not("Dosya hazırlandı: " + (yol.components(separatedBy: CharacterSet(charactersIn: "/\\")).last ?? yol) + " (bilgisayarında)")
            }
        case "soru":
            let cevap = p["cevap"] as? String ?? ""
            return .not((p["soru"] as? String ?? "") + (cevap.isEmpty ? "" : " → " + cevap))
        default:
            return nil
        }
    }

    // MARK: mesaj gönderme

    func gonder(_ metin: String, resim: Data?) {
        guard !yaziyor else { return }
        var benimki = Mesaj(benim: true)
        if let resim { benimki.parcalar.append(.yeniResim(resim)) }
        if !metin.isEmpty { benimki.parcalar.append(.yazi(metin)) }
        guard !benimki.parcalar.isEmpty else { return }
        mesajlar += [benimki, Mesaj(benim: false)]
        yaziyor = true
        durumYazisi = "Düşünüyor…"
        var ekler: [Sozluk] = []
        if let resim { ekler.append(["tur": "resim", "ad": "foto.jpg", "veri": resim.base64EncodedString()]) }
        var govde: Sozluk = ["metin": metin, "tur": "chat", "mod": "otomatik", "guc": "orta", "internet": true, "ekler": ekler]
        if let acikId { govde["id"] = acikId }
        // uygulama kısa süre arkaya geçerse cevap yarıda kalmasın
        var arka = UIBackgroundTaskIdentifier.invalid
        let arkaBitir = {
            guard arka != .invalid else { return }
            UIApplication.shared.endBackgroundTask(arka)
            arka = .invalid
        }
        arka = UIApplication.shared.beginBackgroundTask(expirationHandler: arkaBitir)
        is_ = Task {
            do {
                try await baglanti.gonder(govde) { [weak self] o in self?.olay(o) }
            } catch {
                if !Task.isCancelled { hataEkle(error) }
            }
            if !Task.isCancelled { bitti() }
            arkaBitir()
        }
    }

    private func hataEkle(_ e: Error) {
        if let o = e as? OrionHatasi, o.girisGerekli { hataya(o); return }
        sona(.hata(e.localizedDescription + " Biraz sonra tekrar dene."))
        if let o = e as? OrionHatasi, o.ulasilamadi { yenidenBul() }
    }

    private func bitti() {
        yaziyor = false
        durumYazisi = ""
        soru = nil
        if let m = mesajlar.last, !m.benim, m.parcalar.isEmpty { sona(.hata("Cevap gelmedi, tekrar dene.")) }
        Task { try? await listeyiAl() }
    }

    func dur() {
        guard yaziyor else { return }
        is_?.cancel()
        yaziyor = false
        durumYazisi = ""
        soru = nil
        if let m = mesajlar.last, !m.benim, m.parcalar.isEmpty { sona(.not("Durduruldu")) }
    }

    private func sona(_ p: Parca) {
        guard let i = mesajlar.indices.last, !mesajlar[i].benim else { return }
        if case .yazi(let yeni) = p, case .yazi(let eski)? = mesajlar[i].parcalar.last {
            mesajlar[i].parcalar[mesajlar[i].parcalar.count - 1] = .yazi(eski + yeni)
        } else {
            mesajlar[i].parcalar.append(p)
        }
    }

    private func olay(_ o: Sozluk) {
        guard yaziyor else { return }
        switch o["t"] as? String {
        case "id":
            if acikId == nil { acikId = o["id"] as? String }
            baslik = o["baslik"] as? String ?? baslik
        case "model":
            durumYazisi = o["yukleniyor"] as? Bool == true ? "Orion uyanıyor…" : "Düşünüyor…"
        case "dusunuyor":
            durumYazisi = "Düşünüyor…"
        case "calisiyor":
            durumYazisi = o["x"] as? String ?? "Çalışıyor…"
        case "metin":
            durumYazisi = ""
            if let x = o["x"] as? String { sona(.yazi(x)) }
        case "soru":
            durumYazisi = ""
            let secenekler = (o["secenekler"] as? [Any] ?? []).compactMap { s -> String? in
                if let x = s as? String { return x }
                guard let d = s as? Sozluk else { return nil }
                return (d["ad"] ?? d["baslik"] ?? d["metin"]) as? String
            }
            soru = Soru(id: o["id"] as? String ?? "", yazi: o["soru"] as? String ?? "", secenekler: secenekler)
        case "izin":
            sona(.not("Bu iş için bilgisayardaki Orion'dan izin vermen gerekiyor."))
        case "limit":
            sona(.hata("Bugünkü kullanım hakkı doldu."))
        case "hata":
            sona(.hata(o["x"] as? String ?? "Bir sorun oldu."))
        default:
            if let p = Depo.parca(o) { sona(p) }
        }
    }

    func cevapla(_ s: Soru, _ cevap: String) {
        soru = nil
        durumYazisi = "Düşünüyor…"
        sona(.not(s.yazi + " → " + (cevap.isEmpty ? "geçildi" : cevap)))
        Task {
            do { try await baglanti.iste("/api/cevap", ["id": s.id, "cevap": cevap]) } catch { uyariYaDaCik(error) }
        }
    }

    // MARK: resimler

    func resimAl(_ ad: String) async -> Data? {
        if let d = resimler.object(forKey: ad as NSString) { return d as Data }
        guard let d = try? await baglanti.resim(ad) else { return nil }
        resimler.setObject(d as NSData, forKey: ad as NSString)
        return d
    }

    /// Fotoğrafı küçültür (hızlı gitsin) ve konum gibi gizli bilgilerini atar.
    nonisolated static func hazirlaResim(_ d: Data) -> Data? {
        guard let r = UIImage(data: d), r.size.width > 0, r.size.height > 0 else { return nil }
        let oran = min(1, 1280 / max(r.size.width, r.size.height))
        let boy = CGSize(width: (r.size.width * oran).rounded(), height: (r.size.height * oran).rounded())
        let bicim = UIGraphicsImageRendererFormat()
        bicim.scale = 1
        bicim.opaque = true
        return UIGraphicsImageRenderer(size: boy, format: bicim).image { _ in
            r.draw(in: CGRect(origin: .zero, size: boy))
        }.jpegData(compressionQuality: 0.85)
    }
}
