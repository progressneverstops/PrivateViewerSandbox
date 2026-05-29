//
//  TabBarView.swift
//  Private Viewer
//
//  Tab bar component for multi-file editing system
//

import SwiftUI

struct TabBarView: View {
    @Binding var openFiles: [HTMLFile]
    @Binding var selectedFile: HTMLFile?
    @State private var showingTabMenu = false
    @State private var tabMenuPosition: CGPoint = .zero
    @State private var draggedTab: HTMLFile?
    
    var body: some View {
        VStack(spacing: 0) {
            // Tab bar background
            HStack(spacing: 0) {
                // Tab items
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 0) {
                        ForEach(openFiles, id: \.id) { file in
                            TabItemView(
                                file: file,
                                isSelected: selectedFile?.id == file.id,
                                onClose: {
                                    closeTab(file)
                                },
                                onSelect: {
                                    selectTab(file)
                                },
                                onDragStart: {
                                    draggedTab = file
                                },
                                onDragEnd: {
                                    draggedTab = nil
                                }
                            )
                        }
                    }
                    .padding(.horizontal, 4)
                }
                
                Spacer()
                
                // Tab actions
                HStack(spacing: 8) {
                    Button(action: {
                        // Add new tab
                        if let firstFile = openFiles.first {
                            selectTab(firstFile)
                        }
                    }) {
                        Image(systemName: "plus")
                            .font(.caption)
                            .foregroundColor(.primary)
                    }
                    .disabled(openFiles.isEmpty)
                    
                    Menu {
                        Button(action: {
                            // Close all tabs
                            openFiles.removeAll()
                            selectedFile = nil
                        }) {
                            Label("Close All", systemImage: "xmark")
                        }
                        
                        Button(action: {
                            // Close other tabs
                            if let selected = selectedFile {
                                openFiles = [selected]
                            }
                        }) {
                            Label("Close Other Tabs", systemImage: "doc.on.doc")
                        }
                        .disabled(selectedFile == nil)
                        
                        Divider()
                        
                        Button(action: {
                            // Duplicate selected tab
                            if let selected = selectedFile {
                                let newFile = duplicateFile(selected)
                                openFiles.append(newFile)
                                selectTab(newFile)
                            }
                        }) {
                            Label("Duplicate Tab", systemImage: "doc.on.doc")
                        }
                        .disabled(selectedFile == nil)
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .font(.caption)
                            .foregroundColor(.primary)
                    }
                }
                .padding(.horizontal, 8)
            }
            .frame(height: 36)
            .background(Color(uiColor: .systemGray6))
            .overlay(
                Divider(), alignment: .bottom
            )
            
            // Tab context menu
            if showingTabMenu {
                TabContextMenu(
                    position: tabMenuPosition,
                    file: selectedFile,
                    onClose: { file in
                        closeTab(file)
                        showingTabMenu = false
                    },
                    onDuplicate: { file in
                        let newFile = duplicateFile(file)
                        openFiles.append(newFile)
                        selectTab(newFile)
                        showingTabMenu = false
                    },
                    onRename: { file in
                        renameFile(file)
                        showingTabMenu = false
                    }
                )
            }
        }
        .onAppear {
            // Select first file if none selected
            if selectedFile == nil, let firstFile = openFiles.first {
                selectedFile = firstFile
            }
        }
        .onChange(of: openFiles) { newFiles in
            // Remove selected file if it was closed
            if let selected = selectedFile, !newFiles.contains(where: { $0.id == selected.id }) {
                selectedFile = newFiles.first
            }
        }
    }
    
    private func closeTab(_ file: HTMLFile) {
        if let index = openFiles.firstIndex(where: { $0.id == file.id }) {
            openFiles.remove(at: index)
            if selectedFile?.id == file.id {
                selectedFile = openFiles.first
            }
        }
    }
    
    private func selectTab(_ file: HTMLFile) {
        selectedFile = file
    }
    
    private func duplicateFile(_ file: HTMLFile) -> HTMLFile {
        let newFile = HTMLFile(
            id: UUID(),
            fileName: "\(file.fileName) (copy)",
            fileURL: file.fileURL,
            lastModified: Date(),
            isStarred: false,
            tagColor: .none,
            itemType: .file,
            parentPath: file.parentPath
        )
        return newFile
    }
    
    private func renameFile(_ file: HTMLFile) {
        // Implementation for renaming file
        // This would typically show an alert or modal
        // For now, we'll just log it
        print("Rename file: \(file.fileName)")
    }
}

