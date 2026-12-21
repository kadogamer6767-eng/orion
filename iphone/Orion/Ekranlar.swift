import PhotosUI
import SwiftUI

@main
struct OrionApp: App {
    @StateObject private var depo = Depo()
    @Environment(\.scenePhase) private var evre

    var body: some Scene {
        WindowGroup {
            AnaEkran()
                .environmentObject(depo)
                .preferredColorScheme(.dark)
                .tint(Renk.vurgu)
                .task { await depo.baglan() }
                .onChange(of: evre) { yeni in
                    if yeni == .active { Task { await depo.oneGeldi() } }
                }
        }
    }
}

enum Renk {
    static let zemin = Color(red: 0.149, green: 0.149, blue: 0.141)
    static let kutu = Color(red: 0.208, green: 0.204, blue: 0.192)
    static let koyu = Color(red: 0.090, green: 0.090, blue: 0.086)
    static let yazi = Color(red: 0.925, green: 0.922, blue: 0.902)
    static let soluk = Color(red: 0.690, green: 0.680, blue: 0.650)
    static let vurgu = Color(red: 0.851, green: 0.467, blue: 0.341)
}

struct AnaEkran: View {
    @EnvironmentObject var depo: Depo

    var body: some View {
        ZStack {
            Renk.zemin.ignoresSafeArea()
            switch depo.ekran {
            case .araniyor:
                VStack(spacing: 18) {
                    Logo(boy: 84)
                    ProgressView()
                    Text("Orion'a bağlanılıyor…").foregroundColor(Renk.soluk)
                }
            case .kapali(let neden):
                VStack(spacing: 16) {
                    Logo(boy: 84).opacity(0.6)
                    Text("Orion'a ulaşılamadı").font(.title2.bold())
                    Text(neden).multilineTextAlignment(.center).foregroundColor(Renk.soluk)
                    Button("Tekrar dene") { Task { await depo.baglan() } }.buttonStyle(AnaDugme())
                }
                .padding(32)
            case .giris:
                GirisEkrani()
            case .kod(let bilet, let adres):
                KodEkrani(bilet: bilet, adres: adres)
            case .hazir:
                SohbetEkrani()
            }
        }
        .foregroundColor(Renk.yazi)
        .alert("Orion", isPresented: Binding(get: { depo.uyari != nil }, set: { if !$0 { depo.uyari = nil } })) {
            Button("Tamam", role: .cancel) {}
        } message: {
            Text(depo.uyari ?? "")
        }
    }
}

struct Logo: View {
    var boy: CGFloat
    var body: some View {
        Image("Logo").resizable().scaledToFit().frame(width: boy, height: boy).accessibilityHidden(true)
    }
}

struct AnaDugme: ButtonStyle {
    @Environment(\.isEnabled) private var acik
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundColor(Color(red: 0.11, green: 0.06, blue: 0.04))
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(Renk.vurgu.opacity(!acik ? 0.45 : configuration.isPressed ? 0.75 : 1))
            .clipShape(RoundedRectangle(cornerRadius: 14))
    }
}

struct Kutu: ViewModifier {
    func body(content: Content) -> some View {
        content.padding(.horizontal, 14).frame(minHeight: 50).background(Renk.kutu).clipShape(RoundedRectangle(cornerRadius: 14))
    }
}

// MARK: - giriş

struct GirisEkrani: View {
    @EnvironmentObject var depo: Depo
    @State private var eposta = ""
    @State private var sifre = ""

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                Logo(boy: 84).padding(.top, 70)
                Text("Orion").font(.largeTitle.bold())
                Text("Bilgisayarındaki Orion'un e-postası ve şifresiyle gir.")
                    .multilineTextAlignment(.center).foregroundColor(Renk.soluk).padding(.bottom, 12)
                TextField("E-posta", text: $eposta)
                    .textContentType(.username).keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    .modifier(Kutu())
                SecureField("Şifre", text: $sifre)
                    .textContentType(.password).submitLabel(.go).onSubmit(gir)
                    .modifier(Kutu())
                Button(action: gir) {
                    if depo.mesgul { ProgressView() } else { Text("Giriş yap") }
                }
                .buttonStyle(AnaDugme())
                .disabled(eposta.isEmpty || sifre.isEmpty || depo.mesgul)
            }
            .padding(24)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private func gir() {
        guard !eposta.isEmpty, !sifre.isEmpty, !depo.mesgul else { return }
        Task { await depo.girisYap(eposta: eposta, sifre: sifre) }
    }
}

