//
//  TutorialView.swift
//  Private Viewer
//
//  Interactive tutorial walkthrough (keep each step short and UI-focused)
//

import SwiftUI
import UIKit

struct TutorialStep {
    let id: Int
    let systemImage: String
    let title: String
    let message: String // Keep short: ~15–25 words, 1 concept.
    let position: CGPoint // Where to show the popup
}

struct TutorialView: View {
    @Binding var currentStep: Int?
    let steps: [TutorialStep]
    var onDismiss: (() -> Void)? = nil
    
    var body: some View {
        if let stepIndex = currentStep, stepIndex >= 0 && stepIndex < steps.count {
            let step = steps[stepIndex]
            ZStack {
                // Semi-transparent overlay
                Color.black.opacity(0.4)
                    .ignoresSafeArea()
                    .onTapGesture {
                        dismissStep()
                    }
                
                // Tutorial popup (clamped to visible bounds)
                GeometryReader { geo in
                    let size = geo.size
                    let fallback = UIScreen.main.bounds.size
                    let w = max(size.width, fallback.width)
                    let h = max(size.height, fallback.height)
                    let insetX: CGFloat = 24
                    let insetY: CGFloat = 90
                    let x = min(max(step.position.x, insetX), w - insetX)
                    let y = min(max(step.position.y, insetY), h - insetY)
                    
                    VStack(spacing: 16) {
                    // Step indicator
                    HStack {
                        Text("Step \(step.id) of \(steps.count)")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        Spacer()
                        Button("Skip") {
                            dismissStep()
                        }
                        .font(.caption)
                        Button(action: {
                            dismissStep()
                        }) {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundColor(.secondary)
                        }
                    }
                    
                    // Support both system images and custom images
                    Group {
                        if step.systemImage == "bird-icon" {
                            Image("bird-icon")
                                .resizable()
                                .scaledToFit()
                                .frame(width: 44, height: 44)
                        } else {
                            Image(systemName: step.systemImage)
                                .font(.system(size: 44, weight: .semibold))
                                .foregroundColor(.accentColor)
                        }
                    }
                    .padding(.top, 2)

                    Text(step.title)
                        .font(.headline)
                        .multilineTextAlignment(.center)
                    
                    Text(step.message)
                        .font(.body)
                        .multilineTextAlignment(.center)
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    
                    HStack(spacing: 12) {
                        if stepIndex > 0 {
                            Button("Previous") {
                                withAnimation {
                                    currentStep = stepIndex - 1
                                }
                            }
                            .buttonStyle(.bordered)
                        }
                        
                        Spacer()
                        
                        if stepIndex < steps.count - 1 {
                            Button("Next") {
                                withAnimation {
                                    currentStep = stepIndex + 1
                                }
                            }
                            .buttonStyle(.borderedProminent)
                        } else {
                            Button("Got it!") {
                                dismissStep()
                            }
                            .buttonStyle(.borderedProminent)
                        }
                    }
                    }
                    .padding(24)
                    .background(Color(.systemBackground))
                    .cornerRadius(16)
                    .shadow(radius: 20)
                    .frame(maxWidth: 350)
                    .position(x: x, y: y)
                }
            }
            .transition(.opacity)
            .zIndex(1000)
        }
    }
    
    private func dismissStep() {
        withAnimation {
            currentStep = nil
        }
        onDismiss?()
    }
}

// Home (file list) walkthrough
func defaultHomeTutorialSteps(for geometry: GeometryProxy) -> [TutorialStep] {
    let centerX = geometry.size.width / 2
    let topY: CGFloat = 140
    let midY: CGFloat = min(340, geometry.size.height * 0.42)
    let bottomY: CGFloat = max(geometry.size.height - 140, 420)
    return [
        TutorialStep(
            id: 1,
            systemImage: "bird-icon",
            title: "Welcome to Private Viewer",
            message: "Open a workspace, browse files, and jump into editing fast. This walkthrough focuses on the Files view.",
            position: CGPoint(x: centerX, y: topY)
        ),
        TutorialStep(
            id: 2,
            systemImage: "folder",
            title: "Workspaces",
            message: "Pick a folder as your workspace. The path under the title keeps you oriented when you move between folders.",
            position: CGPoint(x: centerX, y: topY)
        ),
        TutorialStep(
            id: 3,
            systemImage: "doc.text",
            title: "Files list",
            message: "Tap a file to open it. HTML opens Preview, Markdown opens Editor, and 3D files open the 3D viewer.",
            position: CGPoint(x: centerX, y: midY)
        ),
        TutorialStep(
            id: 4,
            systemImage: "star",
            title: "Stars & tags",
            message: "Long‑press a file to add a color tag, or swipe to star. Use these to keep active work on top.",
            position: CGPoint(x: centerX, y: midY)
        ),
        TutorialStep(
            id: 5,
            systemImage: "folder",
            title: "Move & organize",
            message: "Use the context menu to move files into folders. This keeps big workspaces readable.",
            position: CGPoint(x: centerX, y: midY)
        ),
        TutorialStep(
            id: 6,
            systemImage: "ellipsis.circle",
            title: "More menu",
            message: "Open the … menu for import/new file, App Assets, Settings, and this walkthrough.",
            position: CGPoint(x: centerX, y: topY + 70)
        ),
        TutorialStep(
            id: 7,
            systemImage: "hand.draw",
            title: "Swipe toggle",
            message: "The hand icon toggles swipe navigation. Swipe right to return to Files, or left to reopen the last file.",
            position: CGPoint(x: centerX, y: topY + 70)
        ),
        TutorialStep(
            id: 8,
            systemImage: "bookmark",
            title: "Save Points",
            message: "Save Points snapshot your workspace. Use one before big edits so you can roll back quickly.",
            position: CGPoint(x: centerX, y: bottomY)
        )
    ]
}

