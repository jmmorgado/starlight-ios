//
//  StarlightRoot.swift
//  Starlight
//

import SwiftUI
import UIKit
import Network
import GameController
import Security

// MARK: - Root

enum StarlightTab: String, CaseIterable {
    case home, library, settings, search

    var title: String {
        switch self {
        case .home: return "Home"
        case .library: return "Library"
        case .settings: return "Settings"
        case .search: return "Search"
        }
    }

    var symbol: String {
        switch self {
        case .home: return "house.fill"
        case .library: return "square.grid.2x2.fill"
        case .settings: return "gearshape.fill"
        case .search: return "magnifyingglass"
        }
    }

    /// Controller focus space for the tab
    var focusScope: String {
        switch self {
        case .home: return "main"
        case .library: return "library"
        case .settings: return "settings"
        case .search: return "search"
        }
    }

    /// The tabs shown in the tab bar (Search is the separate round button at the bottom trailing edge)
    static let barTabs: [StarlightTab] = [.home, .library, .settings]
}

struct HomeRootView: View {
    @ObservedObject var model: HomeModel
    @ObservedObject private var pro = ProStore.shared

    var body: some View {
        ZStack(alignment: .topLeading) {
            tabs

            if model.pcExpanded {
                PCDropdown(model: model)
            }

            if let game = model.gameMenu {
                GameActionPanel(model: model, game: game)
            }

            // First launch: the setup guide covers the app until it's finished or skipped
            if model.onboardingVisible {
                OnboardingView(model: model)
                    .transition(.opacity)
                    .zIndex(10)
            }
        }
        .onPreferenceChange(FocusFrameKey.self) { entries in
            GameFocus.shared.entries = entries
        }
        .tint(SL.accent)
        .preferredColorScheme(.dark)
        .sheet(item: $model.editingGame) { game in
            ArtworkEditorView(model: model, game: game)
                .preferredColorScheme(.dark)
        }
        // Something that needs Pro was chosen without it (or Settings › Starlight Pro)
        .sheet(item: $pro.offer) { offer in
            ProView(feature: offer.feature)
                .tint(SL.accent)
                .preferredColorScheme(.dark)
        }
    }

    /// System tab bar (Liquid Glass on iOS 26). The Search tab is the round button at the bottom right
    /// that expands into the search field. L1 / R1 change the selection.
    @ViewBuilder
    private var tabs: some View {
        if #available(iOS 18.0, *) {
            TabView(selection: $model.tab) {
                // First in the sidebar, like the Apple TV app (the tab bar keeps it at the end)
                Tab(value: StarlightTab.search, role: .search) {
                    StarlightStack { NativeSearchScreen(model: model).modifier(TabBarAutoHideVisibility()) }
                        .environment(\.focusTabScope, "search")
                }
                Tab(StarlightTab.home.title, systemImage: StarlightTab.home.symbol, value: StarlightTab.home) {
                    StarlightStack { HomeTab(model: model).starlightToolbar(model).modifier(TabBarAutoHideVisibility()) }
                }
                Tab(StarlightTab.library.title, systemImage: StarlightTab.library.symbol, value: StarlightTab.library) {
                    StarlightStack {
                        LibraryTab(model: model)
                            .modifier(FadingTabTitle(title: "Library"))
                            .starlightToolbar(model)
                            .modifier(TabBarAutoHideVisibility())
                    }
                    .environment(\.focusTabScope, "library")
                }
                Tab(StarlightTab.settings.title, systemImage: StarlightTab.settings.symbol, value: StarlightTab.settings) {
                    SettingsTab(model: model)
                }
            }
            // iPad: tab bar on top with the button that turns it into a sidebar (like the Apple TV app);
            // iPhone: the usual tab bar
            .tabViewStyle(.sidebarAdaptable)
            // The sidebar's own section for the PCs (in the tab bar layout they're in the PC menu)
            .tabViewSidebarFooter {
                SidebarPCSection(model: model)
            }
            .modifier(TabBarMinimizeOnScroll())
        } else {
            TabView(selection: $model.tab) {
                StarlightStack { HomeTab(model: model).starlightToolbar(model) }
                    .tabItem { Label(StarlightTab.home.title, systemImage: StarlightTab.home.symbol) }
                    .tag(StarlightTab.home)
                StarlightStack {
                    LibraryTab(model: model)
                        .navigationTitle("Library")
                        .starlightToolbar(model)
                }
                .environment(\.focusTabScope, "library")
                .tabItem { Label(StarlightTab.library.title, systemImage: StarlightTab.library.symbol) }
                .tag(StarlightTab.library)
                SettingsTab(model: model)
                    .tabItem { Label(StarlightTab.settings.title, systemImage: StarlightTab.settings.symbol) }
                    .tag(StarlightTab.settings)
                StarlightStack { NativeSearchScreen(model: model) }
                    .environment(\.focusTabScope, "search")
                    .tabItem { Label(StarlightTab.search.title, systemImage: StarlightTab.search.symbol) }
                    .tag(StarlightTab.search)
            }
        }
    }
}