struct KodEkrani: View {
    @EnvironmentObject var depo: Depo
    let bilet: String
    let adres: String
    @State private var kod = ""

    var body: some View {
        VStack(spacing: 16) {
            Text("Kodu yaz").font(.title.bold())
            Text("\(adres) adresine 6 haneli bir kod gönderdik.").multilineTextAlignment(.center).foregroundColor(Renk.soluk)
            TextField("000000", text: $kod)
                .keyboardType(.numberPad).textContentType(.oneTimeCode)
                .multilineTextAlignment(.center).font(.title2.monospacedDigit())
                .modifier(Kutu())
            Button(action: { Task { await depo.koduYolla(bilet: bilet, kod: kod) } }) {
                if depo.mesgul { ProgressView() } else { Text("Devam") }
            }
            .buttonStyle(AnaDugme())
            .disabled(kod.count != 6 || depo.mesgul)
            Button("Geri dön") { depo.ekran = .giris }.frame(minHeight: 44)
        }
        .padding(24)
    }
}

// MARK: - sohbet

struct SohbetEkrani: View {
    @EnvironmentObject var depo: Depo
    @State private var listeAcik = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if depo.mesajlar.isEmpty {
                    Spacer()
                    Logo(boy: 72)
                    Text("Sana nasıl yardım edeyim?").font(.title2.bold()).padding(.top, 14)
                    Spacer()
                } else {
                    MesajListesi()
                }
                YazmaKutusu()
            }
            .background(Renk.zemin.ignoresSafeArea())
            .navigationTitle(depo.baslik)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Renk.zemin, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button { listeAcik = true } label: { Image(systemName: "line.3.horizontal") }
                        .accessibilityLabel("Sohbetler")
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { depo.yeniSohbet() } label: { Image(systemName: "square.and.pencil") }
                        .accessibilityLabel("Yeni sohbet")
                }
            }
            .sheet(isPresented: $listeAcik) {
                SohbetListesi().environmentObject(depo).preferredColorScheme(.dark).tint(Renk.vurgu)
            }
        }
    }
}

struct MesajListesi: View {
    @EnvironmentObject var depo: Depo

    var body: some View {
        ScrollViewReader { kaydirici in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 18) {
                    ForEach(depo.mesajlar) { MesajGorunumu(mesaj: $0) }
                    if !depo.durumYazisi.isEmpty {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text(depo.durumYazisi).foregroundColor(Renk.soluk)
                        }
                    }
                    if let s = depo.soru { SoruGorunumu(soru: s) }
                    Color.clear.frame(height: 1).id("son")
                }
                .padding(16)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: depo.mesajlar) { _ in kaydirici.scrollTo("son", anchor: .bottom) }
            .onChange(of: depo.soru) { _ in kaydirici.scrollTo("son", anchor: .bottom) }
            .onAppear { kaydirici.scrollTo("son", anchor: .bottom) }
        }
    }
}

struct MesajGorunumu: View {
    let mesaj: Mesaj