// Page (file open) walkthrough
func defaultPageTutorialSteps(for geometry: GeometryProxy) -> [TutorialStep] {
    let centerX = geometry.size.width / 2
    let topY: CGFloat = 140
    let midY: CGFloat = min(340, geometry.size.height * 0.42)
    let bottomY: CGFloat = max(geometry.size.height - 140, 420)
    return [
        TutorialStep(
            id: 1,
            systemImage: "chevron.left",
            title: "Back to Files",
            message: "Use the back arrow to return to the file list. The title shows the current file and folder.",
            position: CGPoint(x: centerX, y: topY)
        ),
        TutorialStep(
            id: 2,
            systemImage: "rectangle.split.2x1",
            title: "View modes",
            message: "Switch between Preview, Editor, Split, Desktop, and Mermaid. Pick the mode that fits the file.",
            position: CGPoint(x: centerX, y: bottomY)
        ),
        TutorialStep(
            id: 3,
            systemImage: "chevron.left.slash.chevron.right",
            title: "Preview",
            message: "Preview renders your page. If something fails to load, open Web log (bottom bar) for JavaScript errors — not the Terminal in the ⋯ menu.",
            position: CGPoint(x: centerX, y: midY)
        ),
        TutorialStep(
            id: 4,
            systemImage: "pencil",
            title: "Editor",
            message: "Edit code directly. Use Split to edit and preview side‑by‑side.",
            position: CGPoint(x: centerX, y: midY)
        ),
        TutorialStep(
            id: 5,
            systemImage: "text.bubble",
            title: "Web log",
            message: "Web log mirrors console.log / warn / error from the preview WebView. It is not the Terminal (⋯ menu) — that runs sandboxed workspace commands separately.",
            position: CGPoint(x: centerX, y: bottomY)
        ),
        TutorialStep(
            id: 6,
            systemImage: "cube",
            title: "Missing assets",
            message: "If a model or texture is missing, import it when prompted. Files go to App Assets and load automatically.",
            position: CGPoint(x: centerX, y: midY)
        ),
        TutorialStep(
            id: 7,
            systemImage: "externaldrive",
            title: "App Assets",
            message: "Import assets into App Assets, then reference them like: appassets://localhost/YourFile.png.",
            position: CGPoint(x: centerX, y: midY)
        ),
        TutorialStep(
            id: 8,
            systemImage: "checkmark.shield",
            title: "ESM authorization",
            message: "When a page imports modules, you may be asked to approve. This keeps control in your hands.",
            position: CGPoint(x: centerX, y: midY)
        ),
        TutorialStep(
            id: 9,
            systemImage: "terminal",
            title: "Terminal (workspace)",
            message: "Open Terminal in the ⋯ menu for sandboxed workspace commands (ls, cd, etc.). Preview JavaScript output uses Web log on the bottom bar — not this sheet.",
            position: CGPoint(x: centerX, y: bottomY)
        ),
        TutorialStep(
            id: 11,
            systemImage: "face.smiling",
            title: "Genmoji in Editor",
            message: "Use the Native editor to insert Genmoji emojis. Highlight.js is view‑only and may block input.",
            position: CGPoint(x: centerX, y: bottomY)
        ),
        TutorialStep(
            id: 12,
            systemImage: "bird-icon",
            title: "AI Assistant",
            message: "Ask questions about the file you’re viewing. Use Diff to apply changes safely.",
            position: CGPoint(x: centerX, y: bottomY)
        ),
        TutorialStep(
            id: 13,
            systemImage: "gearshape",
            title: "Settings",
            message: "Settings includes Auto Dark Mode, swipe control, and verbose WebView logs for debugging.",
            position: CGPoint(x: centerX, y: topY + 70)
        ),
        TutorialStep(
            id: 14,
            systemImage: "bookmark",
            title: "Save Points",
            message: "Take a snapshot before big refactors. You can restore a previous state in seconds.",
            position: CGPoint(x: centerX, y: bottomY)
        )
    ]
}

