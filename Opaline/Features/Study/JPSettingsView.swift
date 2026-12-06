import SwiftUI
import Translation

/// Everything about the study layer in one screen: the language to learn, a live preview, sizes, voice.
struct JPSettingsView: View {
    @EnvironmentObject private var session: WatchSession
    @Environment(\.dismiss) private var dismiss
    @AppStorage(Settings.studyEnabled) private var enabled = true
    @AppStorage("jpOriginalContent") private var originalContent = true
    @AppStorage(Settings.showFurigana) private var furigana = true
    @AppStorage(Settings.showRomaji) private var romaji = true
    @AppStorage(Settings.showTranslation) private var translation = true
    @AppStorage(Settings.wordGloss) private var wordGloss = false
    @AppStorage(Settings.subtitleSize) private var size = 24.0
    @AppStorage(Settings.overlaySize) private var overlaySize = 26.0
    @AppStorage(Settings.overlayOpacity) private var overlayOpacity = 0.55
    @AppStorage(Settings.furiganaScale) private var furiganaScale = 0.46
    @AppStorage(Settings.romajiScale) private var romajiScale = 0.5
    @AppStorage(Settings.translationScale) private var translationScale = 0.68
    @AppStorage(Settings.autoPause) private var autoPause = false
    @AppStorage(Settings.dub) private var dub = false
    @AppStorage(Settings.dubMode) private var dubMode = "over"
    @AppStorage(Settings.voiceEngine) private var voiceEngine = "neural"
    @AppStorage(Settings.voiceName) private var voiceName = "ru-RU-SvetlanaNeural"
    @AppStorage(Settings.studyLanguage) private var studyLanguage = "ja"
    @State private var studyVoice = ""
    @AppStorage(Settings.ruRateKey) private var ruRate = 0.52
    @AppStorage(Settings.jaRateKey) private var jaRate = 0.45
    @AppStorage(Settings.voicePitch) private var pitch = 0.0
    @AppStorage(Settings.voiceMaxSpeed) private var maxSpeed = 1.3
    @AppStorage(Settings.lineAnimation) private var lineAnimation = true
    @AppStorage(Settings.lineHaptic) private var lineHaptic = false
    @AppStorage(Settings.voiceVolume) private var voiceVolume = 1.0
    @AppStorage(Settings.videoVolume) private var videoVolume = 1.0
    @AppStorage(Settings.duckLevel) private var duckLevel = 0.25
    @AppStorage(Settings.captionSource) private var captionSource = "youtube"
    @AppStorage(Settings.engineKey) private var engine = TranslationEngine.google.rawValue
    @State private var appleInstalled: Bool?
    @State private var downloadConfig: TranslationSession.Configuration?

    private var language: any StudyLanguage { StudyLanguages.language(studyLanguage) }

