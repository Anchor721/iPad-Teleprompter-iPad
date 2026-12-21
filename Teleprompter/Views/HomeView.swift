import SwiftUI

@MainActor
struct HomeView: View {
    @EnvironmentObject private var store: ScriptStore
    @State private var showSettings = false
    @State private var editorTarget: EditorTarget?

    private var sortedScripts: [Script] {
        store.scripts.sorted { $0.updatedAt > $1.updatedAt }
    }

    var body: some View {
        NavigationView {
            Group {
                if sortedScripts.isEmpty {
                    emptyState
                } else {
                    scriptList
                }
            }
            .navigationTitle("提词器")
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button {
                        showSettings = true
                    } label: {
                        Image(systemName: "gearshape")
                    }
                    .accessibilityLabel("提词设置")
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        createScript()
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("新建脚本")
                }
            }
            .sheet(isPresented: $showSettings) {
                SettingsView()
            }
        }
        .navigationViewStyle(.stack)
        .sheet(item: $editorTarget) { target in
            NavigationView {
                ScriptEditorView(scriptID: target.id)
            }
            .navigationViewStyle(.stack)
            .environmentObject(store)
        }
    }

    private var scriptList: some View {
        List {
            Section {
                ForEach(sortedScripts) { script in
                    Button {
                        editorTarget = EditorTarget(id: script.id)
                    } label: {
                        HStack(spacing: 10) {
                            ScriptRow(script: script)
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right")
                                .font(.footnote.weight(.semibold))
                                .foregroundColor(.secondary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                .onDelete(perform: deleteScripts)
            } header: {
                Text("我的脚本")
            } footer: {
                Text("轻点稿件进入编辑，再点「开始提词」全屏播报。")
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 18) {
            Image(systemName: "text.viewfinder")
                .font(.system(size: 56))
                .foregroundColor(.secondary)
            Text("还没有提词稿")
                .font(.title3.bold())
            Text("新建一份脚本，粘贴或输入你的口播稿，\n就能开始全屏提词。")
                .font(.subheadline)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
            Button {
                createScript()
            } label: {
                Label("新建脚本", systemImage: "plus")
                    .font(.headline)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func createScript() {
        let script = store.createScript()
        editorTarget = EditorTarget(id: script.id)
    }

    private func deleteScripts(at offsets: IndexSet) {
        let items = sortedScripts
        for index in offsets where items.indices.contains(index) {
            store.delete(items[index])
        }
    }
}

private struct EditorTarget: Identifiable {
    let id: UUID
}

private struct ScriptRow: View {
    let script: Script

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(script.title.isEmpty ? "未命名稿件" : script.title)
                .font(.headline)
                .lineLimit(1)
            HStack(spacing: 10) {
                Text("\(script.characterCount) 字")
                Text(script.updatedAt, style: .date)
            }
            .font(.caption)
            .foregroundColor(.secondary)
        }
        .padding(.vertical, 4)
    }
}
