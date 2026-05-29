# Dependencies

PrivateViewerAI uses Swift Package Manager (SPM) to manage dependencies. Xcode automatically downloads them on first build—no manual setup required.

## Open-Source Packages

All packages are downloaded automatically via SPM. This section documents what they do.

### ML & Inference

| Package | Purpose | Source |
|---------|---------|--------|
| **mlx-swift** | Apple's ML framework for macOS/iOS | [ml-explore/mlx-swift](https://github.com/ml-explore/mlx-swift) |
| **mlx-swift-im** | MLX image handling utilities | [ml-explore/mlx-swift](https://github.com/ml-explore/mlx-swift) |
| **swift-transformers** | Transformer model utilities | Community package |

### Cryptography & Security

| Package | Purpose | Source |
|---------|---------|--------|
| **swift-crypto** | Cryptographic operations | [apple/swift-crypto](https://github.com/apple/swift-crypto) |
| **swift-asn1** | ASN.1 encoding/decoding | [apple/swift-asn1](https://github.com/apple/swift-asn1) |

### Data Structures & Math

| Package | Purpose | Source |
|---------|---------|--------|
| **swift-collections** | Ordered dictionaries, deques, more | [apple/swift-collections](https://github.com/apple/swift-collections) |
| **swift-numerics** | Numerical computing utilities | [apple/swift-numerics](https://github.com/apple/swift-numerics) |

### Templating & Parsing

| Package | Purpose | Source |
|---------|---------|--------|
| **Jinja** | Template engine (used for prompt generation) | Community package |
| **yyison** | YAML/JSON parsing | Community package |

## Download Size & Time

**First build:** ~500MB temporary download, 2-5 minutes (network dependent)  
**Subsequent builds:** Instant (cached locally)

### Breakdown

```
mlx-swift          ~150MB
swift-crypto       ~20MB
swift-collections  ~15MB
swift-asn1         ~10MB
swift-numerics     ~20MB
swift-transformers ~50MB
[Others]           ~50MB
─────────────────
Total              ~315MB
```

## Automatic Download Process

### First Build
```bash
cd HTMLViewer
xcodebuild -resolvePackageDependencies  # Optional: pre-download
open PrivateViewer.xcodeproj
# Build with Cmd+B
```

Xcode automatically:
1. ✅ Checks project dependencies
2. ✅ Downloads from GitHub
3. ✅ Compiles frameworks
4. ✅ Links into your app

### Troubleshooting

**Package download stalls or fails:**
```bash
# Reset package caches
rm -rf ~/Library/Developer/Xcode/DerivedData/
open PrivateViewer.xcodeproj
# Try building again (Cmd+B)
```

**Or in Xcode:**
- File → Packages → Reset Package Caches
- Then Product → Build (Cmd+B)

**Specific package won't download:**
- Check your internet connection
- Verify GitHub is accessible
- Try updating Xcode to latest version

## What's NOT Included

❌ **LocalSynthesis** - Proprietary optimization engine (not open-source)  
❌ **stable-diffusion-local** - Proprietary image generation (not open-source)

These are available as optional paid add-ons for production optimization.

## Adding New Packages

To add a new Swift Package dependency:

1. **In Xcode:**
   - File → Add Packages
   - Enter GitHub URL (e.g., `https://github.com/username/package.git`)
   - Select version/branch
   - Choose target: **PrivateViewer**
   - Click Add

2. **Verify it works:**
   ```bash
   xcodebuild -scheme PrivateViewer -configuration Debug
   ```

3. **Commit to git:**
   ```bash
   git add PrivateViewer.xcodeproj/project.pbxproj
   git commit -m "Add [PackageName] dependency"
   ```

## License Compatibility

All included packages are compatible with AGPL v3:
- ✅ Swift packages (BSD/Apache licensed)
- ✅ Apple-provided packages (open source)
- ✅ Community packages (permissive licenses)

See individual package repositories for details.

## Performance Notes

### On Constrained Hardware

- **iPhone 12+:** All packages work smoothly
- **iPad Air 3+:** All packages work smoothly
- **Older devices:** May be slow during first build, but no functional issues

### Build Time

- **Clean build:** ~3-5 minutes (first time)
- **Incremental build:** <30 seconds
- **With `precompiled` optimizations:** Can be reduced to ~1 minute

## Related Documentation

- [iOS_SETUP.md](./iOS_SETUP.md) - Full development setup
- [ARCHITECTURE.md](./ARCHITECTURE.md) - How packages are used
- [README.md](./README.md) - Project overview

---

**All packages auto-download on first build. No manual action required.**