// Fallback static steps for when geometry is not available
let defaultHomeTutorialStepsStatic: [TutorialStep] = {
    let defaultWidth: CGFloat = 390
    let centerX = defaultWidth / 2
    let topY: CGFloat = 140
    let midY: CGFloat = 340
    let bottomY: CGFloat = 700
    return [
        TutorialStep(id: 1, systemImage: "bird-icon", title: "Welcome to Private Viewer", message: "Open a workspace, browse files, and jump into editing fast. This walkthrough focuses on the Files view.", position: CGPoint(x: centerX, y: topY)),
        TutorialStep(id: 2, systemImage: "folder", title: "Workspaces", message: "Pick a folder as your workspace. The path under the title keeps you oriented when you move between folders.", position: CGPoint(x: centerX, y: topY)),
        TutorialStep(id: 3, systemImage: "doc.text", title: "Files list", message: "Tap a file to open it. HTML opens Preview, Markdown opens Editor, and 3D files open the 3D viewer.", position: CGPoint(x: centerX, y: midY)),
        TutorialStep(id: 4, systemImage: "star", title: "Stars & tags", message: "Long‑press a file to add a color tag, or swipe to star. Use these to keep active work on top.", position: CGPoint(x: centerX, y: midY)),
        TutorialStep(id: 5, systemImage: "folder", title: "Move & organize", message: "Use the context menu to move files into folders. This keeps big workspaces readable.", position: CGPoint(x: centerX, y: midY)),
        TutorialStep(id: 6, systemImage: "ellipsis.circle", title: "More menu", message: "Open the … menu for import/new file, App Assets, Settings, and this walkthrough.", position: CGPoint(x: centerX, y: topY + 70)),
        TutorialStep(id: 7, systemImage: "hand.draw", title: "Swipe toggle", message: "The hand icon toggles swipe navigation. Swipe right to return to Files, or left to reopen the last file.", position: CGPoint(x: centerX, y: topY + 70)),
        TutorialStep(id: 8, systemImage: "bookmark", title: "Save Points", message: "Save Points snapshot your workspace. Use one before big edits so you can roll back quickly.", position: CGPoint(x: centerX, y: bottomY))
    ]
}()

let defaultPageTutorialStepsStatic: [TutorialStep] = {
    let defaultWidth: CGFloat = 390
    let centerX = defaultWidth / 2
    let topY: CGFloat = 140
    let midY: CGFloat = 340
    let bottomY: CGFloat = 700
    return [
        TutorialStep(id: 1, systemImage: "chevron.left", title: "Back to Files", message: "Use the back arrow to return to the file list. The title shows the current file and folder.", position: CGPoint(x: centerX, y: topY)),
        TutorialStep(id: 2, systemImage: "rectangle.split.2x1", title: "View modes", message: "Switch between Preview, Editor, Split, Desktop, and Mermaid. Pick the mode that fits the file.", position: CGPoint(x: centerX, y: bottomY)),
        TutorialStep(id: 3, systemImage: "chevron.left.slash.chevron.right", title: "Preview", message: "Preview renders your page. If something fails to load, open Web log (bottom bar) for JavaScript errors — not Terminal in ⋯.", position: CGPoint(x: centerX, y: midY)),
        TutorialStep(id: 4, systemImage: "pencil", title: "Editor", message: "Edit code directly. Use Split to edit and preview side‑by‑side.", position: CGPoint(x: centerX, y: midY)),
        TutorialStep(id: 5, systemImage: "text.bubble", title: "Web log", message: "Web log mirrors console.log / warn / error from the preview. Terminal (⋯) is separate — workspace shell only.", position: CGPoint(x: centerX, y: bottomY)),
        TutorialStep(id: 6, systemImage: "cube", title: "Missing assets", message: "If a model or texture is missing, import it when prompted. Files go to App Assets and load automatically.", position: CGPoint(x: centerX, y: midY)),
        TutorialStep(id: 7, systemImage: "externaldrive", title: "App Assets", message: "Import assets into App Assets, then reference them like: appassets://localhost/YourFile.png.", position: CGPoint(x: centerX, y: midY)),
        TutorialStep(id: 8, systemImage: "checkmark.shield", title: "ESM authorization", message: "When a page imports modules, you may be asked to approve. This keeps control in your hands.", position: CGPoint(x: centerX, y: midY)),
        TutorialStep(id: 9, systemImage: "terminal", title: "Terminal (workspace)", message: "⋯ menu → Terminal for sandboxed workspace commands. Use Web log on the file bar for preview JavaScript output.", position: CGPoint(x: centerX, y: bottomY)),
        TutorialStep(id: 10, systemImage: "face.smiling", title: "Genmoji in Editor", message: "Use the Native editor to insert Genmoji emojis. Highlight.js is view‑only and may block input.", position: CGPoint(x: centerX, y: bottomY)),
        TutorialStep(id: 11, systemImage: "bird-icon", title: "AI Assistant", message: "Ask questions about the file you’re viewing. Use Diff to apply changes safely.", position: CGPoint(x: centerX, y: bottomY)),
        TutorialStep(id: 12, systemImage: "gearshape", title: "Settings", message: "Settings includes Auto Dark Mode, swipe control, and verbose WebView logs for debugging.", position: CGPoint(x: centerX, y: topY + 70)),
        TutorialStep(id: 13, systemImage: "bookmark", title: "Save Points", message: "Take a snapshot before big refactors. You can restore a previous state in seconds.", position: CGPoint(x: centerX, y: bottomY))
    ]
}()
