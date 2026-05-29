# Contributing to PrivateViewerAI

PrivateViewerAI is open source because **privacy and IDE frameworks should be free and transparent**.

## The Model

**Open:** Everything you see here—the IDE, the sandbox, the context filtering, the architecture.

**Closed:** The optimization engine that makes this work on constrained hardware. That funds development.

Think of it like:
- **Open:** Linux kernel
- **Closed:** NVIDIA's CUDA optimization layer

Both valuable. Different business models.

## What You Can Contribute

### IDE Framework
- Editor features, syntax highlighting
- File explorer, terminal improvements
- UI/UX enhancements
- Accessibility improvements

### Model Integration
- New provider support (Anthropic API, etc.)
- New model formats (ONNX, etc.)
- Better model selection logic
- Example integrations

### Documentation
- Guides and tutorials
- Architecture explanations
- Setup troubleshooting
- Use case examples

### Governance Systems
- Custom model routing logic
- Provider selection strategies
- Context optimization approaches
- Performance monitoring

### Testing
- Unit tests for DSL operations
- Integration tests for providers
- Performance testing
- Device compatibility testing

## What We Keep Proprietary

We don't accept PRs for:
- Model weight optimization algorithms
- Hardware-specific tuning heuristics
- Proprietary context filtering algorithms
- Performance profiling data

**Why?** These fund development. They're genuinely valuable (2-3x speedup on constrained hardware). We're happy to:
- Sell them as model packs ($9.99/month)
- License them to enterprise
- Collaborate with researchers under NDAs

## Code of Conduct

- **Respect:** Everyone here is volunteering or building a business
- **Honesty:** Be direct about what you're doing and why
- **Pragmatism:** Not everything gets merged; we have a vision
- **Kindness:** Disagreements are professional, not personal

## Getting Started

### 1. Fork & Clone
```bash
git clone https://github.com/YOUR_USERNAME/PrivateViewerAI.git
cd PrivateViewerAI/HTMLViewer
```

### 2. Set Up Development
```bash
# Open in Xcode
open PrivateViewer.xcodeproj

# Or build from command line
xcodebuild -scheme PrivateViewer -configuration Debug
```

See [iOS_SETUP.md](./iOS_SETUP.md) for full instructions.

### 3. Make Your Changes
- Create a feature branch: `git checkout -b feature/my-feature`
- Follow code style (see below)
- Add tests if applicable
- Update docs if you're changing behavior

### 4. Submit Pull Request
- Clear title describing the change
- Explanation of why this matters
- Tests or manual testing evidence
- Link to related issues

## Code Style

### Swift Conventions
```swift
// Use SwiftUI modern syntax
struct MyView: View {
    @State private var count = 0
    
    var body: some View {
        VStack {
            Text("Count: \(count)")
            Button("Increment") { count += 1 }
        }
    }
}

// Clear names
let messageContent = "Hello"  // ✓ Clear
let msg = "Hello"            // ✗ Unclear

// Functions under 50 lines when possible
func processInput() -> String {
    // ...
}

// Comments for why, not what
// Retry with exponential backoff to handle rate limits
let delay = baseDelay * pow(2.0, Double(attempt))

// Don't comment the obvious
let isValid = email.contains("@")  // ✓ Clear from code
// Check if email is valid    // ✗ Obvious
```

### File Organization
```swift
// MARK: - Views
struct MyView: View { }

// MARK: - Models
struct MyData: Codable { }

// MARK: - Helpers
func helper() { }
```

### Import Organization
```swift
// Standard library first
import Foundation

// Then Apple frameworks
import SwiftUI
import Combine

// Then third-party
// (none currently)

// No blank line after imports
struct MyView: View { }
```

## Testing

### Unit Tests
```swift
func testQueryAnalyzerActivation() {
    let score = QueryAnalyzer.activate(query: "fix the bug in my code")
    XCTAssert(score > 0.5)
}
```

### Manual Testing
1. Build and run on simulator or device
2. Test the feature you changed
3. Check for UI glitches or crashes
4. Verify on iPhone 12 and iPad

### Performance Testing
```bash
# Profile performance
xcodebuild -scheme PrivateViewer -configuration Release \
  -derivedDataPath /tmp/build | grep "Linking\|ld warning"
```

## Documentation

Update docs when you change behavior:

- **New feature?** → Add to [ARCHITECTURE.md](./ARCHITECTURE.md)
- **New DSL operation?** → Add to [SANDBOX.md](./SANDBOX.md)
- **Setup changes?** → Update [iOS_SETUP.md](./iOS_SETUP.md)
- **Docs typo?** → Fix it!

## Review Process

### What We Look For
1. **Correctness** - Does it actually work?
2. **Tests** - Do you have evidence?
3. **Style** - Matches the codebase?
4. **Scope** - One feature per PR?
5. **Documentation** - Is it clear for others?

### What Usually Gets Rejected
- "Optimizations" without evidence
- Large refactors without discussion first
- Proprietary code (will be asked to remove)
- Changes that break existing features

### Typical Timeline
- **0-24h:** Review begins
- **1-3 days:** First feedback
- **3-5 days:** Resolution
- **1 week:** Merge or close

## Types of Contributions

### Bug Reports
[Open issue on GitHub](https://github.com/progressneverstops/PrivateViewerAI/issues)
- Clear title
- Steps to reproduce
- Device/iOS version
- Screenshots if UI-related

### Feature Requests
[Start a discussion](https://github.com/progressneverstops/PrivateViewerAI/discussions)
- What problem does this solve?
- Who else would benefit?
- How would it work?
- Open to alternatives?

### Documentation
Edit `.md` files directly or open PR with improvements.

### Code
See "Getting Started" section above.

## Building for Testing

### On Your Device
```bash
# Debug build (fast, for testing)
xcodebuild -scheme PrivateViewer -configuration Debug \
  -destination 'generic/platform=iOS' -allowProvisioningUpdates
```

### On Simulator
```bash
# Simulator build (instant)
xcodebuild -scheme PrivateViewer -configuration Debug \
  -destination 'platform=iOS Simulator,name=iPhone 15'
```

## Common Tasks

### Adding a New View
1. Create `MyNewView.swift`
2. Implement `struct MyNewView: View`
3. Add `#Preview` for SwiftUI preview
4. Integrate into parent view
5. Test on device

### Adding a New AI Provider
1. Extend `AIProvider` enum in `AIManager.swift`
2. Add case to `apiEndpoint` property
3. Implement request formatting
4. Handle response parsing
5. Test with actual API

### Fixing a Bug
1. Add a test that reproduces the bug
2. Fix the code
3. Verify test passes
4. Run full test suite
5. Submit PR with test + fix

## Questions?

- **Development:** Check [ARCHITECTURE.md](./ARCHITECTURE.md)
- **How sandbox works:** See [SANDBOX.md](./SANDBOX.md)
- **Setup issues:** See [iOS_SETUP.md](./iOS_SETUP.md)
- **General:** [Open a discussion](https://github.com/progressneverstops/PrivateViewerAI/discussions)

## Why This Model Works

**For us:**
- Open-source mindshare (free marketing, community trust)
- Proprietary optimization (sustainable revenue)
- Researcher collaboration (advances the field)

**For you:**
- Free, open-source IDE (no paywall)
- Can audit the code (privacy guarantee)
- Can fork if needed (no vendor lock-in)
- Option to buy optimization (we benefit from scale)

It's an honest model. We're not pretending to be fully free. We're not locking features behind subscriptions either.

---

**Thank you for building with us.** 🎉

Privacy and local AI are genuinely important. Your contribution helps make them real.
