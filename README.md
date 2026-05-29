<p align="center">
  <img src="docs/assets/og-image.png" alt="Mulberry IDE — The IDE That Stays on Your Device" width="100%">
</p>

# PrivateViewerAI

**Local AI that actually works on your device.**

🔒 **Privacy-first:** No cloud, no data leaves your device  
📱 **Works on iOS:** The only full IDE + AI that runs on iPhone/iPad  
💻 **Full IDE:** Editor, file explorer, terminal, all in one  
⚡ **Constrained hardware:** Optimized to run on 2GB+ RAM  
🔌 **Plug in any model:** OpenAI, Mistral, OpenRouter, or local (Phi-3)  
🛡️ **Sandboxed execution:** AI edits your code via DSL, you review before applying  

## Why This Exists

Most AI tools assume cloud. **PrivateViewerAI brings them home.**

| Approach | Privacy | Hardware | IDE | Cost |
|----------|---------|----------|-----|------|
| Cloud AI | ❌ Data sent to servers | ✅ Any device | ❌ Limited | $ Subscription |
| GitHub Copilot | ❌ Sent to GitHub | ✅ Any device | ✅ (In VS Code) | $ Subscription |
| PrivateViewerAI | ✅ Local only | ✅ Even iOS | ✅ Full IDE | Free + optional |

**The catch?** We keep the optimization engine that makes it work on constrained hardware closed-source. That funds development. You get the framework free, optimization as optional add-on.

See [CONTRIBUTING.md](./CONTRIBUTING.md) for how we balance open and closed.

## What You Get

### Free (Open Source)
- ✅ Full IDE framework (editor, explorer, terminal)
- ✅ Sandbox system (safe code execution)
- ✅ Model integration layer
- ✅ Complete source code (~103 files)
- ✅ Documentation and examples
- ✅ Community support

### Paid (Optional - Not Ready Yet)
- Pre-optimized model packs for specific hardware
- Cloud-based model governance (optional)
- Enterprise support

**You can use this completely free.** Paid features are optional.

## Dependencies

PrivateViewerAI uses **Swift Package Manager (SPM)** for all dependencies. Xcode automatically downloads them on first build—no manual setup required.

**Main packages:** MLX (on-device inference), Swift crypto & security, ML transformers

📦 **First build:** ~500MB download, 2-5 minutes  
⚡ **Subsequent builds:** Instant (cached)

See [DEPENDENCIES.md](./DEPENDENCIES.md) for the complete list and troubleshooting.

## Quick Start (5 Minutes)

### Requirements
- iPhone 12+ or iPad (4GB+ RAM) / macOS 13+
- Xcode 15.0+

### Install
```bash
git clone https://github.com/progressneverstops/PrivateViewerAI.git
cd PrivateViewerAI/HTMLViewer
open PrivateViewer.xcodeproj
```

### Run
1. Select simulator or device (top-left dropdown in Xcode)
2. Press Cmd+R to build and run
3. Done! App appears on device/simulator

See [iOS_SETUP.md](./iOS_SETUP.md) for detailed setup.

## How It Works

### 1. You write code
Editor with syntax highlighting, file explorer, terminal.

### 2. You ask AI for help
"Fix this bug" or "Add error handling"

### 3. AI proposes changes via DSL
```json
{
  "op": "replace_text",
  "path": "main.swift",
  "find": "old code",
  "replace": "new code"
}
```

### 4. You review and confirm
See exactly what will change before it happens.

### 5. Change is applied
File is updated. Logged for audit trail.

**Why this way?** Safe. Explicit. Auditable. See [SANDBOX.md](./SANDBOX.md).

<p align="center">
  <img src="docs/assets/og-launch.png" alt="Mulberry IDE — AI That Lives on Your Device" width="100%">
</p>

## AI Providers

Choose what works for you:

**Cloud-Based (Requires API Key)**
- **OpenAI** - Most capable, fastest
- **Mistral** - Open-source, cost-effective
- **OpenRouter** - 300+ models in one API

**Local (Experimental)**
- **Phi-3 (iOS 18+)** - True local inference, no cloud

**Free Tier**
- **Zazu** - Free model rotation (Mulberry IDE users)

Pick any provider. Mix and match. No vendor lock-in.

## Features

### IDE
- 📝 Full text editor with syntax highlighting
- 📁 File explorer and project management
- 🔍 Search and navigation
- 🖥️ Terminal emulation
- 🐞 Debug console
- 🎨 Light/dark themes

### AI Assistant
- 💬 Chat interface
- 🤖 Multiple AI models
- 🔄 Streaming responses
- 📝 Code generation and editing
- 📚 Context-aware suggestions
- 🎯 Domain-specific optimization

### Safety
- 🛡️ Sandboxed code execution (DSL-based)
- 🔒 All processing stays local (your choice of cloud provider)
- 📋 Audit trail of all changes
- ✓ You review before applying

## Architecture

**Three layers:**

1. **IDE Framework** - Editor, file management, UI
2. **AI Integration** - Multiple providers, streaming, context
3. **Execution Sandbox** - Safe code modifications via DSL