    var body: some View {
        VStack(alignment: mesaj.benim ? .trailing : .leading, spacing: 10) {
            ForEach(Array(mesaj.parcalar.enumerated()), id: \.offset) { _, p in
                switch p {
                case .yazi(let x):
                    if mesaj.benim {
                        Text(x).textSelection(.enabled).padding(.horizontal, 14).padding(.vertical, 10)
                            .background(Renk.koyu).clipShape(RoundedRectangle(cornerRadius: 18))
                    } else {
                        ZenginYazi(metin: x)
                    }
                case .sunucuResmi(let ad):
                    SunucuResmi(ad: ad)
                case .yeniResim(let d):
                    if let r = UIImage(data: d) { Resim(resim: r) }
                case .not(let x):
                    Text(x).font(.subheadline).foregroundColor(Renk.soluk)
                case .hata(let x):
                    Label(x, systemImage: "exclamationmark.triangle").font(.subheadline)
                        .foregroundColor(Color(red: 1, green: 0.62, blue: 0.56))
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: mesaj.benim ? .trailing : .leading)
        .padding(mesaj.benim ? .leading : .trailing, mesaj.benim ? 44 : 0)
        .contextMenu {
            if !mesaj.yazisi.isEmpty {
                Button { UIPasteboard.general.string = mesaj.yazisi } label: { Label("Kopyala", systemImage: "doc.on.doc") }
            }
        }
    }
}

struct Resim: View {
    let resim: UIImage
    var body: some View {
        Image(uiImage: resim).resizable().scaledToFit().frame(maxWidth: 280, maxHeight: 340)
            .clipShape(RoundedRectangle(cornerRadius: 14))
    }
}

struct SunucuResmi: View {
    @EnvironmentObject var depo: Depo
    let ad: String
    @State private var resim: UIImage?
    @State private var olmadi = false

    var body: some View {
        Group {
            if let resim {
                Resim(resim: resim)
                    .contextMenu {
                        Button { UIImageWriteToSavedPhotosAlbum(resim, nil, nil, nil) } label: {
                            Label("Fotoğraflara kaydet", systemImage: "square.and.arrow.down")
                        }
                    }
            } else {
                RoundedRectangle(cornerRadius: 14).fill(Renk.kutu).frame(width: 220, height: 160)
                    .overlay { if olmadi { Text("Resim açılamadı").foregroundColor(Renk.soluk) } else { ProgressView() } }
            }
        }
        .task(id: ad) {
            if let d = await depo.resimAl(ad), let r = UIImage(data: d) { resim = r } else { olmadi = true }
        }
    }
}

struct SoruGorunumu: View {
    @EnvironmentObject var depo: Depo
    let soru: Soru

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(soru.yazi).font(.headline)
            ForEach(soru.secenekler, id: \.self) { x in
                Button { depo.cevapla(soru, x) } label: {
                    Text(x).multilineTextAlignment(.leading).frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
                }
                .buttonStyle(.bordered)
            }
            Button("Geç") { depo.cevapla(soru, "") }.frame(minHeight: 44)
        }
        .padding(14).background(Renk.kutu).clipShape(RoundedRectangle(cornerRadius: 16))
    }
}

struct YazmaKutusu: View {
    @EnvironmentObject var depo: Depo
    @State private var metin = ""
    @State private var secilen: PhotosPickerItem?
    @State private var foto: Data?

    private var gonderilir: Bool { foto != nil || !metin.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let foto, let r = UIImage(data: foto) {
                Image(uiImage: r).resizable().scaledToFill().frame(width: 72, height: 72)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .overlay(alignment: .topTrailing) {
                        Button { self.foto = nil } label: {
                            Image(systemName: "xmark.circle.fill").font(.title3).foregroundStyle(.white, .black)
                        }
                        .accessibilityLabel("Fotoğrafı kaldır").offset(x: 8, y: -8)
                    }
            }
            HStack(alignment: .bottom, spacing: 8) {
                PhotosPicker(selection: $secilen, matching: .images) {
                    Image(systemName: "photo").font(.title3).frame(width: 40, height: 40)
                }
                .accessibilityLabel("Fotoğraf ekle")
                TextField("Orion'a yaz…", text: $metin, axis: .vertical).lineLimit(1...6).padding(.vertical, 9)
                Button {
                    if depo.yaziyor { depo.dur() } else { yolla() }
                } label: {
                    Image(systemName: depo.yaziyor ? "stop.fill" : "arrow.up").font(.headline)
                        .foregroundColor(Color(red: 0.11, green: 0.06, blue: 0.04))
                        .frame(width: 40, height: 40)
                        .background(Renk.vurgu.opacity(depo.yaziyor || gonderilir ? 1 : 0.4)).clipShape(Circle())
                }
                .disabled(!depo.yaziyor && !gonderilir)
                .accessibilityLabel(depo.yaziyor ? "Durdur" : "Gönder")
            }
        }
        .padding(8)
        .background(Renk.kutu).clipShape(RoundedRectangle(cornerRadius: 24))
        .padding(.horizontal, 12).padding(.bottom, 8)
        .onChange(of: secilen) { yeni in
            guard let yeni else { return }
            Task {
                let ham = try? await yeni.loadTransferable(type: Data.self)
                let hazir = ham.flatMap { Depo.hazirlaResim($0) }
                if hazir == nil { depo.uyari = "Bu fotoğraf açılamadı." }
                foto = hazir
                secilen = nil
            }
        }
    }

    private func yolla() {
        let x = metin.trimmingCharacters(in: .whitespacesAndNewlines), f = foto
        metin = ""
        foto = nil
        depo.gonder(x, resim: f)
    }
}