    var body: some View {
        Form {
            Section {
                Picker("Изучаю", selection: $studyLanguage) {
                    ForEach(StudyLanguages.all, id: \.id) { l in Text("\(l.flag) \(l.title)").tag(l.id) }
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            } footer: {
                Text("Субтитры, словарь, подсказки над словами и голос переключаются вместе. Если у видео есть субтитры только на другом изучаемом языке, слой сам возьмёт их.")
            }

            Section {
                VStack(alignment: .leading, spacing: 6) {
                    FuriganaLine(line: language.analyze(language.sample), size: size, furigana: furigana, romaji: romaji)
                    if translation {
                        Text(language.sampleTranslation)
                            .font(.system(size: max(14, size * translationScale)))
                            .foregroundStyle(Color.accentColor)
                    }
                }
                .padding(.vertical, 6)
                .id("\(furiganaScale)\(romajiScale)\(translationScale)\(studyLanguage)")
                Toggle("Слой изучения", isOn: $enabled)
            } footer: {
                Text("Так выглядит строка в панели под видео.")
            }

            Section {
                Toggle("YouTube на изучаемом языке", isOn: $originalContent)
            } footer: {
                Text("Названия, даты и просмотры приходят в оригинале, без автоперевода YouTube. Меню приложения остаётся русским, а перевод названий даёт наш слой.")
            }

            Section {
                Toggle(language.rubyTitle, isOn: $furigana)
                Toggle(language.romanTitle, isOn: $romaji)
                Toggle("Русский перевод", isOn: $translation)
                Toggle("Значение каждого слова", isOn: $wordGloss)
            } header: {
                Text("Что показывать")
            } footer: {
                Text("Мелкий перевод у каждого слова. Без фуриганы он встаёт сверху, с фуриганой уходит вниз. Размер подстраивается под ширину слова.")
            }

            Section("Размеры") {
                SliderRow(title: "Текст в панели", value: $size, range: 16...40, step: 1, format: { "\(Int($0))" })
                SliderRow(title: "Текст поверх видео", value: $overlaySize, range: 16...44, step: 1, format: { "\(Int($0))" })
                SliderRow(title: language.id == "ja" ? "Фуригана" : "Ханча", value: $furiganaScale, range: 0.3...0.7, step: 0.02, format: percent)
                SliderRow(title: language.id == "ja" ? "Ромадзи" : "Романизация", value: $romajiScale, range: 0.3...0.8, step: 0.02, format: percent)
                SliderRow(title: "Перевод", value: $translationScale, range: 0.45...1.0, step: 0.02, format: percent)
                SliderRow(title: "Фон под субтитрами", value: $overlayOpacity, range: 0...0.9, step: 0.05, format: percent)
            }

            Section {
                Toggle("Плавная смена фраз", isOn: $lineAnimation)
                Toggle("Вибрация на новой фразе", isOn: $lineHaptic)
            } header: {
                Text("Смена фраз")
            } footer: {
                Text("Новая фраза проявляется из лёгкого размытия за четверть секунды. Вибрация по умолчанию выключена.")
            }

            Section {
                Toggle("Пауза после каждой фразы", isOn: $autoPause)
            } header: {
                Text("Обучение")
            } footer: {
                Text("Видео встаёт в конце фразы, жми ▶ или ⏭ когда понял. Нажми на любое слово, чтобы открыть словарь, удерживай строку для полного разбора.")
            }

            Section {
                Toggle("Озвучка перевода", isOn: $dub)
                Picker("Как озвучивать", selection: $dubMode) {
                    Text("Без пауз").tag("over")
                    Text("С паузой").tag("pause")
                }
                .pickerStyle(.segmented)
                Picker("Голоса", selection: $voiceEngine) {
                    Text("Живые, онлайн").tag("neural")
                    Text("Apple, без сети").tag("apple")
                }
                if voiceEngine == "neural" {
                    Picker("Русский голос", selection: $voiceName) {
                        Text("Авто, самый стабильный").tag(NeuralTTS.auto)
                        ForEach(NeuralTTS.russianVoices) { Text($0.title).tag($0.id) }
                    }
                    Picker("\(language.title) голос", selection: $studyVoice) {
                        ForEach(language.voices) { Text($0.title).tag($0.id) }
                    }
                }
                SliderRow(title: "Темп русского", value: $ruRate, range: 0.35...0.65, step: 0.01, format: tempo)
                SliderRow(title: "Темп \(language.genitive)", value: $jaRate, range: 0.25...0.6, step: 0.01, format: tempo)
                SliderRow(title: "Голос может ускоряться", value: $maxSpeed, range: 1.0...1.6, step: 0.05, format: speedCap)
                if voiceEngine == "neural" {
                    SliderRow(title: "Тон голоса", value: $pitch, range: -30...30, step: 1, format: { $0 == 0 ? "обычный" : ($0 > 0 ? "выше \(Int($0))" : "ниже \(Int(-$0))") })
                }
                HStack {
                    Button("Послушать русский") {
                        Task { await Speech.shared.speakRussian("Привет! Сегодня я проснулась в шесть утра, открыла шторы и выпила кофе.") }
                    }
                    Spacer()
                    Button(language.title) { Speech.shared.speakOriginal(language.sample, language: language) }
                }
                .buttonStyle(.borderless)
            } header: {
                Text("Голос")
            } footer: {
                Text("С паузой видео встаёт в конце фразы и голос читает перевод. Без пауз работает как дубляж, видео идёт дальше, а звук ролика приглушается, пока говорит голос. Если фраза не помещается даже с ускорением, голос не тараторит, а бросает её и сразу читает новую.")
            }

            Section("Громкость") {
                SliderRow(title: "Видео", value: $videoVolume, range: 0...1, step: 0.05, format: percent)
                SliderRow(title: "Голос перевода", value: $voiceVolume, range: 0...1, step: 0.05, format: percent)
                SliderRow(title: "Видео во время голоса", value: $duckLevel, range: 0...1, step: 0.05, format: percent)
            }

            Section {
                Picker("Перевод фраз", selection: $captionSource) {
                    Text("От YouTube").tag("youtube")
                    Text("Переводчиком").tag("engine")
                }
                Picker("Переводчик", selection: $engine) {
                    ForEach(TranslationEngine.allCases) { Text($0.title).tag($0.rawValue) }
                }
                HStack {
                    Text("Языки Apple")
                    Spacer()
                    switch appleInstalled {
                    case .some(true): Text("скачаны").foregroundStyle(.green)
                    case .some(false):
                        Button("Скачать") {
                            downloadConfig = TranslationSession.Configuration(source: Locale.Language(identifier: language.id), target: Locale.Language(identifier: "ru"))
                        }
                    case .none: ProgressView()
                    }
                }
            } header: {
                Text("Перевод")
            } footer: {
                Text("Google точнее, Apple работает без сети после скачивания языков. Если один не ответил, спрашивается второй.")
            }

            Section {
                NavigationLink { WordsView() } label: { Label("Мои слова", systemImage: "star") }
            }

            Section {
                Text("Словарь JMdict и KANJIDIC2 от Electronic Dictionary Research and Development Group, лицензия CC BY SA 4.0. Голоса Microsoft Edge, перевод Google и Apple.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Изучение языка")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Готово") { dismiss() } } }
        .onChange(of: autoPause) { _, _ in session.settingsChanged() }
        .onChange(of: dub) { _, _ in session.settingsChanged() }
        .onChange(of: dubMode) { _, _ in session.settingsChanged() }
        .onChange(of: videoVolume) { _, _ in NotificationCenter.default.post(name: .studyVolumeChanged, object: nil) }
        .task(id: studyLanguage) {
            studyVoice = language.selectedVoice
            appleInstalled = nil
            appleInstalled = await Translator.appleLanguagesInstalled(language.id)
        }
        .onChange(of: studyVoice) { _, v in
            if !v.isEmpty { UserDefaults.standard.set(v, forKey: language.voiceKey) }
        }
        .onChange(of: studyLanguage) { _, _ in session.languageChanged() }
        .translationTask(downloadConfig) { s in
            try? await s.prepareTranslation()
            appleInstalled = await Translator.appleLanguagesInstalled(language.id)
        }
    }

    private func percent(_ v: Double) -> String { "\(Int((v * 100).rounded()))%" }
    private func speedCap(_ v: Double) -> String {
        let p = Int(((v - 1) * 100).rounded())
        return p == 0 ? "нет" : "до +\(p)%"
    }
    private func tempo(_ v: Double) -> String {
        let p = Int(((v - 0.5) * 180).rounded())
        return p == 0 ? "обычный" : (p > 0 ? "быстрее \(p)%" : "медленнее \(-p)%")
    }
}

extension Notification.Name {
    static let studyVolumeChanged = Notification.Name("studyVolumeChanged")
}

struct SliderRow: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    let format: (Double) -> String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                Spacer()
                Text(format(value)).foregroundStyle(.secondary).monospacedDigit()
            }
            Slider(value: $value, in: range, step: step)
        }
    }
}
