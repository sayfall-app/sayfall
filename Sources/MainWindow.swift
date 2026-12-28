import SwiftUI
import UniformTypeIdentifiers

/// Which page the one window shows. Its content belongs to the models, so nothing stops when it is closed.
final class MainState: ObservableObject {
    enum Page: String { case home, notes, transcribe }
    private let defaults = InputControls.store
    @Published var page: Page { didSet { defaults.set(page.rawValue, forKey: "mainPage") } }
    /// The choice of the user. A narrow window hides the navigation without changing it.
    @Published var navigation: Bool { didSet { defaults.set(navigation, forKey: "mainNavigation") } }
    /// The column with the days or the files. One choice for both pages.
    @Published var list: Bool { didSet { defaults.set(list, forKey: "mainList") } }
    /// Over the page for one choice.
    @Published var peeks = false
    init() {
        page = Page(rawValue: InputControls.store.string(forKey: "mainPage") ?? "") ?? .home
        navigation = InputControls.store.object(forKey: "mainNavigation") as? Bool ?? true
        list = InputControls.store.object(forKey: "mainList") as? Bool ?? true
    }
}

final class MainWindow: NSObject, NSWindowDelegate {
    /// Adds the shortcuts that an app without a menu bar does not have.
    final class Panel: NSWindow {
        weak var notes: NotesModel?
        weak var state: MainState?
        override func performKeyEquivalent(with event: NSEvent) -> Bool {
            let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
            guard flags == .command, attachedSheet == nil, let notes, let state else { return super.performKeyEquivalent(with: event) }
            switch event.charactersIgnoringModifiers?.lowercased() {
            case "w": performClose(nil); return true
            // Not by taking the keyboard from the field, which would count as leaving it.
            case "s" where state.page == .notes: notes.submit(); return true
            case "c" where state.page == .notes && !(firstResponder is NSText):
                guard let index = notes.focused, notes.editing != index, let day = notes.day, day.entries.indices.contains(index) else { break }
                notes.copied(copyText(day.entries[index].body))
                return true
            default: break
            }
            return super.performKeyEquivalent(with: event)
        }
    }
    private let controls: InputControls
    private var notes: NotesModel { controls.notes }
    let state = MainState()
    private(set) var window: Panel?
    private var intro: NSWindow?
    var onRecord: (() -> Void)?
    var onSettings: ((InputControls.Page) -> Void)?

    init(controls: InputControls) { self.controls = controls }