struct SohbetListesi: View {
    @EnvironmentObject var depo: Depo
    @Environment(\.dismiss) private var kapat
    @State private var ara = ""
    @State private var cikilsin = false
    @State private var silinecek: Sohbet?

    private var bulunan: [Sohbet] {
        ara.isEmpty ? depo.sohbetler : depo.sohbetler.filter { $0.baslik.localizedCaseInsensitiveContains(ara) }
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(bulunan) { s in
                    Button {
                        kapat()
                        Task { await depo.ac(s) }
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(s.baslik).lineLimit(1).foregroundColor(Renk.yazi)
                            Text(s.zaman, format: .relative(presentation: .named)).font(.caption).foregroundColor(Renk.soluk)
                        }
                    }
                    .swipeActions(allowsFullSwipe: false) {
                        Button { silinecek = s } label: { Label("Sil", systemImage: "trash") }.tint(.red)
                    }
                }
                if bulunan.isEmpty { Text(ara.isEmpty ? "Henüz sohbet yok." : "Bulunamadı.").foregroundColor(Renk.soluk) }
                Section {
                    Button("Çıkış yap", role: .destructive) { cikilsin = true }
                }
            }
            .searchable(text: $ara, prompt: "Sohbet ara")
            .refreshable { await depo.listeyiYenile() }
            .navigationTitle("Sohbetler")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) { Button("Kapat") { kapat() } }
            }
            .confirmationDialog("Çıkış yapılsın mı?", isPresented: $cikilsin, titleVisibility: .visible) {
                Button("Çıkış yap", role: .destructive) {
                    kapat()
                    Task { await depo.cikis() }
                }
            }
            .alert("Sohbet silinsin mi?", isPresented: Binding(get: { silinecek != nil }, set: { if !$0 { silinecek = nil } }), presenting: silinecek) { s in
                Button("Sil", role: .destructive) { Task { await depo.sil(s) } }
                Button("Vazgeç", role: .cancel) {}
            } message: { s in
                Text("“\(s.baslik)” bilgisayarından da silinir ve geri gelmez.")
            }
        }
    }
}

// MARK: - kalın yazı, liste, başlık ve kod kutusu

struct ZenginYazi: View {
    let metin: String

    private struct Bolum {
        var kod: Bool
        var yazi: String
    }

    private var bolumler: [Bolum] {
        var sonuc: [Bolum] = [], satirlar: [String] = [], kod = false
        func ekle() {
            let x = satirlar.joined(separator: "\n")
            if !x.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { sonuc.append(Bolum(kod: kod, yazi: x)) }
            satirlar = []
        }
        for s in metin.components(separatedBy: "\n") {
            if s.trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                ekle()
                kod.toggle()
            } else {
                satirlar.append(s)
            }
        }
        ekle()
        return sonuc
    }

    private static func bicimle(_ x: String) -> AttributedString {
        let duz = x.components(separatedBy: "\n").map { satir -> String in
            let s = satir.trimmingCharacters(in: .whitespaces)
            if s.hasPrefix("#") {
                let b = s.drop { $0 == "#" }.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "**", with: "")
                return b.isEmpty ? "" : "**\(b)**"
            }
            if s.hasPrefix("- ") || s.hasPrefix("* ") { return "• " + s.dropFirst(2) }
            return satir
        }.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        let ayar = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: duz, options: ayar)) ?? AttributedString(duz)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(bolumler.enumerated()), id: \.offset) { _, b in
                if b.kod {
                    VStack(alignment: .trailing, spacing: 0) {
                        Button { UIPasteboard.general.string = b.yazi } label: {
                            Label("Kopyala", systemImage: "doc.on.doc").font(.caption).padding(10)
                        }
                        ScrollView(.horizontal, showsIndicators: false) {
                            Text(b.yazi).font(.system(.footnote, design: .monospaced)).textSelection(.enabled)
                                .padding([.horizontal, .bottom], 12)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .background(Renk.koyu).clipShape(RoundedRectangle(cornerRadius: 12))
                } else {
                    Text(Self.bicimle(b.yazi)).textSelection(.enabled).lineSpacing(3)
                }
            }
        }
    }
}
