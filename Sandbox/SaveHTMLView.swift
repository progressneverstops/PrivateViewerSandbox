//
//  SaveHTMLView.swift
//  Private Viewer
//
//  View for saving new workspace files (HTML, Markdown, scripts, etc.)
//

import SwiftUI

@available(iOS 15.0, *)
struct SaveHTMLView: View {
    @Binding var htmlContent: String
    @Binding var fileName: String
    /// Shown above the editor (e.g. "New Misc. Code" for create-new-file).
    var contentSectionHeader: String = "New Misc. Code"
    /// Text field placeholder hint for allowed extensions.
    var fileNamePlaceholder: String = "filename.html, filename.md, filename.xyz"
    var navigationTitle: String = "Save File"
    let onSave: (String, String) -> Void
    @Environment(\.dismiss) var dismiss
    
    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("File Name")) {
                    TextField(fileNamePlaceholder, text: $fileName)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                }
                
                Section(header: Text(contentSectionHeader)) {
                    TextEditor(text: $htmlContent)
                        .font(.system(.body, design: .monospaced))
                        .frame(minHeight: 300)
                }
            }
            .navigationTitle(navigationTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
                
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Save") {
                        let name = fileName.isEmpty ? "untitled.html" : fileName
                        let nameWithExtension: String
                        if (name as NSString).pathExtension.isEmpty {
                            nameWithExtension = "\(name).html"
                        } else {
                            nameWithExtension = name
                        }
                        onSave(htmlContent, nameWithExtension)
                    }
                    .disabled(htmlContent.isEmpty)
                }
            }
        }
    }
}