    func make() -> Panel {
        let window = Panel(contentRect: NSRect(x: 0, y: 0, width: 900, height: 600),
                           styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.notes = notes
        window.state = state
        window.isReleasedWhenClosed = false
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.title = "Sayfall"
        window.contentView = NSHostingView(rootView: MainView(controls: controls, state: state, record: { [weak self] in self?.onRecord?() },
            settings: { [weak self] in self?.onSettings?($0) }, go: { [weak self] in self?.go($0) }))
        window.contentMinSize = NSSize(width: 640, height: 420)
        window.setContentSize(NSSize(width: 900, height: 600))
        window.delegate = self
        self.window = window
        return window
    }

    /// Notes ask before they are used for the first time. An open edit is saved before its page goes away.
    func go(_ page: MainState.Page) {
        state.peeks = false
        if page == .notes, !notes.enabled, notes.drafts.isEmpty { offer { [weak self] in self?.show(.notes) }; return }
        guard page != state.page else { return }
        guard state.page == .notes else { state.page = page; return }
        notes.finish { [weak self] done in if done { self?.state.page = page } }
    }
    /// nil: where the user was the last time.
    func show(_ page: MainState.Page? = nil) {
        if page == .notes, !notes.enabled, notes.drafts.isEmpty { go(.notes); return }
        if window == nil { make().center() }
        controls.transcribe.open()
        if state.page == .notes, !notes.enabled, notes.drafts.isEmpty { state.page = .home }
        if window?.isMiniaturized == true { window?.deminiaturize(nil) }
        else if window?.isVisible != true { notes.select(notes.today) }
        if let page { go(page) }
        controls.windowOpen = true
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
    /// Notes were turned off. Everything else goes on.
    func leaveNotes() {
        notes.close()
        if state.page == .notes { state.page = .home }
    }

    // Other programs may have changed the files meanwhile.
    func windowDidBecomeKey(_ notification: Notification) { notes.refresh() }
    func windowWillClose(_ notification: Notification) {
        guard notification.object as? NSWindow === window else { return }
        notes.close()
        controls.windowOpen = false
    }

    /// Nothing is registered or created before the user agrees.
    func offer(_ done: @escaping () -> Void) {
        intro?.close()
        controls.refreshAccess()
        let view = NotesIntro(key: DictationKey.savedNote(InputControls.store).name, trusted: controls.trusted, folder: notes.folder ?? NotesModel.suggested,
            start: { [weak self] folder in
                guard let self, self.notes.enable(folder) else { return false }
                self.intro?.close()
                done()
                return true
            }, cancel: { [weak self] in self?.intro?.close() })
        let host = NSHostingView(rootView: view)
        let window = NSWindow(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.title = L("Sayfall 笔记")
        window.contentView = host
        window.setContentSize(host.fittingSize)
        window.center()
        intro = window
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }
}

struct MainView: View {
    @ObservedObject var controls: InputControls
    @ObservedObject var state: MainState
    let record: () -> Void
    let settings: (InputControls.Page) -> Void
    let go: (MainState.Page) -> Void
    static let wide: CGFloat = 860, bar: CGFloat = 176

    var body: some View {
        GeometryReader { space in
            let wide = space.size.width >= Self.wide, beside = wide && state.navigation, shown = beside || state.peeks
            ZStack(alignment: .topLeading) {
                HStack(spacing: 0) {
                    if beside {
                        Navigation(controls: controls, model: controls.transcribe, page: state.page, settings: settings, go: go).frame(width: Self.bar)
                        Divider()
                    }
                    page(beside ? 10 : 112).frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                if state.peeks, !beside {
                    Color.black.opacity(0.001).contentShape(Rectangle()).onTapGesture { state.peeks = false }.accessibilityHidden(true)
                    Navigation(controls: controls, model: controls.transcribe, page: state.page, settings: { state.peeks = false; settings($0) }, go: go)
                        .frame(width: Self.bar).shadow(color: .black.opacity(0.25), radius: 12, x: 3)
                        .onExitCommand { state.peeks = false }
                }
                Button { if beside { state.navigation = false } else if wide { state.navigation = true; state.peeks = false } else { state.peeks.toggle() } } label: {
                    Image(systemName: "sidebar.left").font(.system(size: 14)).foregroundStyle(.secondary).frame(width: 28, height: 24).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityLabel(shown ? L("隐藏导航") : L("显示导航")).help(shown ? L("隐藏导航") : L("显示导航"))
                .padding(.leading, shown ? Self.bar - 38 : 78).padding(.top, 3)
            }
            .onChange(of: wide) { state.peeks = false }
        }
        .ignoresSafeArea()
        .id(controls.interface)
        .frame(minWidth: 640, minHeight: 420)
    }

    /// `inset`: where the buttons of a page begin. Without the navigation, those of the window come first.
    @ViewBuilder private func page(_ inset: CGFloat) -> some View {
        switch state.page {
        case .home: HomeView(add: controls.transcribe.add, settings: settings, go: go)
        case .notes: NotesView(controls: controls, model: controls.notes, record: record, list: $state.list, inset: inset)
        case .transcribe: TranscribeView(controls: controls, model: controls.transcribe, online: controls.online, summaries: controls.summaries, settings: settings, list: $state.list, inset: inset)
        }
    }
}

private struct Navigation: View {
    @ObservedObject var controls: InputControls
    @ObservedObject var model: TranscribeModel
    let page: MainState.Page
    let settings: (InputControls.Page) -> Void
    let go: (MainState.Page) -> Void

    var body: some View {
        VStack(spacing: 3) {
            row(L("首页"), "house", page == .home) { go(.home) }
            row(L("笔记"), "note.text", page == .notes) { go(.notes) }
            row(L("转录音频"), "waveform", page == .transcribe, model.progress.map { "\(Int($0 * 100))%" }) { go(.transcribe) }
            Spacer()
            row(L("设置"), "gearshape", false) { settings(.general) }
        }
        .padding(.horizontal, 8).padding(.top, 44).padding(.bottom, 12)
        .frame(maxHeight: .infinity)
        .background(Color.primary.opacity(0.07)).background(Color(nsColor: .windowBackgroundColor))
    }
    private func row(_ title: String, _ icon: String, _ selected: Bool, _ value: String? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon).frame(width: 18)
                Text(title).lineLimit(2).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if let value { Text(value).font(.system(size: 12)).opacity(0.75).monospacedDigit() }
            }
            .font(.system(size: 13, weight: selected ? .semibold : .regular)).foregroundStyle(selected ? Color.white : Color.primary)
            .padding(.horizontal, 9).padding(.vertical, 4).frame(minHeight: 32)
            .background(selected ? selectedPage : .clear, in: RoundedRectangle(cornerRadius: 7)).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel([title, value].compactMap { $0 }.joined(separator: ", ")).accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Shows or hides the column with the days or the files.
struct ListToggle: View {
    @Binding var shown: Bool
    var body: some View {
        Button { shown.toggle() } label: {
            Image(systemName: "list.bullet").font(.system(size: 14)).foregroundStyle(.secondary).frame(width: 28, height: 24).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel(shown ? L("隐藏列表") : L("显示列表")).help(shown ? L("隐藏列表") : L("显示列表"))
    }
}

/// A field can only be typed in once its column is there.
func reveal(_ list: Binding<Bool>, then: @escaping () -> Void) {
    guard !list.wrappedValue else { then(); return }
    list.wrappedValue = true
    DispatchQueue.main.async(execute: then)
}

struct HomeView: View {
    let add: ([URL]) -> Void
    let settings: (InputControls.Page) -> Void
    let go: (MainState.Page) -> Void
    /// Files are held over the page.
    @State var targeted = false
    @State var several = false

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(L("首页")).font(.system(size: 26, weight: .bold)).accessibilityAddTraits(.isHeader)
            // Longer names go below each other in a narrow window.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 14) { cards }
                VStack(spacing: 10) { cards }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: 860, alignment: .leading)
        .padding(.horizontal, 28).padding(.top, 48).padding(.bottom, 28)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(nsColor: .textBackgroundColor))
        .overlay {
            if targeted {
                VStack(spacing: 12) {
                    Image(systemName: "waveform").font(.system(size: 28)).foregroundStyle(blue).accessibilityHidden(true)
                    Text(several ? L("松开鼠标，转录这些音频") : L("松开鼠标，转录这个音频")).font(.system(size: 16, weight: .semibold)).multilineTextAlignment(.center)
                }
                .padding(20).frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(nsColor: .textBackgroundColor).opacity(0.9), in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(blue, lineWidth: 2))
                .padding(8).allowsHitTesting(false)
            }
        }
        .contentShape(Rectangle())
        .dropDestination(for: URL.self) { urls, _ in
            let files = urls.filter(\.isFileURL)
            guard !files.isEmpty else { return false }
            add(files)
            go(.transcribe)
            return true
        } isTargeted: { on in
            // Only how many there are.
            if on { several = (NSPasteboard(name: .drag).pasteboardItems?.count ?? 1) > 1 }
            targeted = on
        }
    }
    @ViewBuilder private var cards: some View {
        card("mic", L("听写")) { settings(.keys) }
        card("note.text", L("笔记")) { go(.notes) }
        card("waveform", L("转录音频")) { go(.transcribe) }
    }
    private func card(_ icon: String, _ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon).font(.system(size: 18)).foregroundStyle(blue).frame(width: 38, height: 38)
                    .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 9)).accessibilityHidden(true)
                Text(title).font(.system(size: 15, weight: .semibold)).lineLimit(1).fixedSize()
                Spacer(minLength: 0)
            }
            .padding(14).frame(maxWidth: .infinity)
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.primary.opacity(0.13)))
            .contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}
