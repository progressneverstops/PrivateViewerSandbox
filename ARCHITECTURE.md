# PrivateViewerAI Architecture

Real-world iOS architecture for local AI + IDE framework.

## System Overview

```
┌─────────────────────────────────────────────────────┐
│              iOS App (SwiftUI)                      │
│  ContentView, BrowserView, CodeEditorView           │
├─────────────────────────────────────────────────────┤
│         AI Assistant Layer                          │
│  AIAssistantView, AIManager, AIInteractionLogger    │
├─────────────────────────────────────────────────────┤
│        Workspace & Execution Layer                  │
│  HTMLFileManager, WorkspaceDSLExecutor              │
├─────────────────────────────────────────────────────┤
│     Context & Query Analysis Layer                  │
│  QueryAnalyzer, ContextFilter, KeywordManager       │
├─────────────────────────────────────────────────────┤
│      Provider Integration Layer                     │
│  AIManager (OpenAI, Mistral, OpenRouter, Local)     │
├─────────────────────────────────────────────────────┤
│          File System & I/O                          │
│  FileManager, DocumentDirectory, Workspace Root     │
└─────────────────────────────────────────────────────┘
```

## Core Components

### 1. UI Layer (SwiftUI Views)

**Main Views:**
- `ContentView.swift` - App root, tab navigation
- `CodeEditorView.swift` - Text editor with syntax highlighting
- `BrowserView.swift` - Web content viewer
- `AIAssistantView.swift` - Chat interface for AI interaction

**Supporting Views:**
- `ConsoleLogView.swift` - Terminal output display
- `AIModelPickerView.swift` - Model selection UI
- `AIProvidersSettingsView.swift` - API key configuration
- `CORSHelpView.swift` - CORS debugging help

### 2. AI Manager (Core Logic)

**AIManager.swift** (234KB - largest file)
- Handles all API communication (OpenAI, Mistral, OpenRouter, local)
- Message history and conversation state
- Token counting and context window management
- Streaming response handling
- Error recovery

**Extensions:**
- `AIManager+ContextFiltering.swift` - Semantic context filtering
- `AIManager+AdaptiveContext.swift` - Dynamic context adaptation
- `AIManager+SemanticTruncation.swift` - Intelligent context truncation

**Purpose:** Abstract away provider differences, route to best available model

### 3. Workspace & Execution

**WorkspaceDSLExecutor.swift**
- Executes AI-generated DSL programs
- Operations: `replace_text`, `insert_after`, `insert_before`, `append`, `read_file`, `list_files`
- Returns modified file content for user review
- Constrained to workspace root directory

**HTMLFileManager.swift**
- Loads/saves files from DocumentDirectory
- Tracks workspace root (user-selected folder)
- File enumeration and project structure

**Why DSL?** Safe, explicit, reviewable execution. AI can't run arbitrary code.

### 4. Context & Analysis

**QueryAnalyzer.swift** (NEW - open-source)
- Keyword-based query activation scoring (0.0-1.0)
- Domain categorization (coding, math, healthcare, writing, research)
- Relevance thresholds per domain
- Simple, transparent, reproducible

**ContextFilter.swift**
- Uses QueryAnalyzer for semantic filtering
- Chunks documents into semantic blocks
- Filters by relevance threshold
- Reduces token overhead

**KeywordManager.swift**
- Maintains domain-specific keyword dictionaries
- Integrates with QueryAnalyzer
- Enables domain-aware context selection

### 5. Provider Integration

**Supported AI Providers:**

| Provider | Requires | Status | Use Case |
|----------|----------|--------|----------|
| OpenAI | API Key | Production | Reliable, powerful, fast |
| Mistral | API Key | Production | Cost-effective alternative |
| OpenRouter | API Key | Production | Access to 300+ models |
| Zazu | Free tier | Experimental | Mulberry IDE users only |
| Local (Phi-3) | MLX (iOS 18+) | Experimental | True local inference, no cloud |

**APIEndpoint Routing:**
```swift
enum AIProvider {
    case openAI      // https://api.openai.com/v1/chat/completions
    case mistral     // https://api.mistral.ai/v1/chat/completions
    case openRouter  // https://openrouter.io/api/v1/chat/completions
    case local       // On-device via MLX (iOS 18+)
}
```

### 6. Logging & Monitoring

**ConsoleLogManager.swift**
- Captures all debug output
- Categorizes logs (JavaScript, AI, errors, etc.)
- Maintains rolling buffer (recent logs only)

**AIInteractionLogger.swift**
- Logs every AI interaction
- Tracks token usage, latency, provider
- Enables usage analytics
- Persistent storage for history