struct TabItemView: View {
    let file: HTMLFile
    let isSelected: Bool
    let onClose: () -> Void
    let onSelect: () -> Void
    let onDragStart: () -> Void
    let onDragEnd: () -> Void
    
    var body: some View {
        HStack(spacing: 4) {
            // File icon
            Image(systemName: iconForFile(file.fileName))
                .font(.caption)
                .foregroundColor(colorForFile(file.fileName))
            
            // File name
            Text(file.fileName)
                .font(.caption)
                .lineLimit(1)
                .truncationMode(.middle)
                .foregroundColor(isSelected ? .primary : .secondary)
            
            // Close button
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 4)
            .padding(.vertical, 2)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(isSelected ? Color.blue.opacity(0.2) : Color.clear)
        .cornerRadius(6)
        .onTapGesture {
            onSelect()
        }
        .contextMenu {
            Button(action: {
                onClose()
            }) {
                Label("Close", systemImage: "xmark")
            }
            
            Button(action: {
                let newFile = HTMLFile(
                    id: UUID(),
                    fileName: "\(file.fileName) (copy)",
                    fileURL: file.fileURL,
                    lastModified: Date(),
                    isStarred: false,
                    tagColor: .none,
                    itemType: .file,
                    parentPath: file.parentPath
                )
                // This would need to be handled by the parent
                print("Duplicate file: \(file.fileName)")
            }) {
                Label("Duplicate", systemImage: "doc.on.doc")
            }
        }
        // .draggable(file) {
        //     onDragStart()
        // }
        // .onDragEnd {
        //     onDragEnd()
        // }
    }
    
    private func iconForFile(_ fileName: String) -> String {
        let ext = (fileName as NSString).pathExtension.lowercased()
        switch ext {
        case "html", "htm": return "doc.text.fill"
        case "js", "jsx": return "curlybraces"
        case "ts", "tsx": return "curlybraces.square"
        case "css": return "paintbrush.fill"
        case "swift": return "swift"
        case "py": return "chevron.left.forwardslash.chevron.right"
        case "json": return "curlybraces"
        case "md": return "doc.richtext"
        default: return "doc.text"
        }
    }
    
    private func colorForFile(_ fileName: String) -> Color {
        let ext = (fileName as NSString).pathExtension.lowercased()
        switch ext {
        case "html", "htm": return .orange
        case "js", "jsx": return .yellow
        case "ts", "tsx": return .blue
        case "css": return .pink
        case "swift": return .orange
        case "py": return .green
        case "json": return .purple
        default: return .blue
        }
    }
}

struct TabContextMenu: View {
    let position: CGPoint
    let file: HTMLFile?
    let onClose: (HTMLFile) -> Void
    let onDuplicate: (HTMLFile) -> Void
    let onRename: (HTMLFile) -> Void
    
    var body: some View {
        VStack(spacing: 0) {
            if let file = file {
                Text(file.fileName)
                    .font(.headline)
                    .padding(.vertical, 8)
                
                Divider()
                
                Button(action: {
                    onDuplicate(file)
                }) {
                    Label("Duplicate", systemImage: "doc.on.doc")
                }
                
                Button(action: {
                    onRename(file)
                }) {
                    Label("Rename", systemImage: "pencil")
                }
                
                Divider()
                
                Button(role: .destructive, action: {
                    onClose(file)
                }) {
                    Label("Close", systemImage: "xmark")
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color(uiColor: .systemBackground))
        .cornerRadius(8)
        .shadow(radius: 8)
        .frame(width: 200)
        .position(position)
    }
}

// Extension for HTMLFile to make it draggable
extension HTMLFile: Transferable {
    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: .fileURL)
    }
}