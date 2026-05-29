//
//  TerminalView.swift
//  Private Viewer
//
//  Terminal UI view with command input and output display
//

import SwiftUI

struct TerminalView: View {
    @StateObject private var terminal = TerminalManager.shared
    @State private var currentInput: String = ""
    @State private var aboutExpanded = true
    @FocusState private var isInputFocused: Bool
    
    var body: some View {
        VStack(spacing: 0) {
            DisclosureGroup(isExpanded: $aboutExpanded) {
                VStack(alignment: .leading, spacing: 10) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Why this screen exists")
                            .font(.caption)
                            .fontWeight(.semibold)
                        Text("The file bar’s Web log only shows JavaScript console output from the HTML preview (log, warn, error). This workspace terminal is separate: a small, sandboxed command line over files stored inside the app. It starts in your Documents folder; use cd to move around within the sandbox.")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("What you can use it for")
                            .font(.caption)
                            .fontWeight(.semibold)
                        Text("Type help for the full command list. Handy for path-based workflows and quick checks without opening the editor—for example listing a folder (ls), jumping with cd, or reading a short file (cat). You can also mkdir or rm when you want shell-style file operations alongside the main file list.")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("What it does not do")
                            .font(.caption)
                            .fontWeight(.semibold)
                        Text("This is not a full Unix shell: iOS does not allow arbitrary subprocesses here. Commands like npm and pip only print guidance; they do not install packages. It does not start databases, HTTP servers, or access storage outside the app sandbox.")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 6)
            } label: {
                Text("About workspace terminal")
                    .font(.caption)
                    .fontWeight(.medium)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color(uiColor: .systemGray6))

            Divider()

            // Terminal output area
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(terminal.output) { line in
                            HStack(alignment: .top, spacing: 8) {
                                Text(line.text)
                                    .font(.system(.body, design: .monospaced))
                                    .foregroundColor(line.type.color)
                                    .textSelection(.enabled)
                                
                                Spacer()
                            }
                            .id(line.id)
                        }
                        
                        // Show prompt when executing
                        if terminal.isExecuting {
                            HStack {
                                ProgressView()
                                    .scaleEffect(0.7)
                                Text("Executing...")
                                    .font(.system(.caption, design: .monospaced))
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                    .padding()
                }
                .onChange(of: terminal.output.count) { _ in
                    // Auto-scroll to bottom when new output arrives
                    if let last = terminal.output.last {
                        withAnimation {
                            proxy.scrollTo(last.id, anchor: .bottom)
                        }
                    }
                }
            }
            
            Divider()
            
            // Command input area
            HStack(spacing: 8) {
                Text("$")
                    .font(.system(.body, design: .monospaced))
                    .foregroundColor(.green)
                
                TextField("Enter command...", text: $currentInput)
                    .font(.system(.body, design: .monospaced))
                    .textFieldStyle(.plain)
                    .focused($isInputFocused)
                    .onSubmit {
                        executeCommand()
                    }
                    .onAppear {
                        // Initialize terminal when view appears (lazy initialization)
                        terminal.initialize()
                        isInputFocused = true
                    }
                
                if terminal.isExecuting {
                    ProgressView()
                        .scaleEffect(0.8)
                } else if !currentInput.isEmpty {
                    Button(action: executeCommand) {
                        Image(systemName: "arrow.right.circle.fill")
                            .foregroundColor(.blue)
                    }
                }
            }
            .padding()
            .background(Color(uiColor: .systemBackground))

            Text("Reminder: sandboxed file commands only — not the preview Web log (use Web log on the file bar for JavaScript console output).")
                .font(.caption2)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 12)
                .padding(.bottom, 6)
        }
        .navigationTitle("Workspace terminal")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button(action: {
                    terminal.clearOutput()
                }) {
                    Image(systemName: "trash")
                }
            }
        }
    }
    
    private func executeCommand() {
        guard !currentInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        
        terminal.execute(currentInput)
        currentInput = ""
    }
}

#Preview {
    NavigationView {
        TerminalView()
    }
}