See [ARCHITECTURE.md](./ARCHITECTURE.md) for deep dive.

## Documentation

- **[ARCHITECTURE.md](./ARCHITECTURE.md)** - How the system works
- **[iOS_SETUP.md](./iOS_SETUP.md)** - Development environment
- **[SANDBOX.md](./SANDBOX.md)** - Safe code execution model
- **[CONTRIBUTING.md](./CONTRIBUTING.md)** - How to contribute

## Contributing

We welcome contributions to:
- IDE framework improvements
- New model integrations
- Documentation
- Bug fixes
- Performance optimizations

See [CONTRIBUTING.md](./CONTRIBUTING.md) for guidelines.

We keep proprietary: the optimization algorithms that make this work on constrained hardware. They fund development. Open source respects closed source when it's sustainable.

## Roadmap

### v0.1.0 (Current - Alpha)
- ✅ IDE framework
- ✅ Multiple AI providers (cloud-based)
- ✅ Sandbox execution (DSL-based)
- ✅ iOS support (iPhone, iPad)
- ⚠️ macOS support (in development)

### v0.2.0 (Next)
- 🚧 Local inference (Phi-3 on MLX, iOS 18+)
- 🚧 Model optimization packs
- 🚧 macOS release

### v0.3.0+
- 📋 ONNX model support
- 📋 Plugin system
- 📋 Advanced model routing
- 📋 Cloud governance (optional)

## Licensing

**Dual licensed:** AGPL-3.0 + Commercial.

- ✅ **AGPL-3.0** — Free for personal, commercial, and research use. Modifications must be shared under AGPL if you distribute or provide the software as a network service.
- ✅ **Commercial License** — For organizations that cannot comply with AGPL. Permits proprietary modifications and closed-source deployment.

See [LICENSE](./LICENSE) for AGPL terms and [COMMERCIAL_LICENSE.md](./COMMERCIAL_LICENSE.md) for commercial options.

## FAQ

**Q: Is it really free?**  
A: Yes. The full framework is free under AGPL-3.0. A commercial license is available for organizations whose legal teams can't accept AGPL.

**Q: Does it work offline?**  
A: Yes. Local AI model runs entirely on-device. Cloud AI providers are optional via BYOK.

**Q: Is my code private?**  
A: Yes. Everything stays on your device. You choose whether to use local AI or bring your own cloud API key.

**Q: Can I use this commercially?**  
A: Yes, under AGPL-3.0. If you modify and provide as a service, modifications must be shared. If that doesn't work for you, the commercial license removes that obligation.

**Q: Why AGPL instead of MIT or Apache?**  
A: AGPL ensures improvements come back to the community. It also creates a clear value path — organizations that need proprietary modifications can purchase a commercial license, which funds continued development.

**Q: What about PrivateViewerMac (macOS)?**  
A: In development. Will be released in v0.2.0.

## Performance

**Model inference on iPhone 15:**
- Small models (< 1B params): 50-200ms
- Medium models (3-7B): 200-500ms
- Large models (13B+): 1-5 seconds

Heavily depends on quantization and model size. See [ARCHITECTURE.md](./ARCHITECTURE.md) for optimization details.

## Security

✅ **What we protect:**
- Local computation (no cloud unless you choose)
- File system boundaries (can't access outside workspace)
- Code review before execution (DSL-based)
- Network isolation (no unauthorized requests)

⚠️ **What's your responsibility:**
- Securing API keys (store them locally, never commit)
- Trusting the workspace folder (it's sandboxed, not restricted)
- Auditing AI output (we can't guarantee correctness)

See [SANDBOX.md](./SANDBOX.md) for security model.

## Getting Help

- **Setup issues:** See [iOS_SETUP.md](./iOS_SETUP.md)
- **How it works:** See [ARCHITECTURE.md](./ARCHITECTURE.md)
- **Contributing:** See [CONTRIBUTING.md](./CONTRIBUTING.md)
- **Questions:** [Open a discussion](https://github.com/progressneverstops/PrivateViewerAI/discussions)
- **Bugs:** [Open an issue](https://github.com/progressneverstops/PrivateViewerAI/issues)

## Community

- 💬 [Discussions](https://github.com/progressneverstops/PrivateViewerAI/discussions) - Ask questions
- 🐛 [Issues](https://github.com/progressneverstops/PrivateViewerAI/issues) - Report bugs
- ⭐ [Star on GitHub](https://github.com/progressneverstops/PrivateViewerAI) - Show your support
- 🔗 Share - Tell a friend

## Credits

Built by someone tired of AI tools leaking data to the cloud. Privacy should be default, not premium.

## License

GNU Affero General Public License v3.0

**TL;DR:** Free and open source. Modifications must be shared if provided as a service.

---

**Local AI that works. On your device. No compromises.**

[📖 Start with iOS Setup](./iOS_SETUP.md) | [🏗️ See Architecture](./ARCHITECTURE.md) | [🤝 Contribute](./CONTRIBUTING.md)
# PrivateViewerSandbox
