import SwiftUI

/// The app shell. On iOS 26 the tab bar is Apple's own `TabView`, which brings
/// the system's floating Liquid Glass bar, selection morph and translucency
/// behaviour for free; the analysis capsule floats just above it.
struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    @Environment(\.scenePhase) private var scenePhase
    @State private var addLinkPresented = false
    @State private var tasksPresented = false

    var body: some View {
        @Bindable var model = model
        GeometryReader { _ in
            ZStack {
                AmbientBackdrop(imageURL: model.backdropURL, tokens: AppTokens(brightness: scheme))
                    .animation(.easeOut(duration: 0.6), value: model.backdropURL)

                TabView(selection: $model.tab) {
                    LibraryView(tabBarHeight: 120)
                        .tabItem { Label(AppTab.library.title, systemImage: AppTab.library.symbol) }
                        .tag(AppTab.library)
                    InsightsView()
                        .tabItem { Label(AppTab.insights.title, systemImage: AppTab.insights.symbol) }
                        .tag(AppTab.insights)
                    SettingsView()
                        .tabItem { Label(AppTab.settings.title, systemImage: AppTab.settings.symbol) }
                        .tag(AppTab.settings)
                }
                .tint(AppTokens(brightness: scheme).accent)
                // TabView paints its own opaque page background; the app's
                // backdrop lives behind it, so let it show through.
                .toolbarBackground(.hidden, for: .tabBar)
                .background(.clear)

                // Always in the tree so toggling it never shifts the tab
                // view's slot and restarts its animation.
                VStack {
                    Spacer()
                    AnalysisStatusCapsule { tasksPresented = true }
                        .padding(.horizontal, 16)
                        .padding(.bottom, 66)
                }
                .allowsHitTesting(!model.tasks.tasks.isEmpty)

                // Floats over the page: the library's hero runs underneath it.
                TopToolbar(
                    searchOpen: $model.searchOpen,
                    query: $model.query,
                    showsFilter: model.tab == .library,
                    filtersActive: model.statusFilter != .active || model.sortMode != .newest || !model.platform.isEmpty,
                    filter: { model.filterOpen = true },
                    add: { addLinkPresented = true }
                )
                .frame(maxHeight: .infinity, alignment: .top)
                .padding(.top, 4)
                .zIndex(2)
            }
        }
        .sheet(isPresented: $addLinkPresented) {
            AddLinkSheet { model.tasks.running.count }
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                .presentationCornerRadius(30)
        }
        .sheet(isPresented: $tasksPresented) {
            AnalysisTasksSheet()
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                .presentationCornerRadius(30)
        }
        // Deep links and the task list have no card on screen, so they get the
        // plain full-screen presentation.
        .sheet(item: Binding(get: { model.openDetail }, set: { if $0 == nil { model.openDetail = nil } })) { request in
            DetailSheet(item: request.item, origin: request.origin, onClose: { model.openDetail = nil })
                .presentationDetents([.large])
                .presentationDragIndicator(.hidden)
        }
        .task {
            await model.bootstrap()
        }
        .task {
            // Keep listening for share-extension hand-offs while the app is up.
            while !Task.isCancelled {
                await model.importPendingShares()
                try? await Task.sleep(for: .seconds(2))
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task {
                    await model.importPendingShares()
                    await model.maybeImportClipboard()
                }
            }
        }
    }
}

/// Search stays hidden until asked for, then becomes the page title's
/// companion so the library header does not move around.
struct TopToolbar: View {
    @Binding var searchOpen: Bool
    @Binding var query: String
    /// Filter & sort lives at the leading edge, opposite search and add.
    var showsFilter = false
    var filtersActive = false
    var filter: () -> Void = {}
    var add: () -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 10) {
            if searchOpen {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("搜索标题、摘要或关键词", text: $query)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.search)
                    if !query.isEmpty {
                        Button {
                            query = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary)
                        }
                    }
                    Button {
                        query = ""
                        searchOpen = false
                    } label: {
                        Image(systemName: "chevron.down").font(.footnote.weight(.semibold))
                    }
                }
                .padding(.horizontal, 14)
                .frame(height: 44)
                .liquidGlassCapsule(interactive: true)
                .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .trailing)))
            } else {
                if showsFilter {
                    GlassCircleButton(
                        symbol: "line.3.horizontal.decrease",
                        accessibilityLabel: "筛选与排序",
                        foreground: filtersActive ? AppTokens(brightness: scheme).accent : nil,
                        action: filter
                    )
                    .transition(.opacity)
                }
                Spacer()
                GlassCircleButton(symbol: "magnifyingglass", accessibilityLabel: "搜索收藏") {
                    withAnimation(.spring(response: 0.34, dampingFraction: 0.82)) { searchOpen = true }
                }
                GlassCircleButton(symbol: "plus", accessibilityLabel: "收集链接", action: add)
            }
        }
        .padding(.horizontal, 20)
        .animation(.spring(response: 0.34, dampingFraction: 0.82), value: searchOpen)
    }
}