**VersionTrackingManager.swift**
- Monitors app and system versions
- Tracks feature availability
- Handles deprecation warnings

### 7. Supporting Services

**Manager Classes:**
- `BrowserManager` - WebView state and navigation
- `TerminalManager` - Command execution and output capture
- `PythonManager` - Python code execution (via WorkspaceDSL)
- `OCRManager` - Text extraction from images
- `TTSManager` - Text-to-speech for accessibility
- `FontCacheManager` - Font loading and caching
- `ResourceDownloadManager` - Asset and model downloads
- `IntegrityManager` - File integrity checking

## Data Flow

### User Query → AI Response

```
User Input
    ↓
[AIAssistantView captures text]
    ↓
[AIManager.sendMessage()]
    ↓
[ContextFilter: select relevant context using QueryAnalyzer]
    ↓
[Build request: system prompt + context + query]
    ↓
[Call AIProvider (OpenAI/Mistral/etc)]
    ↓
[Stream response back to UI]
    ↓
[Parse response: is it a DSL program?]
    ↓
If DSL: [WorkspaceDSLExecutor runs it, shows result for review]
If text: [Display directly in chat]
```

### File Modification Flow

```
AI generates DSL program:
{
  "op": "replace_text",
  "path": "src/main.swift",
  "find": "old code",
  "replace": "new code"
}
    ↓
[WorkspaceDSLExecutor validates & executes]
    ↓
[Returns modified file content]
    ↓
[User reviews changes]
    ↓
[User confirms or rejects]
    ↓
[File saved to workspace]
```

## Key Design Decisions

### 1. DSL-Based Execution (Not Direct Code)
- **Why:** Safe, auditable, reversible
- **Tradeoff:** Limited to predefined operations
- **Benefit:** Users see exactly what will change before it happens

### 2. Provider Abstraction
- **Why:** Not locked into one API provider
- **How:** AIManager switches providers transparently
- **Future:** Add local inference (MLX) as first-class provider

### 3. Context Filtering via Keywords
- **Why:** Reduce token overhead without losing relevance
- **How:** QueryAnalyzer scores chunks by domain relevance
- **Tradeoff:** Simple keyword matching (not ML-based in open-source version)

### 4. Streaming UI Updates
- **Why:** Feels responsive, user sees thinking process
- **How:** Combine streaming API calls with SwiftUI @Published updates
- **Constraint:** iOS update latency ~100ms

## Performance Considerations

### Memory
- **Constraint:** 2GB RAM minimum (iOS requirement)
- **Strategy:** Lazy load files, stream API responses, limit message history
- **Monitoring:** ResourceDownloadManager tracks available memory

### API Calls
- **Streaming:** Reduces perceived latency by 30-50%
- **Batching:** Group small requests to reduce overhead
- **Caching:** Simple file-based caching for repeated queries

### Context Window
- **Typical:** 4K-128K tokens (model dependent)
- **Strategy:** Adaptive truncation (SemanticTruncation) + filtering (ContextFilter)
- **Goal:** Stay under 70% of model's context window

## Extension Points

### Adding a New AI Provider
1. Extend `AIProvider` enum
2. Add `apiEndpoint` case
3. Implement request formatting in `AIManager.buildRequest()`
4. Handle response parsing in `AIManager.parseResponse()`

### Custom DSL Operations
1. Add case to `WorkspaceDSLExecutor.execute()`
2. Implement operation logic
3. Return human-readable result string

### Domain-Specific Context
1. Add keywords to `QueryAnalyzer` dictionary
2. Update threshold in `QueryAnalyzer.threshold(for:)`
3. Test with representative queries

## Roadmap

### Current (v0.1)
- ✅ Cloud-based API providers (OpenAI, Mistral, OpenRouter)
- ✅ File editing via DSL
- ✅ Context filtering via keyword analysis
- ✅ IDE framework (editor, browser, terminal)

### v0.2
- 🚧 Local inference (Phi-3 on MLX, iOS 18+)
- 🚧 Model selection optimization
- 🚧 Advanced context adaptation

### v0.3+
- 📋 Plugin system for custom operations
- 📋 Cloud-based model governance (optional)
- 📋 Hardware-specific optimizations

## Dependencies

**Required:**
- SwiftUI (iOS 16+)
- Combine (reactive state)
- Foundation (file I/O, networking)

**Optional:**
- LocalSynthesis (proprietary optimization - not in open-source)
- MLX (Apple Silicon, iOS 18+ - for local inference)

## Related Docs

- [SANDBOX.md](./SANDBOX.md) - Execution safety & constraints
- [iOS_SETUP.md](./iOS_SETUP.md) - Development environment
- [CONTRIBUTING.md](./CONTRIBUTING.md) - Open/proprietary split
