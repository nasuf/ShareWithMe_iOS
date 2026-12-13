import SwiftUI

/// A wrap layout for tags: lays items left to right, wrapping to a new line
/// when the row is full.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6
    var lineSpacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var lineHeight: CGFloat = 0
        var maxX: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                x = 0
                y += lineHeight + lineSpacing
                lineHeight = 0
            }
            x += size.width + spacing
            lineHeight = max(lineHeight, size.height)
            maxX = max(maxX, x - spacing)
        }
        return CGSize(width: proposal.width ?? maxX, height: y + lineHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var lineHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX {
                x = bounds.minX
                y += lineHeight + lineSpacing
                lineHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            lineHeight = max(lineHeight, size.height)
        }
    }
}

/// Editing the folder, keywords and notes of an item. Suggestions come from
/// the folders already in the library, so a typo never forks a folder.
struct EditItemSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let item: LinkItem

    @State private var category: String
    @State private var keywords: [String]
    @State private var keywordInput = ""
    @State private var notes: String
    @State private var errorText: String?
    @State private var saving = false

    init(item: LinkItem) {
        self.item = item
        _category = State(initialValue: item.category)
        _keywords = State(initialValue: item.keywords)
        _notes = State(initialValue: item.notes)
    }

    private var folders: [String] {
        var names = Set((model.stats?.categories ?? []).map(\.name))
        if !item.category.isEmpty { names.insert(item.category) }
        names.remove(category.trimmingCharacters(in: .whitespaces))
        return names.sorted()
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("收藏夹", text: $category)
                        .textInputAutocapitalization(.never)
                    if !folders.isEmpty {
                        ScrollView(.horizontal) {
                            HStack(spacing: 8) {
                                ForEach(folders, id: \.self) { folder in
                                    Button(folder) { category = folder }
                                        .buttonStyle(.bordered)
                                        .controlSize(.small)
                                }
                            }
                        }
                        .scrollIndicators(.hidden)
                    }
                } header: {
                    Text("收藏夹")
                } footer: {
                    if let errorText {
                        Text(errorText).foregroundStyle(.red)
                    } else if !folders.isEmpty {
                        Text("点选已有收藏夹，或输入新名称")
                    }
                }

                Section("关键词") {
                    if !keywords.isEmpty {
                        FlowLayout(spacing: 6) {
                            ForEach(keywords, id: \.self) { keyword in
                                SoftTag(label: keyword) {
                                    keywords.removeAll { $0 == keyword }
                                }
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    TextField("输入后回车添加", text: $keywordInput)
                        .onSubmit(addKeyword)
                        .submitLabel(.done)
                }

                Section("备注") {
                    TextField("写下你对这条内容的印象", text: $notes, axis: .vertical)
                        .lineLimit(3...6)
                }
            }
            .navigationTitle("编辑整理信息")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        save()
                    } label: {
                        if saving { ProgressView() } else { Text("保存").bold() }
                    }
                    .disabled(saving)
                }
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .presentationDragIndicator(.visible)
    }

    private func addKeyword() {
        let value = keywordInput.trimmingCharacters(in: .whitespacesAndNewlines)
        keywordInput = ""
        guard !value.isEmpty, !keywords.contains(value) else { return }
        keywords.append(value)
    }

    private func save() {
        let folder = category.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !folder.isEmpty else {
            errorText = "请填写收藏夹名称"
            return
        }
        if !keywordInput.trimmingCharacters(in: .whitespaces).isEmpty { addKeyword() }
        saving = true
        Task {
            await model.editItem(item, category: folder, keywords: keywords, notes: notes.trimmingCharacters(in: .whitespacesAndNewlines))
            saving = false
            dismiss()
        }
    }
}