/// iOS 26: the tab bar shrinks to the selected tab's icon while scrolling down, like Photos
struct TabBarMinimizeOnScroll: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.tabBarMinimizeBehavior(.onScrollDown)
        } else {
            content
        }
    }
}

/// iPad: the tab bar on top slides away while you scroll down a tab and comes back when you
/// scroll up or reach the top, leaving the tab's title in the glass navigation bar (as on iPhone)
final class TabBarAutoHide: ObservableObject {
    static let shared = TabBarAutoHide()
    @Published private(set) var hidden = false
    /// 0 at the top → 1 after the first 60 pt: the tab's title fades in while the tab bar is still there
    @Published private(set) var titleProgress: Double = 0
    private var lastOffset: CGFloat = 0
    /// The tab bar only goes once the title is fully in
    private static let hideAfter: CGFloat = 120

    func update(offset: CGFloat) {
        guard UIDevice.current.userInterfaceIdiom == .pad else { return }
        let progress = (min(1, max(0, Double(offset - 8) / 60)) * 20).rounded() / 20
        if progress != titleProgress { titleProgress = progress }
        let delta = offset - lastOffset
        lastOffset = offset
        if offset < Self.hideAfter {
            set(false)
        } else if delta > 6 {
            set(true)
        } else if delta < -12 {
            set(false)
        }
    }

    func reset() {
        lastOffset = 0
        titleProgress = 0
        set(false)
    }

    private func set(_ value: Bool) {
        guard hidden != value else { return }
        withAnimation(.easeInOut(duration: 0.25)) { hidden = value }
    }
}

/// Feeds a tab's scroll position to TabBarAutoHide (iOS 18+)
struct TabBarAutoHideScroll: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.onScrollGeometryChange(for: CGFloat.self) { geo in
                geo.contentOffset.y + geo.contentInsets.top
            } action: { _, offset in
                TabBarAutoHide.shared.update(offset: offset)
            }
        } else {
            content
        }
    }
}

/// Hides the tab bar while TabBarAutoHide says so (applied inside each tab's navigation stack)
struct TabBarAutoHideVisibility: ViewModifier {
    @ObservedObject private var state = TabBarAutoHide.shared

    func body(content: Content) -> some View {
        SidebarAware { sidebar in
            if !sidebar {
                content.toolbar(state.hidden ? .hidden : .visible, for: .tabBar)
            } else {
                content
            }
        }
    }
}

/// iPad: as you scroll the glass bar comes in under the tab bar; once the tab bar has gone,
/// the tab's title fades in on the glass. iPhone: the usual title.
struct FadingTabTitle: ViewModifier {
    let title: String
    @ObservedObject private var state = TabBarAutoHide.shared

    func body(content: Content) -> some View {
        if UIDevice.current.userInterfaceIdiom == .pad {
            content
                .navigationTitle(title)
                .toolbar {
                    ToolbarItem(placement: .principal) {
                        PadTabTitle(title: title)
                    }
                }
        } else {
            content
                .navigationTitle(title)
                .modifier(PhoneTitle(title: title))
        }
    }
}

/// iPhone: the screen's title on the left when upright (plain text, no glass bubble), centred in landscape
struct PhoneTitle: ViewModifier {
    let title: String
    var opacity: Double = 1
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    private var upright: Bool { verticalSizeClass == .regular }

    private var leadingTitle: some View {
        Text(upright ? title : "")
            .font(.headline)
            .lineLimit(1)
            .fixedSize()
            .opacity(opacity)
            .accessibilityHidden(!upright || opacity == 0)
    }

