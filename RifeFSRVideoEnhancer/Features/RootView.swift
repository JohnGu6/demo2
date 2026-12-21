import SwiftUI

enum DockTab: String, CaseIterable, Identifiable {
    case workbench, queue, qc, history, settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .workbench: return "处理"
        case .queue: return "队列"
        case .qc: return "体检"
        case .history: return "历史"
        case .settings: return "设置"
        }
    }

    var icon: String {
        switch self {
        case .workbench: return "wand.and.stars"
        case .queue: return "square.stack.3d.up"
        case .qc: return "checkmark.seal"
        case .history: return "clock.arrow.circlepath"
        case .settings: return "slider.horizontal.3"
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var store: AppStore
    @State private var tab: DockTab = .workbench
    @State private var toast: String?

    var body: some View {
        ZStack(alignment: .bottom) {
            ScreenBackground()

            Group {
                switch tab {
                case .workbench: WorkbenchView()
                case .queue: QueueView()
                case .qc: QCView()
                case .history: HistoryView()
                case .settings: SettingsView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            DockBar(selection: $tab, badge: store.waitingCount)
        }
        .preferredColorScheme(store.settings.appearance.colorScheme)
        .sheet(isPresented: $store.showProcessing) {
            ProcessingView()
                .environmentObject(store)
                .presentationDragIndicator(.visible)
        }
        .overlay(alignment: .top) {
            if let toast {
                Text(toast)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(Ink.primary)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(Capsule().fill(.ultraThinMaterial))
                    .overlay(Capsule().strokeBorder(Ink.hairline(.light), lineWidth: 1))
                    .shadow(color: .black.opacity(0.12), radius: 12, y: 6)
                    .padding(.top, 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .onChange(of: store.banner) { newValue in
            guard let newValue else { return }
            withAnimation(.spring(response: 0.32, dampingFraction: 0.8)) { toast = newValue }
            store.banner = nil
            Task {
                try? await Task.sleep(nanoseconds: 2_200_000_000)
                withAnimation(.easeOut(duration: 0.2)) {
                    if toast == newValue { toast = nil }
                }
            }
        }
    }
}

// MARK: - 胶囊底栏

struct DockBar: View {
    @Binding var selection: DockTab
    var badge: Int
    @Environment(\.colorScheme) private var scheme
    @Namespace private var ns

    var body: some View {
        HStack(spacing: 2) {
            ForEach(DockTab.allCases) { item in
                let on = item == selection
                Button {
                    withAnimation(.spring(response: 0.34, dampingFraction: 0.84)) { selection = item }
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: item.icon)
                            .font(.system(size: 16, weight: .semibold))
                        Text(item.title)
                            .font(.system(size: 10, weight: .semibold))
                    }
                    .foregroundColor(on ? .white : Ink.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background {
                        if on {
                            Capsule()
                                .fill(Ink.brandFlat)
                                .matchedGeometryEffect(id: "dock", in: ns)
                                .shadow(color: Ink.violet.opacity(0.38), radius: 10, x: 0, y: 5)
                        }
                    }
                    .overlay(alignment: .topTrailing) {
                        if item == .queue && badge > 0 {
                            Text("\(badge)")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundColor(.white)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1.5)
                                .background(Capsule().fill(Ink.rose))
                                .offset(x: -6, y: 2)
                        }
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(6)
        .background {
            Capsule(style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay {
                    Capsule(style: .continuous)
                        .strokeBorder(Ink.hairline(scheme), lineWidth: 1)
                }
                .shadow(color: .black.opacity(scheme == .dark ? 0.5 : 0.14), radius: 20, x: 0, y: 10)
        }
        .padding(.horizontal, 18)
        .padding(.bottom, 4)
    }
}
