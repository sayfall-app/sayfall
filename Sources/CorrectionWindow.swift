import SwiftUI

/// Corrects the last result by hand and picks what to keep. Works for every app, because it reads none.
struct CorrectionView: View {
    let raw: String
    let pasted: String
    let mode: InputMode
    @ObservedObject var preferences: InputPreferences
    let copy: (String) -> Void
    let close: () -> Void
    @State private var text: String
    @State private var skipped = Set<String>()
    @State private var changed = [String: Phrase]()
    @State private var editing: Lesson?
    @State private var problem: String?

    init(raw: String, pasted: String, mode: InputMode, preferences: InputPreferences, edited: String? = nil,
         copy: @escaping (String) -> Void, close: @escaping () -> Void) {
        self.raw = raw
        self.pasted = pasted
        self.mode = mode
        self.preferences = preferences
        self.copy = copy
        self.close = close
        _text = State(initialValue: edited ?? pasted)
    }

    private var rules: Corrections { preferences.value.corrections }
    private var lessons: [Lesson] { Learning.all(raw: raw, pasted: pasted, edited: text, mode: mode, rules: rules) }
    private func final(_ lesson: Lesson) -> Lesson {
        var lesson = lesson
        if let phrase = changed[lesson.key] { lesson.phrase = phrase }
        return lesson
    }

    var body: some View {
        let lessons = lessons
        let chosen = lessons.filter { !skipped.contains($0.key) }
        VStack(alignment: .leading, spacing: 14) {
            Text(L("改正上次结果")).font(.title2.bold())
            Text(L("把听错的字直接改对，改动只用于词库和复制。")).foregroundStyle(.secondary)
            TextEditor(text: $text).font(.system(size: 15)).frame(height: 96)
                .padding(6).background(Color(nsColor: .textBackgroundColor)).clipShape(RoundedRectangle(cornerRadius: 7))
                .overlay(RoundedRectangle(cornerRadius: 7).stroke(.secondary.opacity(0.4)))
                .accessibilityLabel(L("改正上次结果"))
            Text(L("加入词库")).font(.headline)
            ScrollView {
                VStack(spacing: 6) {
                    if lessons.isEmpty { Text(hint).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading) }
                    ForEach(lessons, id: \.key) { row($0) }
                }
            }.frame(height: 116)
            HStack {
                Button(L("复制改好的文字")) { copy(text); close() }
                Spacer()
                Button(L("取消"), action: close).keyboardShortcut(.cancelAction)
                Button(L("加入词库")) { save(chosen.map(final)) }.keyboardShortcut(.defaultAction).disabled(chosen.isEmpty)
            }
        }
        .padding(24).frame(width: 560)
        .sheet(item: $editing) { lesson in
            PhraseEditor(phrase: final(lesson).phrase, rules: .constant(rules)) { changed[lesson.key] = $0 }
        }
        .alert(problem ?? "", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) { Button(L("好")) {} }
    }

    private var hint: String {
        if !rules.useDictionary { return L("词库已关闭。启用词库后才能加入词条。") }
        return singleLine(text) == singleLine(pasted) ? L("改好后，这里会列出可以加入的词。") : L("没有可以直接加入的词。需要时可在设置的词库中添加。")
    }

    private func row(_ lesson: Lesson) -> some View {
        let shown = final(lesson)
        return HStack(spacing: 8) {
            Toggle(L("加入词库"), isOn: Binding(get: { !skipped.contains(lesson.key) },
                                          set: { if $0 { skipped.remove(lesson.key) } else { skipped.insert(lesson.key) } }))
                .labelsHidden().toggleStyle(.checkbox).accessibilityLabel(shown.phrase.heard + " → " + shown.phrase.written)
            Text(shown.phrase.heard).foregroundStyle(.secondary)
            Image(systemName: "arrow.right").foregroundStyle(.secondary).accessibilityHidden(true)
            if let old = shown.replaced { Text(old).strikethrough().foregroundStyle(.secondary) }
            Text(shown.phrase.written).bold()
            Spacer()
            Button(L("修改")) { editing = lesson }
        }
        .lineLimit(1).padding(.horizontal, 10).padding(.vertical, 7)
        .background(Color.primary.opacity(0.05)).clipShape(RoundedRectangle(cornerRadius: 7))
    }

    /// All or nothing, so the window never closes with a part left out.
    private func save(_ lessons: [Lesson]) {
        var updated = rules
        for lesson in lessons where !updated.learn(lesson) {
            problem = updated.problem(lesson.phrase) ?? L("词库最多 %@ 条，请先删除一些词条。", String(Vocabulary.limit))
            return
        }
        preferences.value.corrections = updated
        close()
    }
}

extension Lesson: Identifiable { var id: String { key } }