    // Takes the centre slot, so the system doesn't draw the title a second time
    private var centreTitle: some View {
        Text(title)
            .font(.headline)
            .opacity(upright ? 0 : opacity)
            .accessibilityHidden(upright || opacity == 0)
    }

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.toolbar {
                // iOS 26 puts every bar item in a glass bubble: not the title
                ToolbarItem(placement: .navigationBarLeading) { leadingTitle }
                    .sharedBackgroundVisibility(.hidden)
                ToolbarItem(placement: .principal) { centreTitle }
            }
        } else {
            content.toolbar {
                ToolbarItem(placement: .navigationBarLeading) { leadingTitle }
                ToolbarItem(placement: .principal) { centreTitle }
            }
        }
    }
}

/// The iPad title: hidden while the tab bar shows, fades in just after it goes
struct PadTabTitle: View {
    let title: String
    @ObservedObject private var state = TabBarAutoHide.shared

    var body: some View {
        // With the sidebar showing, it already says where you are: no title on top
        SidebarAware { sidebar in
            titleText.opacity(sidebar ? 0 : 1)
        }
    }

    private var titleText: some View {
        Text(title)
            .font(.headline)
            .opacity(state.hidden ? 1 : 0)
            .animation(state.hidden ? .easeInOut(duration: 0.45).delay(0.2) : .easeOut(duration: 0.15), value: state.hidden)
            .accessibilityHidden(!state.hidden)
    }
}

/// The navigation stack of each tab (needed for the iOS 26 toolbar and search behaviour)
struct StarlightStack<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        NavigationStack { content() }
    }
}

extension View {
    /// PC button and status together on the trailing side of the system navigation bar.
    /// On iOS 26 the system draws both as Liquid Glass and the PC menu opens with the native morph.
    func starlightToolbar(_ model: HomeModel) -> some View {
        self
            .navigationBarTitleDisplayMode(.inline)
            .modifier(StarlightTrailingItems(model: model))
    }

    func starlightStatusToolbar() -> some View {
        self.toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                StatusCluster()
            }
        }
    }
}

/// Search with the system search field (focus follows △ on the controller)
struct NativeSearchScreen: View {
    @ObservedObject var model: HomeModel

    var body: some View {
        if #available(iOS 18.0, *) {
            FocusedSearch(model: model)
        } else {
            SearchTab(model: model)
                .navigationTitle("Search")
                .starlightToolbar(model)
                .searchable(text: $model.searchQuery, prompt: "Search game")
                .onSubmit(of: .search) { RecentSearches.add(model.searchQuery) }
        }
    }
}

@available(iOS 18.0, *)
private struct FocusedSearch: View {
    @ObservedObject var model: HomeModel
    @FocusState private var focused: Bool
    private var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    var body: some View {
        SearchTab(model: model)
            .modifier(FadingTabTitle(title: "Search"))
            .starlightToolbar(model)
            // iPad: the field always open at the top (the tab bar's magnifier is the way in, so no second
            // magnifier in the toolbar). iPhone: the system's search tab field, as before
            .searchable(text: $model.searchQuery, placement: isPad ? .navigationBarDrawer(displayMode: .always) : .automatic,
                        prompt: "Search game")
            .onSubmit(of: .search) { RecentSearches.add(model.searchQuery) }
            .searchFocused($focused)
            .onAppear {
                focused = model.searchFieldFocused
                // Straight into typing when the tab opens (the field appears a moment after the tab)
                if isPad {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        if model.tab == .search { focused = true }
                    }
                }
            }
            .onChange(of: model.searchFieldFocused) { _, value in
                if focused != value { focused = value }
            }
            .onChange(of: focused) { _, value in
                if model.searchFieldFocused != value { model.searchFieldFocused = value }
            }
    }
}

/// iPad: whether the tab view currently shows the sidebar (iOS 18+)
/// iPad: the sidebar's width as the Home and game page lay themselves out with it. The system hands a new width over
/// at once (and rebuilds the tab's views when switching), so the layout would jump; this follows it with an animation,
/// kept across rebuilds, so the art shrinks and the text slides over in step with the sidebar, like the Apple TV app
final class SidebarInset: ObservableObject {
    static let shared = SidebarInset()
    /// Close to the sidebar's own slide
    static let animation = Animation.spring(response: 0.45, dampingFraction: 1)
    @Published private(set) var value: CGFloat = 0
    private var target: CGFloat?
    /// The sidebar's width, learnt from views that see it showing
    private var width: CGFloat = 0

