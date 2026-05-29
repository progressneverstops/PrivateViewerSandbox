//
//  MoveDestinationPicker.swift
//  Private Viewer
//
//  Folder picker for selecting move destination within the workspace
//

import SwiftUI

struct MoveDestinationPicker: View {
    @StateObject private var fileManager = HTMLFileManager.shared
    let fileToMove: HTMLFile
    let onDestinationSelected: (HTMLFile) -> Void
    @Environment(\.dismiss) var dismiss
    
    var body: some View {
        NavigationView {
            List {
                // Root folder option
                Button(action: {
                    // Use workspaceRootDirectory which is public
                    let rootURL = fileManager.workspaceRootDirectory
                    let rootFolder = HTMLFile(
                        fileName: fileManager.workspaceRootDisplayName,
                        fileURL: rootURL,
                        itemType: .folder,
                        parentPath: ""
                    )
                    onDestinationSelected(rootFolder)
                    dismiss()
                }) {
                    HStack {
                        Image(systemName: "folder.fill")
                            .foregroundColor(.yellow)
                            .frame(width: 40)
                        Text(fileManager.workspaceRootDisplayName)
                            .foregroundColor(.primary)
                        Spacer()
                        if fileManager.currentPath.isEmpty {
                            Image(systemName: "checkmark")
                                .foregroundColor(.blue)
                        }
                    }
                }
                
                // Current folder list
                ForEach(fileManager.files.filter { $0.isFolder }) { folder in
                    Button(action: {
                        // Prevent moving into itself
                        if fileToMove.isFolder && folder.relativePath.hasPrefix(fileToMove.relativePath + "/") {
                            return
                        }
                        onDestinationSelected(folder)
                        dismiss()
                    }) {
                        HStack {
                            Image(systemName: "folder.fill")
                                .foregroundColor(.yellow)
                                .frame(width: 40)
                            Text(folder.fileName)
                                .foregroundColor(.primary)
                            Spacer()
                            
                            // Show warning if trying to move into itself
                            if fileToMove.isFolder && folder.relativePath == fileToMove.relativePath {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .foregroundColor(.orange)
                            }
                        }
                    }
                    .disabled(fileToMove.isFolder && folder.relativePath.hasPrefix(fileToMove.relativePath + "/"))
                }
            }
            .navigationTitle("Move To")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
            }
        }
    }
}
