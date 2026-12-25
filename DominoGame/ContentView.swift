import SwiftUI

func levelName(_ l: Int) -> String { k(["easy", "medium", "hard", "master"][max(0, min(3, l))]) }

/// A wide button in the colours of the table.
struct Wide: View {
    let icon: String
    let text: String
    var badge: String? = nil
    var primary = false
    @ObservedObject private var theme = Theme.shared
    var body: some View {
        let ui = theme.ui
        HStack(spacing: 10) {
            Image(systemName: icon).frame(width: 26)
            Text(text).fontWeight(.semibold).multilineTextAlignment(.leading)
            Spacer(minLength: 4)
            if let b = badge { Text(b).font(.subheadline.bold()).foregroundStyle(primary ? ui.onAccent : ui.accent) }
            if !primary { Image(systemName: "chevron.forward").font(.caption).opacity(0.6) }
        }
        .foregroundStyle(primary ? ui.onAccent : ui.text)
        .padding(.vertical, 14)
        .padding(.horizontal, 16)
        .background(RoundedRectangle(cornerRadius: 12).fill(primary ? ui.accent : ui.panel.opacity(0.82)))
    }
}

struct Chips: View {
    let title: String
    let items: [(String, Bool, () -> Void)]
    @ObservedObject private var theme = Theme.shared
    var body: some View {
        let ui = theme.ui
        VStack(alignment: .leading, spacing: 8) {
            if !title.isEmpty { Text(title).font(.subheadline.bold()).foregroundStyle(ui.text) }
            HStack(spacing: 8) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, i in
                    Button { i.2(); Sfx.shared.play("tick") } label: {
                        Text(i.0).font(.system(size: 14, weight: .semibold)).multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.7)
                            .foregroundStyle(i.1 ? ui.onAccent : ui.text)
                            .padding(.horizontal, 4)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(RoundedRectangle(cornerRadius: 12).fill(i.1 ? ui.accent : ui.panel.opacity(0.82)))
                    }
                    .accessibilityAddTraits(i.1 ? .isSelected : [])
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Options of the next game: the four games as big buttons, the level is chosen by a tile, from 1|1 up to 6|6.
struct OptionsPicker: View {
    @Binding var o: Store.Options
    @ObservedObject private var lang = AppLang.shared
    @ObservedObject private var theme = Theme.shared
    var body: some View {
        let ui = theme.ui
        VStack(spacing: 16) {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible())], spacing: 10) {
                ForEach(Variant.allCases, id: \.self) { v in
                    let on = o.variant == v
                    Button { o.variant = v; Sfx.shared.play("tick") } label: {
                        HStack(spacing: 10) {
                            Group {
                                switch v {
                                case .kozel: Image(systemName: "person.2.fill")
                                case .block: Image(systemName: "hand.raised.fill")
                                case .draw: Image(systemName: "tray.and.arrow.down.fill")
                                case .fives: Text(verbatim: "×5").font(.headline)
                                }
                            }
                            .frame(width: 30)
                            Text(k(v.rawValue)).font(.system(size: 16, weight: .bold)).lineLimit(2).minimumScaleFactor(0.7).multilineTextAlignment(.leading)
                            Spacer(minLength: 0)
                        }
                        .foregroundStyle(on ? ui.onAccent : ui.text)
                        .padding(.horizontal, 12)
                        .frame(maxWidth: .infinity, minHeight: 58)
                        .background(RoundedRectangle(cornerRadius: 12).fill(on ? ui.accent : ui.panel.opacity(0.82)))
                    }
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            Text(k("h_" + o.variant.rawValue)).font(.footnote).foregroundStyle(ui.text).frame(maxWidth: .infinity, minHeight: 50, alignment: .topLeading)
            HStack(spacing: 6) {
                ForEach(0..<4, id: \.self) { l in
                    let on = o.level == l, d = [1, 3, 5, 6][l]
                    Button { withAnimation(.spring(response: 0.3)) { o.level = l }; Sfx.shared.play("tick") } label: {
                        VStack(spacing: 8) {
                            TileView(a: d, b: d, unit: 38, glow: on ? Color(0xFFD76A) : nil).opacity(on ? 1 : 0.65).offset(y: on ? -6 : 0)
                            Text(levelName(l)).font(.system(size: 13, weight: .bold)).foregroundStyle(on ? ui.accent : ui.text).lineLimit(1).minimumScaleFactor(0.6)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .accessibilityElement(children: .ignore).accessibilityLabel(k("level") + ": " + levelName(l)).accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
                }
            }
            if !o.variant.teams { Chips(title: k("players"), items: (2...4).map { n in ("\(n)", o.players == n, { o.players = n }) }) }
        }
    }
}

struct ContentView: View {
    @StateObject private var store = StoreManager()
    @ObservedObject private var lang = AppLang.shared
    @ObservedObject private var theme = Theme.shared
    @ObservedObject private var update = UpdateCheck.shared
    @ObservedObject private var ads = AdsState.shared
    @Environment(\.openURL) private var openURL
    @State private var options = Store.options
    @State private var game: Game? = nil
    @State private var showGame = false
    @State private var sheet: Sheet? = nil

    enum Sheet: String, Identifiable { case stats, settings, rules, premium, lobby; var id: String { rawValue } }

    var body: some View {
        let ui = theme.ui
        NavigationStack {
            ZStack {
                ClothView(id: theme.cloth).ignoresSafeArea()
                ScrollView {
                    VStack(spacing: 18) {
                        topRow
                        header
                        if update.available { Button { openURL(UpdateCheck.page) } label: { Wide(icon: "arrow.down.circle.fill", text: k("newVersion"), primary: true) } }
                        OptionsPicker(o: $options)
                        Button { Store.options = options; start(Game(options)) } label: { Wide(icon: "play.fill", text: k("play"), primary: true) }
                        VStack(spacing: 10) {
                            Button { sheet = .lobby } label: { Wide(icon: "antenna.radiowaves.left.and.right", text: k("netBtn")) }
                            Button { sheet = .premium } label: { Wide(icon: "crown.fill", text: k("premTitle"), badge: store.isPremium ? "✓" : store.priceText) }
                        }
                        Link(destination: SiteLinks.site) { Label(k("otherGames") + " · arestilabs.com", systemImage: "globe").font(.subheadline.weight(.semibold)).foregroundStyle(ui.text) }.padding(.top, 4)
                        LegalLinks(color: ui.muted)
                        if ads.privacyOptions && !store.isPremium {
                            Button(k("adPrivacy")) { Ads.showPrivacyOptions() }.font(.footnote).foregroundStyle(ui.muted)
                        }
                    }
                    .padding(18)
                    .frame(maxWidth: 560)
                    .frame(maxWidth: .infinity)
                }
            }
            .safeAreaInset(edge: .bottom) { if !store.isPremium { BannerAdView().frame(maxWidth: .infinity) } }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(isPresented: $showGame) { if let g = game { GameScreen(game: g, store: store) } }
            .sheet(item: $sheet) { s in
                Group {
                    switch s {
                    case .stats: StatsView()
                    case .settings: SettingsView(store: store)
                    case .rules: RulesView()
                    case .premium: PremiumView(store: store)
                    case .lobby: LobbyView(store: store, options: $options)
                    }
                }
                .environment(\.layoutDirection, lang.direction)
                .preferredColorScheme(.dark)
            }
        }
        .environment(\.layoutDirection, lang.direction)
        .tint(ui.accent)
        .preferredColorScheme(.dark)
        .onAppear {
            Ads.start()
            update.check()
            #if DEBUG
            openShot()
            #endif
        }
    }

    private func start(_ g: Game) { game = g; showGame = true }

    private func round(_ icon: String, _ label: String, _ s: Sheet) -> some View {
        Button { sheet = s } label: { Image(systemName: icon).font(.system(size: 17, weight: .semibold)).foregroundStyle(theme.ui.text).frame(width: 44, height: 44).background(Circle().fill(theme.ui.panel.opacity(0.82))) }.accessibilityLabel(label)
    }

    private var topRow: some View {
        HStack(spacing: 10) {
            round("gearshape.fill", k("settings"), .settings)
            round("chart.bar.fill", k("stats"), .stats)
            round("book.fill", k("rulesBtn"), .rules)
            Spacer()
            Menu {
                ForEach(AppLang.all, id: \.code) { l in
                    Button { lang.code = l.code } label: { if l.code == lang.code { Label(l.name, systemImage: "checkmark") } else { Text(l.name) } }
                }
            } label: {
                HStack(spacing: 4) { Image(systemName: "globe"); Text(lang.name).fontWeight(.semibold) }
                    .font(.footnote).foregroundStyle(theme.ui.text).padding(.horizontal, 14).frame(minHeight: 44).background(Capsule().fill(theme.ui.panel.opacity(0.82)))
            }
        }
    }

    private var header: some View {
        VStack(spacing: 6) {
            HStack(spacing: 0) { TileView(a: 4, b: 6, unit: 30, flat: true); TileView(a: 6, b: 6, unit: 30); TileView(a: 6, b: 1, unit: 30, flat: true) }.environment(\.layoutDirection, .leftToRight)
            Text(k("title")).font(.system(size: 36, weight: .black, design: .rounded)).foregroundStyle(theme.ui.text).shadow(color: .black.opacity(0.4), radius: 3, y: 2)
            Text(k("subtitle")).font(.footnote.weight(.semibold)).foregroundStyle(theme.ui.accent).multilineTextAlignment(.center)
        }
    }

    #if DEBUG
    /// Opens a screen for the pictures made by the GitHub build ("-shot kozel_en_suzani"); not in the App Store build.
    private func openShot() {
        guard let name = Shots.name else { return }
        if name == "switch" {  // the language changes while the screen is open
            lang.code = "ru"
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { lang.code = Shots.lang }
            return
        }
        lang.code = Shots.lang
        theme.cloth = Shots.theme
        options = Store.Options(); options.level = 3
        if let v = Variant(rawValue: name) { options.variant = v; options.players = v == .draw ? 3 : 2; if v == .fives { theme.tiles = "color" }; let g = Game(options); g.demo(); start(g); return }
        sheet = Sheet(rawValue: name)
    }
    #endif
}