    /// Whether the sidebar shows, and its measured right edge when known (the probe reads both from UIKit)
    func set(visible: Bool, measured: CGFloat?) {
        if let measured = measured, measured > 100 { width = measured.rounded() }
        // Until it has been measured: about the sidebar's usual width
        follow(visible ? (width > 0 ? width : 300) : 0)
    }

    private func follow(_ new: CGFloat) {
        let new = max(0, new.rounded())
        guard new != target else { return }
        let first = target == nil
        target = new
        if first {
            value = new
        } else {
            withAnimation(Self.animation) { value = new }
        }
    }
}

/// Feeds SidebarInset on iPad. The views that draw edge to edge (Home, the game page) don't get the sidebar as a safe
/// area, so a UIKit probe asks the tab bar controller whether the sidebar shows and measures the sidebar itself
struct FollowSidebarInset: ViewModifier {
    let leading: CGFloat

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *), UIDevice.current.userInterfaceIdiom == .pad {
            SidebarAware { sidebar in
                content.background(SidebarProbe(hint: sidebar, leading: leading).allowsHitTesting(false))
            }
        } else {
            content
        }
    }
}

@available(iOS 18.0, *)
private struct SidebarProbe: UIViewRepresentable {
    /// SwiftUI's placement: a change triggers a check, and it's the fallback when UIKit can't be read
    let hint: Bool
    let leading: CGFloat

    func makeUIView(context: Context) -> ProbeView {
        let view = ProbeView()
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        return view
    }

    func updateUIView(_ view: ProbeView, context: Context) {
        view.hint = hint
        view.leading = leading
        view.scheduleChecks()
    }

    final class ProbeView: UIView {
        var hint = false
        var leading: CGFloat = 0

        override func didMoveToWindow() {
            super.didMoveToWindow()
            scheduleChecks()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            scheduleChecks()
        }

        override func safeAreaInsetsDidChange() {
            super.safeAreaInsetsDidChange()
            scheduleChecks()
        }

        /// Now, and again while the system's own transition settles
        func scheduleChecks() {
            for delay in [0.0, 0.08, 0.3, 0.6] {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in self?.check() }
            }
        }

        private func check() {
            guard let window = window else { return }
            guard let tabs = tabBarController(in: window) else {
                SidebarInset.shared.set(visible: hint, measured: hint ? max(leading, safeAreaInsets.left) : nil)
                return
            }
            let visible = !tabs.sidebar.isHidden
            var measured: CGFloat?
            if visible {
                if let frame = sidebarFrame(in: tabs.view, window: window), frame.minX > -1 {
                    measured = frame.maxX
                } else if max(leading, safeAreaInsets.left) > 100 {
                    measured = max(leading, safeAreaInsets.left)
                }
            }
            SidebarInset.shared.set(visible: visible, measured: measured)
        }

        private func tabBarController(in window: UIWindow) -> UITabBarController? {
            var responder: UIResponder? = self
            while let current = responder {
                if let tabs = current as? UITabBarController { return tabs }
                responder = current.next
            }
            return find(window.rootViewController)
        }

        private func find(_ controller: UIViewController?) -> UITabBarController? {
            guard let controller = controller else { return nil }
            if let tabs = controller as? UITabBarController { return tabs }
            for child in controller.children {
                if let tabs = find(child) { return tabs }
            }
            return nil
        }

        /// The sidebar's frame in the window: the tallest visible view named like a sidebar
        private func sidebarFrame(in root: UIView, window: UIWindow) -> CGRect? {
            var best: CGRect?
            func walk(_ view: UIView, depth: Int) {
                guard depth < 14, !view.isHidden, view.alpha > 0.01 else { return }
                if String(describing: type(of: view)).localizedCaseInsensitiveContains("sidebar") {
                    let frame = view.convert(view.bounds, to: window)
                    if frame.width > 150, frame.width < 600, frame.height > window.bounds.height * 0.5 {
                        if best == nil || frame.width > best!.width { best = frame }
                        return
                    }
                }
                for subview in view.subviews { walk(subview, depth: depth + 1) }
            }
            walk(root, depth: 0)
            return best
        }
    }
}

struct SidebarAware<Content: View>: View {
    @ViewBuilder let content: (Bool) -> Content

    var body: some View {
        // Only the iPad has the sidebar: on iPhone nothing is read or switched (a placement reported mid-transition
        // must not rebuild the tab's stack or bring a closed game page back)
        if UIDevice.current.userInterfaceIdiom != .pad {
            content(false)
        } else if #available(iOS 18.0, *) {
            SidebarReader(content: content)
        } else {
            content(false)
        }
    }
}

