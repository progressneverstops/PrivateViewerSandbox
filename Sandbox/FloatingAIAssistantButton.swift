//
//  FloatingAIAssistantButton.swift
//  Private Viewer
//
//  Floating Action Button for AI Assistant - Prominent, always-accessible entry point
//  Reflects the inflection point where AI Assistant became a primary feature
//

import SwiftUI

struct FloatingAIAssistantButton: View {
    @Binding var showingAIAssistant: Bool
    let selectedFile: HTMLFile?
    
    @StateObject private var aiManager = AIManager.shared
    @State private var isPressed = false
    @State private var showQuickActions = false
    @State private var pulseScale: CGFloat = 1.0
    
    // Check if there's an active AI session
    private var hasActiveSession: Bool {
        // Active if the manager has any messages
        return !aiManager.messages.isEmpty
    }
    
    // Check if confidence mode is active (future feature)
    private var isConfidenceModeActive: Bool {
        // This will be implemented when Confidence Mode is added
        return false // Placeholder
    }
    
    var body: some View {
        VStack {
            Spacer()
            HStack {
                Spacer()
                
                // Quick Actions Menu (shown on long press)
                if showQuickActions {
                    quickActionsMenu
                        .transition(.scale.combined(with: .opacity))
                }
                
                // Main Floating Action Button
                Button(action: {
                    if selectedFile != nil {
                        // Haptic feedback
                        let impactFeedback = UIImpactFeedbackGenerator(style: .medium)
                        impactFeedback.impactOccurred()
                        
                        showingAIAssistant = true
                    }
                }) {
                    ZStack {
                        // Background circle with gradient
                        Circle()
                            .fill(buttonGradient)
                            .frame(width: 64, height: 64)
                            .shadow(
                                color: .black.opacity(0.25),
                                radius: 8,
                                x: 0,
                                y: 4
                            )
                            .overlay(
                                // Pulsing ring for active sessions
                                Circle()
                                    .stroke(buttonGradient, lineWidth: 2)
                                    .frame(width: 64, height: 64)
                                    .scaleEffect(pulseScale)
                                    .opacity(hasActiveSession ? 0.6 : 0)
                            )
                        
                        // Bird icon
                        Image("bird-icon")
                            .resizable()
                            .scaledToFit()
                            .frame(width: 32, height: 32)
                        
                        // Badge for active sessions
                        if hasActiveSession {
                            Circle()
                                .fill(Color.red)
                                .frame(width: 12, height: 12)
                                .overlay(
                                    Circle()
                                        .stroke(Color.white, lineWidth: 1.5)
                                )
                                .offset(x: 20, y: -20)
                        }
                        
                        // Confidence Mode indicator
                        if isConfidenceModeActive {
                            Circle()
                                .fill(Color.purple)
                                .frame(width: 8, height: 8)
                                .offset(x: -20, y: -20)
                        }
                    }
                }
                .scaleEffect(isPressed ? 0.95 : (hasActiveSession ? 1.05 : 1.0))
                .animation(.spring(response: 0.3, dampingFraction: 0.6), value: isPressed)
                .disabled(selectedFile == nil)
                .opacity(selectedFile == nil ? 0.5 : 1.0)
                .simultaneousGesture(
                    LongPressGesture(minimumDuration: 0.5)
                        .onEnded { _ in
                            showQuickActions.toggle()
                        }
                )
                .onLongPressGesture(minimumDuration: 0.1) {
                    // Trigger on press down for visual feedback
                } onPressingChanged: { pressing in
                    isPressed = pressing
                }
                .padding(.trailing, 20)
                .padding(.bottom, 20)
            }
        }
        .onAppear {
            // Start pulsing animation if there's an active session
            if hasActiveSession {
                withAnimation(
                    Animation.easeInOut(duration: 1.5)
                        .repeatForever(autoreverses: true)
                ) {
                    pulseScale = 1.15
                }
            }
        }
        .onChange(of: hasActiveSession) { hasSession in
            // Update animation when session state changes
            if hasSession {
                withAnimation(
                    Animation.easeInOut(duration: 1.5)
                        .repeatForever(autoreverses: true)
                ) {
                    pulseScale = 1.15
                }
            } else {
                withAnimation {
                    pulseScale = 1.0
                }
            }
        }
    }
    
    // MARK: - Computed Properties
    
    private var buttonGradient: LinearGradient {
        if isConfidenceModeActive {
            return LinearGradient(
                colors: [Color.purple, Color.blue],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
        return LinearGradient(
            colors: [Color.blue, Color.accentColor],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }
    
    // Icon is now always the bird image
    
    // MARK: - Quick Actions Menu
    
    private var quickActionsMenu: some View {
        VStack(alignment: .trailing, spacing: 12) {
            quickActionButton(
                title: "New Chat",
                icon: "plus.message",
                action: {
                    // Clear conversation and start new
                    aiManager.clearMessages()
                    showQuickActions = false
                    showingAIAssistant = true
                }
            )
            
            quickActionButton(
                title: "Confidence Mode",
                icon: "checkmark.shield",
                action: {
                    // Open with confidence mode enabled
                    // This will be implemented when Confidence Mode is added
                    showQuickActions = false
                    showingAIAssistant = true
                }
            )
            
            quickActionButton(
                title: "Recent",
                icon: "clock.arrow.circlepath",
                action: {
                    // Show recent conversations
                    showQuickActions = false
                    showingAIAssistant = true
                    // Navigate to history tab
                }
            )
            
            quickActionButton(
                title: "Settings",
                icon: "gearshape",
                action: {
                    // Open AI settings
                    showQuickActions = false
                    // This could open a settings sheet
                }
            )
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(Color(uiColor: .systemBackground))
                .shadow(color: .black.opacity(0.2), radius: 12, x: 0, y: 4)
        )
        .padding(.trailing, 20)
        .padding(.bottom, 84) // Position above FAB
    }
    
    private func quickActionButton(title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundColor(.accentColor)
                    .frame(width: 24)
                
                Text(title)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(.primary)
                
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(
                RoundedRectangle(cornerRadius: 10)
                    .fill(Color(uiColor: .systemGray6))
            )
        }
        .buttonStyle(PlainButtonStyle())
    }
}

// MARK: - Preview

struct FloatingAIAssistantButton_Previews: PreviewProvider {
    static var previews: some View {
        ZStack {
            Color(uiColor: .systemBackground)
                .ignoresSafeArea()
            
            VStack {
                Text("File Content Area")
                    .font(.title)
                    .foregroundColor(.secondary)
                
                Spacer()
            }
            
            FloatingAIAssistantButton(
                showingAIAssistant: .constant(false),
                selectedFile: HTMLFile(
                    id: UUID(),
                    fileName: "example.html",
                    fileURL: URL(fileURLWithPath: "/example.html"),
                    lastModified: Date(),
                    isStarred: false,
                    itemType: .file,
                    parentPath: ""
                )
            )
        }
    }
}
