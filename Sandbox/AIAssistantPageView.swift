//
//  AIAssistantPageView.swift
//  Private Viewer
//
//  Standalone AI Assistant page that can be navigated to independently
//

import SwiftUI

struct AIAssistantPageView: View {
    let file: HTMLFile?
    @Environment(\.dismiss) private var dismiss
    
    var body: some View {
        Group {
            if let file = file {
                AIAssistantView(file: file)
            } else {
                VStack(spacing: 16) {
                    Image("bird-icon")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 60, height: 60)
                        .opacity(0.5)
                    Text("AI Assistant")
                        .font(.title2)
                        .fontWeight(.semibold)
                    Text("Select a file to start using AI Assistant")
                        .font(.body)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .navigationTitle("AI Assistant")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .navigationBarLeading) {
                        Button("Close") {
                            dismiss()
                        }
                    }
                }
            }
        }
    }
}