@available(iOS 18.0, *)
private struct SidebarReader<Content: View>: View {
    @Environment(\.tabBarPlacement) private var placement
    let content: (Bool) -> Content

    var body: some View {
        content(placement == .sidebar)
            .onAppear { SidebarLayoutSwitch.shared.observe(sidebar: placement == .sidebar) }
            .onChange(of: placement == .sidebar) { _, new in SidebarLayoutSwitch.shared.observe(sidebar: new) }
    }
}

/// The trailing side of the navigation bar: the trailer's sound button (only while a trailer plays) and the PC button.
/// iOS 26: two Liquid Glass shapes, sound on the left, kept apart by a fixed spacer, so the PC capsule never moves
/// or changes width when a trailer starts or ends. Earlier versions: one group, sound first.
struct StarlightTrailingItems: ViewModifier {
    @ObservedObject var model: HomeModel
    @ObservedObject private var trailer = HomeTrailerState.shared

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.toolbar {
                if trailer.playing {
                    ToolbarItem(placement: .topBarTrailing) {
                        TrailerMuteButton()
                    }
                    ToolbarSpacer(.fixed, placement: .topBarTrailing)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    TopBarStatus(model: model)
                }
            }
        } else {
            content.toolbar {
                ToolbarItemGroup(placement: .navigationBarTrailing) {
                    TrailerMuteButton()
                    TopBarStatus(model: model)
                }
            }
        }
    }
}

/// Top-right capsule: the PC button, or, with the sidebar showing (the PCs are in it),
/// just the time, controller, network and battery
struct TopBarStatus: View {
    @ObservedObject var model: HomeModel

    var body: some View {
        SidebarAware { sidebar in
            if sidebar {
                StatusIcons()
                    .padding(.horizontal, 6)
            } else {
                PCToolbarButton(model: model)
            }
        }
    }
}

