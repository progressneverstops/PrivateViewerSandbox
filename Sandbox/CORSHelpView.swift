//
//  CORSHelpView.swift
//  Private Viewer
//
//  Help view for CORS errors with code examples
//

import SwiftUI

struct CORSHelpView: View {
    @Environment(\.dismiss) var dismiss
    
    var body: some View {
        NavigationView {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    // Header
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundColor(.orange)
                                .font(.title)
                            Text("CORS Error")
                                .font(.title)
                                .bold()
                        }
                        Text("Your server needs to send CORS headers to allow requests from this app.")
                            .foregroundColor(.secondary)
                    }
                    .padding()
                    
                    Divider()
                    
                    // Express.js Example
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Express.js (Node.js)")
                            .font(.headline)
                        
                        CodeBlock(code: """
// Install: npm install cors
const express = require('express');
const cors = require('cors');
const app = express();

// Enable CORS for all routes
app.use(cors());

// Or configure manually:
app.use((req, res, next) => {
  res.header('Access-Control-Allow-Origin', '*');
  res.header('Access-Control-Allow-Methods', 'GET, POST, PUT, DELETE');
  res.header('Access-Control-Allow-Headers', 'Content-Type');
  next();
});

app.listen(3000, () => {
  console.log('Server running on http://localhost:3000');
});
""", language: "javascript")
                    }
                    .padding()
                    
                    // Python Flask Example
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Flask (Python)")
                            .font(.headline)
                        
                        CodeBlock(code: """
# Install: pip install flask-cors
from flask import Flask
from flask_cors import CORS

app = Flask(__name__)
CORS(app)  # Enable CORS for all routes

# Or configure manually:
@app.after_request
def after_request(response):
    response.headers.add('Access-Control-Allow-Origin', '*')
    response.headers.add('Access-Control-Allow-Headers', 'Content-Type')
    response.headers.add('Access-Control-Allow-Methods', 'GET, POST, PUT, DELETE')
    return response

if __name__ == '__main__':
    app.run(port=5000)
""", language: "python")
                    }
                    .padding()
                    
                    // Python HTTP Server (Custom)
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Python HTTP Server (Custom)")
                            .font(.headline)
                        
                        CodeBlock(code: """
# Custom server with CORS support
from http.server import HTTPServer, SimpleHTTPRequestHandler

class CORSRequestHandler(SimpleHTTPRequestHandler):
    def end_headers(self):
        self.send_header('Access-Control-Allow-Origin', '*')
        self.send_header('Access-Control-Allow-Methods', 'GET, POST, OPTIONS')
        self.send_header('Access-Control-Allow-Headers', 'Content-Type')
        super().end_headers()

if __name__ == '__main__':
    server = HTTPServer(('localhost', 8000), CORSRequestHandler)
    print('Server running on http://localhost:8000')
    server.serve_forever()
""", language: "python")
                    }
                    .padding()
                    
                    // Note
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Image(systemName: "info.circle.fill")
                                .foregroundColor(.blue)
                            Text("Note")
                                .font(.headline)
                        }
                        Text("If you can't modify the server code, you'll need to use a proxy or run a CORS-enabled server instead.")
                            .foregroundColor(.secondary)
                    }
                    .padding()
                    .background(Color.blue.opacity(0.1))
                    .cornerRadius(8)
                    .padding(.horizontal)
                }
            }
            .navigationTitle("CORS Help")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") {
                        dismiss()
                    }
                }
            }
        }
    }
}

struct CodeBlock: View {
    let code: String
    let language: String
    
    var body: some View {
        ScrollView(.horizontal, showsIndicators: true) {
            Text(code)
                .font(.system(.caption, design: .monospaced))
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Color(uiColor: .systemGray6))
        .cornerRadius(8)
    }
}
