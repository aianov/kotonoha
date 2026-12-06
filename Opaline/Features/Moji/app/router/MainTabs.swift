import SwiftUI

/// The study tab of Kotonoha: Moji's pages under a row of chips, like YouTube's filters. Which pages exist
/// follows the study language: kana and kanji lessons are for Japanese, word decks and notes are for every language.
struct MainTabs: View {
    private var router: MainTabRouter { .shared }
    @AppStorage(Settings.studyLanguage) private var studyLanguage = "ja"
    @Namespace private var chipSpace

    private var tabs: [MainTab] {
        studyLanguage == "ja" ? [.words, .learn, .practice, .notes, .profile] : [.words, .learn, .practice, .notes]
    }

    private func title(_ tab: MainTab) -> String {
        switch tab {
        case .learn: "Уроки"
        case .practice: "Азбука"
        case .words: "Карточки"
        case .notes: "Записи"
        case .profile: "Прогресс"
        }
    }

    var body: some View {
        let current = tabs.contains(router.currentTab) ? router.currentTab : tabs[0]
        VStack(spacing: 0) {
            chips(current)
            ZStack {
                switch current {
                case .learn: LearnPage()
                case .practice: AlphabetPage()
                case .words: WordsPage()
                case .notes: NotesPage()
                case .profile: ProfilePage()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Color.black.ignoresSafeArea())
        .onAppear { syncScripts() }
        .onChange(of: studyLanguage) { _, _ in
            MojiWordSpeech.shared.language = StudyLanguages.selected
            syncScripts()
            Task { await MojiEngineRuntime.shared.reloadAll() }
        }
    }

    /// Lessons and the alphabet open on a script of the language being studied.
    private func syncScripts() {
        let visible = MojiScript.visible
        if !visible.contains(LearnServicesStore.shared.activeScript) { LearnInteractionsStore.shared.selectScript(visible[0]) }
        if !visible.contains(AlphabetServicesStore.shared.activeScript) { AlphabetInteractionsStore.shared.selectScript(visible[0]) }
    }

    private func chips(_ current: MainTab) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Menu {
                    Picker("Изучаю", selection: $studyLanguage) {
                        ForEach(StudyLanguages.all, id: \.id) { l in Text("\(l.flag) \(l.title)").tag(l.id) }
                    }
                } label: {
                    HStack(spacing: 3) {
                        Text(StudyLanguages.language(studyLanguage).flag).font(.system(size: 20))
                        Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold)).foregroundStyle(.white.opacity(0.6))
                    }
                    .padding(.horizontal, 8)
                    .frame(height: 32)
                    .background(Capsule().fill(Color.white.opacity(0.12)))
                }
                ForEach(tabs, id: \.self) { tab in
                    let on = tab == current
                    Button {
                        withAnimation(.snappy(duration: 0.22)) { router.select(tab) }
                    } label: {
                        Text(title(tab))
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(on ? Color.black : Color.white)
                            .padding(.horizontal, 14)
                            .frame(height: 32)
                            .background {
                                if on {
                                    Capsule().fill(Color.white).matchedGeometryEffect(id: "chip", in: chipSpace)
                                } else {
                                    Capsule().fill(Color.white.opacity(0.12))
                                }
                            }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
        }
        .background(Color.black)
        .sensoryFeedback(.selection, trigger: current)
    }
}

/// Builds the tab for the app's tab bar.
enum StudyTab {
    static let tag = 77

    @MainActor
    static func make() -> UIViewController {
        MojiEngineRuntime.shared.start()
        MojiWordSpeech.shared.language = StudyLanguages.selected
        let host = UIHostingController(rootView: ThemeRootBoundary { RootView() })
        host.view.backgroundColor = .black
        host.tabBarItem = UITabBarItem(title: "Учёба", image: UIImage(systemName: "graduationcap"), tag: tag)
        return host
    }
}