/// The sidebar's PCs section: everything the PC button offers in the tab bar layout. Your PCs with their state
/// (tap to switch), the chosen PC's Wake / Refresh Games right under it, the PCs on the network ready to pair,
/// and Add PC by Address.
struct SidebarPCSection: View {
    @ObservedObject var model: HomeModel

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            heading("PCs")
            ForEach(model.pairedHosts) { host in
                hostRow(host)
                if host.id == model.selectedHost {
                    hostActions(host)
                }
            }
            if !model.networkHosts.isEmpty {
                heading("On Your Network")
                ForEach(model.networkHosts) { host in
                    networkRow(host)
                }
            }
            row(title: "Add PC by Address…", symbol: "plus", tint: SL.accent) {
                model.command("addHost")
            }
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func heading(_ title: String) -> some View {
        Text(title)
            .slFont(17, weight: .semibold)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 12)
            .padding(.top, 18)
            .padding(.bottom, 6)
    }

    private func hostRow(_ host: HostItem) -> some View {
        Button {
            model.onSelectHost?(host.id)
        } label: {
            HStack(spacing: 12) {
                ZStack(alignment: .bottomTrailing) {
                    PCStatusSymbol(busy: host.busy)
                        .foregroundStyle(SL.accent)
                    if !host.busy {
                        Circle()
                            .fill(host.online ? SL.statusOnline : SL.labelSecondary)
                            .frame(width: 8, height: 8)
                            .overlay(Circle().stroke(.black.opacity(0.6), lineWidth: 1.5))
                            .offset(x: 3, y: 2)
                    }
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(host.name)
                        .slFont(17)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(host.busy ? "Connecting…" : (host.online ? "Online" : "Offline"))
                        .slFont(12)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 4)
                if host.id == model.selectedHost {
                    Image(systemName: "checkmark")
                        .slFont(13, weight: .bold)
                        .foregroundStyle(SL.accent)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu { hostMenu(host) }
        .accessibilityLabel("\(host.name), \(host.busy ? "connecting" : (host.online ? "online" : "offline"))")
        .accessibilityAddTraits(host.id == model.selectedHost ? .isSelected : [])
    }

    /// The chosen PC's actions, indented under it: Wake while it's off, Refresh Games while it's on
    @ViewBuilder
    private func hostActions(_ host: HostItem) -> some View {
        Group {
            if !host.online {
                row(title: "Wake \(host.name)", symbol: "power", tint: .primary) { model.hostAction("wake", host) }
                    .disabled(host.busy)
            } else {
                row(title: "Refresh Games", symbol: "arrow.clockwise", tint: .primary) { model.hostAction("refresh", host) }
                    .disabled(host.refreshing)
            }
        }
        .padding(.leading, 30)
    }

    /// Another paired PC: the same actions in its context menu
    @ViewBuilder
    private func hostMenu(_ host: HostItem) -> some View {
        if !host.online {
            Button { model.hostAction("wake", host) } label: {
                Label("Wake \(host.name)", systemImage: "power")
            }
        } else {
            Button { model.hostAction("refresh", host) } label: {
                Label("Refresh Games", systemImage: "arrow.clockwise")
            }
        }
    }

    /// A PC found on the network that isn't paired: Pair starts pairing (the PIN shows as usual)
    private func networkRow(_ host: HostItem) -> some View {
        HStack(spacing: 12) {
            ZStack(alignment: .bottomTrailing) {
                PCStatusSymbol(busy: host.busy)
                    .foregroundStyle(SL.accent)
                Circle()
                    .fill(SL.statusWarn)
                    .frame(width: 8, height: 8)
                    .overlay(Circle().stroke(.black.opacity(0.6), lineWidth: 1.5))
                    .offset(x: 3, y: 2)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(host.name)
                    .slFont(17)
                    .lineLimit(1)
                Text("Not paired")
                    .slFont(12)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            Button("Pair") { model.onSelectHost?(host.id) }
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                .controlSize(.small)
                .tint(SL.accent)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(host.name), not paired")
        .accessibilityAction(named: "Pair") { model.onSelectHost?(host.id) }
    }

    private func row(title: String, symbol: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .slFont(17)
                .foregroundStyle(tint)
                .lineLimit(2)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// The PC, or (while connecting / waking it in the background) a native animated symbol in its place
struct PCStatusSymbol: View {
    let busy: Bool

    var body: some View {
        Group {
            if busy {
                if #available(iOS 18.0, *) {
                    Image(systemName: "arrow.trianglehead.2.clockwise")
                        .symbolEffect(.rotate, options: .repeating)
                } else {
                    ProgressView()
                        .controlSize(.small)
                        .tint(.white)
                }
            } else {
                Image(systemName: "desktopcomputer")
            }
        }
        .slFont(16, weight: .semibold)
        .frame(width: 22, height: 20)
        .transition(.opacity)
        .animation(.easeInOut(duration: 0.25), value: busy)
        .accessibilityLabel(busy ? "Connecting to your PC" : "PC")
    }
}

/// The PC button's icon: the PC with its status dot; while connecting or waking, the rotating symbol;
/// right after it connects, a green check that turns back into the PC with its green dot (about 1.5 s).
/// Opening the app with the PC already online shows no animation. Reduce Motion: no rotation, cross-fades.
struct PCPillIcon: View {
    let busy: Bool
    let online: Bool
    let hasHost: Bool
    let statusColor: Color
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var wasBusy = false
    @State private var celebrating = false
    @State private var bounces = 0

    private var symbolName: String {
        if busy { return "arrow.trianglehead.2.clockwise" }
        return celebrating ? "checkmark.circle.fill" : "desktopcomputer"
    }

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            symbol
            if hasHost && !busy && !celebrating {
                Circle()
                    .fill(statusColor)
                    .frame(width: 8, height: 8)
                    .overlay(Circle().stroke(.black.opacity(0.6), lineWidth: 1.5))
                    .offset(x: 3, y: 2)
                    .transition(reduceMotion ? .opacity : .scale(scale: 0.2).combined(with: .opacity))
            }
        }
        .frame(width: 20, height: 18)
        .animation(.spring(response: 0.35, dampingFraction: 0.7), value: celebrating)
        .animation(.easeInOut(duration: 0.25), value: busy)
        .onAppear { wasBusy = busy }
        .onChange(of: busy) { _, nowBusy in
            if wasBusy && !nowBusy && online { celebrate() }
            wasBusy = nowBusy
        }
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private var symbol: some View {
        if busy && !Self.rotatingSymbolAvailable {
            ProgressView()
                .controlSize(.small)
                .tint(.white)
        } else {
            Image(systemName: symbolName)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(celebrating ? SL.statusOnline : Color.white)
                .modifier(PCSymbolEffects(busy: busy, bounces: bounces, reduceMotion: reduceMotion))
        }
    }

    /// arrow.trianglehead.2.clockwise and its rotation need iOS 18; earlier versions show a spinner instead
    private static var rotatingSymbolAvailable: Bool {
        if #available(iOS 18.0, *) { return true }
        return false
    }

    private func celebrate() {
        celebrating = true
        bounces += 1
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.1) {
            celebrating = false
        }
    }
}

/// Native symbol animations for the PC icon: rotate while connecting (iOS 18), morph between symbols and a
/// bounce on the check (iOS 17)
private struct PCSymbolEffects: ViewModifier {
    let busy: Bool
    let bounces: Int
    let reduceMotion: Bool

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content
                .contentTransition(reduceMotion ? .opacity : .symbolEffect(.replace))
                .symbolEffect(.rotate, options: .repeating, isActive: busy && !reduceMotion)
                .symbolEffect(.bounce, value: bounces)
        } else {
            content
                .contentTransition(reduceMotion ? .opacity : .symbolEffect(.replace))
                .symbolEffect(.bounce, value: bounces)
        }
    }
}

/// The PC button in the navigation bar: a native menu (opens with the system animation).
/// With a controller connected it shows □, and □ opens the navigable PC panel (system menus can't be driven by a controller).
struct PCToolbarButton: View {
    @ObservedObject var model: HomeModel
    @ObservedObject private var device = DeviceStatus.shared

    var body: some View {
        // Always the system menu on touch; □ on the controller opens the navigable PC panel
        Group {
            Menu {
                if !model.pairedHosts.isEmpty {
                    Section(model.currentHost.map { "Connected to \($0.name)" } ?? "Your PCs") {
                        ForEach(model.pairedHosts) { host in
                            Button { model.onSelectHost?(host.id) } label: {
                                Label(host.name + (host.online ? "" : " · offline"),
                                      systemImage: host.id == model.selectedHost ? "checkmark" : "desktopcomputer")
                            }
                        }
                    }
                }
                if !model.networkHosts.isEmpty {
                    Section("On Your Network") {
                        ForEach(model.networkHosts) { host in
                            Button { model.onSelectHost?(host.id) } label: {
                                Label("\(host.name) · pair", systemImage: "link")
                            }
                        }
                    }
                }
                Section {
                    if let host = model.currentHost, host.paired, !host.online {
                        Button { model.hostAction("wake", host) } label: {
                            Label("Wake \(host.name)", systemImage: "power")
                        }
                    }
                    if let host = model.currentHost, host.paired {
                        Button { model.hostAction("refresh", host) } label: {
                            Label("Refresh Games", systemImage: "arrow.clockwise")
                        }
                    }
                    Button { model.command("addHost") } label: {
                        Label("Add PC by Address…", systemImage: "plus")
                    }
                }
            } label: {
                label
            }
            .accessibilityLabel(accessibility)
        }
    }

    /// Just the PC: its icon with the status dot, its name and, with a controller connected, the button that opens
    /// the navigable PC panel (□ / X / Y by controller). No chevron, clock, network or battery.
    private var label: some View {
        HStack(spacing: 8) {
            PCPillIcon(busy: model.currentHost?.busy ?? false,
                       online: model.currentHost?.online ?? false,
                       hasHost: model.currentHost != nil,
                       statusColor: statusColor)
            // Bar text, like the tab bar's labels: a fixed size that doesn't grow with Dynamic Type
            // (bars use the Large Content Viewer instead, below)
            Text(model.currentHost?.name ?? "Choose a PC")
                .font(.system(size: 13, weight: .medium))
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: 170)
            if device.controllerConnected {
                Image(systemName: PadGlyph.pc)
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .transition(.opacity)
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 4)
        .animation(.easeInOut(duration: 0.2), value: device.controllerConnected)
        // Long-press with a large text size shows the name enlarged, like the tab bar
        .accessibilityShowsLargeContentViewer {
            Label(model.currentHost?.name ?? "Choose a PC", systemImage: "desktopcomputer")
        }
    }

    private var statusColor: Color {
        guard let host = model.currentHost else { return SL.labelSecondary }
        if !host.paired { return SL.statusWarn }
        return host.online ? SL.statusOnline : SL.labelSecondary
    }

    private var accessibility: String {
        guard let host = model.currentHost else { return "Choose a PC" }
        if host.busy { return "PC \(host.name), connecting" }
        return "PC \(host.name), " + (!host.paired ? "not paired" : (host.online ? "online" : "offline"))
    }
}
