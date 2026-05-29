//
//  ESMAuthorizationView.swift
//  Private Viewer
//
//  Modal view for requesting internet authorization for ESM imports
//

import SwiftUI

struct ESMAuthorizationView: View {
    let moduleURL: String
    let onAuthorize: (Bool) -> Void
    @Environment(\.dismiss) var dismiss
    
    var body: some View {
        NavigationView {
            VStack(spacing: 20) {
                Image(systemName: "lock.shield")
                    .font(.system(size: 60))
                    .foregroundColor(.orange)
                    .padding(.top, 40)
                
                Text("Internet Access Required")
                    .font(.title2)
                    .fontWeight(.bold)
                
                Text("This code wants to import a module from the internet:")
                    .font(.body)
                    .multilineTextAlignment(.center)
                    .foregroundColor(.secondary)
                
                Text(moduleURL)
                    .font(.system(.body, design: .monospaced))
                    .padding()
                    .background(Color.gray.opacity(0.1))
                    .cornerRadius(8)
                    .padding(.horizontal)
                
                Text("This requires an active internet connection. Allow this import?")
                    .font(.body)
                    .multilineTextAlignment(.center)
                    .foregroundColor(.secondary)
                    .padding(.horizontal)
                
                Spacer()
                
                VStack(spacing: 12) {
                    Button(action: {
                        onAuthorize(true)
                        dismiss()
                    }) {
                        Text("Allow Internet Access")
                            .font(.headline)
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding()
                            .background(Color.blue)
                            .cornerRadius(10)
                    }
                    
                    Button(action: {
                        onAuthorize(false)
                        dismiss()
                    }) {
                        Text("Deny")
                            .font(.headline)
                            .foregroundColor(.red)
                            .frame(maxWidth: .infinity)
                            .padding()
                            .background(Color.gray.opacity(0.1))
                            .cornerRadius(10)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 40)
            }
            .navigationTitle("ESM Import Authorization")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

