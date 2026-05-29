# iOS Development Setup

Build and run PrivateViewerAI on your device.

## System Requirements

### Minimum
- **Xcode**: 15.0 or later
- **iOS**: 16.0+ target
- **Device**: iPhone 12+ or iPad Air 3+ (4GB+ RAM recommended)
- **Disk**: 2GB free space for app + dependencies

### Recommended
- **Xcode**: Latest (15.4+)
- **macOS**: 13.0+ (Intel or Apple Silicon)
- **Device**: iPhone 14+ or iPad (2024)
- **RAM**: 8GB+ for Xcode compilation

## Installation

### 1. Clone Repository
```bash
git clone https://github.com/progressneverstops/PrivateViewerAI.git
cd PrivateViewerAI/HTMLViewer
```

### 2. Open in Xcode
```bash
open PrivateViewer.xcodeproj
```

Or drag the `.xcodeproj` to Xcode.

### 3. Select Team for Signing
1. **Xcode** → **PrivateViewer** (left sidebar)
2. **Signing & Capabilities** tab
3. Under **Team** dropdown, select your Apple Developer Team
4. If you don't have a team:
   - Use **"Add Account"** to sign in with Apple ID
   - Or use **"Create Apple ID"** for a free team

### 4. Select Simulator or Device
1. Top-left dropdown (shows device/simulator)
2. Choose target:
   - **Simulator**: `iPhone 15` (fastest for testing)
   - **Device**: Your connected iPhone
3. Connect device via USB if needed

### 5. Build
```bash
# Keyboard shortcut
Cmd+B

# Or from menu
Product → Build
```

### 6. Run
```bash
# Keyboard shortcut
Cmd+R

# Or from menu
Product → Run
```

**First build:** ~2-5 minutes (compiles SwiftUI, dependencies)  
**Subsequent builds:** ~10-30 seconds (incremental)

## Managing Dependencies (Swift Package Manager)

PrivateViewerAI uses Swift Package Manager for all dependencies. **Xcode handles everything automatically.**

### First Build (Automatic)

When you build for the first time:
1. Xcode detects required packages
2. Downloads from GitHub (~500MB)
3. Compiles frameworks
4. Links into your app

**This happens automatically—just build normally (Cmd+B).**

### What Gets Downloaded

Main packages (auto-managed by SPM):
- **mlx-swift** - On-device ML inference
- **swift-crypto** - Cryptography
- **swift-collections** - Data structures
- [+ 6 more - see DEPENDENCIES.md](./DEPENDENCIES.md)

### Pre-Download (Optional)

To download dependencies before opening Xcode:
```bash
cd HTMLViewer
xcodebuild -resolvePackageDependencies
```

Then open normally:
```bash
open PrivateViewer.xcodeproj
```

### If Downloads Stall

**In Terminal:**
```bash
rm -rf ~/Library/Developer/Xcode/DerivedData/
open PrivateViewer.xcodeproj
# Build again (Cmd+B)
```

**Or in Xcode:**
1. File → Packages → Reset Package Caches
2. Product → Build (Cmd+B)

### Network Issues

- **Behind corporate proxy?** Configure in Xcode preferences
- **GitHub blocked?** VPN may be needed
- **On slow internet?** First build takes 5-10 minutes

See [DEPENDENCIES.md](./DEPENDENCIES.md) for complete troubleshooting.

## Project Structure

```
PrivateViewer.xcodeproj/
├── project.pbxproj          # Build configuration
├── project.xcworkspace/     # Workspace (if using pods)
└── xcshareddata/            # Shared settings

HTMLViewer/                  # Source code
├── *.swift                  # 103 Swift files
├── Assets.xcassets/         # Images, icons, colors
├── Preview Content/         # SwiftUI previews
└── [View files, Managers, etc.]

Info.plist                   # App metadata
```

## Build Configuration

### Targets
- **PrivateViewer** - Main iOS app
- **PrivateViewerTests** - Unit tests (if included)

### Schemes
- **PrivateViewer** - Development build
- **PrivateViewer Release** - Optimized build (if available)

## Building for Different Configurations

### Debug Build (Development)
```bash
xcodebuild -scheme PrivateViewer -configuration Debug
```
- Fast compilation
- Includes debug symbols
- Slower at runtime
- **Use for:** Testing, development

### Release Build (Optimized)
```bash
xcodebuild -scheme PrivateViewer -configuration Release
```
- Slower compilation
- Optimized for speed
- Smaller app size
- **Use for:** Testing performance, distribution

## Testing on Device

### Physical iPhone

**Step 1: Connect Device**
- Plug iPhone into Mac via USB
- Tap **Trust** on iPhone when prompted
- Device should appear in Xcode's device list

**Step 2: Select Device**
- Top-left dropdown → Your iPhone name
- Status shows "Ready to Build"

**Step 3: Build & Run**
```bash
Cmd+R
```

**App Installation:**
- Xcode installs app to your device
- App appears on home screen
- Tap to open

### iPad
Same process as iPhone. iPad will show in device list.

### Simulator

**Step 1: Launch Simulator**
Xcode launches automatically, or:
```bash
xcrun simctl list
# Note an iPhone simulator name
open -a Simulator
```

**Step 2: Select Simulator**
- Top-left dropdown → Simulator name (e.g., "iPhone 15")
- Look for blue simulator badge

**Step 3: Build & Run**
```bash
Cmd+R
```

**Advanced:** Test on multiple simulators simultaneously
```bash
# Run on 2 simulators
open -a Simulator --args -SimulatorWindowCenter 100,100
open -a Simulator --args -SimulatorWindowCenter 500,500
```

## Debugging

### Console Output
See all `print()` statements:
```
View → Debug Area → Show Console (Cmd+Shift+C)
```

### Breakpoints
1. Click line number to set breakpoint
2. Run app (Cmd+R)
3. When paused, inspect variables in Debug Area

### Inspecting State
```swift
// In code
print("State: \(stateManager.currentFile)")

// In console
po stateManager.currentFile
```

### View Hierarchy Debugger
```
Debug → View Hierarchy
```
Shows rendered SwiftUI hierarchy and values.

## Troubleshooting

### "Team is not available" Error
**Problem:** Code signing issue.

**Solution:**
1. Go to **Signing & Capabilities**
2. Select a valid Apple ID from **Team** dropdown
3. If error persists: `Cmd+Shift+K` (clean), then rebuild

### "iPhone is locked" Error
**Problem:** Device locked, or trust not established.

**Solution:**
1. Unlock iPhone
2. Tap **Trust** if prompted
3. Reconnect USB if needed
4. Try Cmd+R again

### Build Fails with "Swift Compiler Error"
**Problem:** Code compilation error.

**Solution:**
1. Check error message in Issue Navigator (left panel)
2. Click error to jump to line
3. Fix the issue
4. Rebuild (Cmd+B)

**Common issues:**
- Missing `import` statement
- Syntax error (missing `;`, bracket mismatch)
- Type mismatch
- Undefined variable

### "Simulator Crashed" or "App Not Installed"
**Problem:** Simulator state corrupted.

**Solution:**
```bash
# Reset simulator
xcrun simctl erase all

# Or reset specific simulator
xcrun simctl erase "iPhone 15"

# Then rebuild and run
Cmd+R
```

### "Not enough disk space"
**Problem:** Xcode or simulator needs space.

**Solution:**
```bash
# Clear derived data
rm -rf ~/Library/Developer/Xcode/DerivedData/*

# Clear simulator data
xcrun simctl delete all
```

### App Crashes on Startup
**Problem:** Runtime error.

**Solutions:**
1. Check Console (Cmd+Shift+C) for error message
2. Verify iOS target is 16.0+
3. Verify device has 4GB+ RAM
4. Try clean build: `Cmd+Shift+K` then `Cmd+B`

### Model Loading Fails
**Problem:** CoreML or MLX model not found.

**Solutions:**
1. Verify model file exists in Assets.xcassets
2. Check model file is added to target membership
3. Verify model format (`.mlmodel` for CoreML)
4. Check model can load: `MLModel(contentsOf:)` doesn't throw

## Performance Optimization

### Compile Time
```bash
# Show compile time per file
xcodebuild -scheme PrivateViewer -configuration Debug \
  -showBuildTimingSummary
```

**Common slow files:** SwiftUI views with complex logic. Break into smaller components.

### Runtime Performance
Use Instruments:
```
Product → Profile (Cmd+I)
```

Available tools:
- **Time Profiler** - CPU usage
- **Memory Leaks** - Memory issues
- **System Trace** - System interactions
- **Core ML Tool** - Model performance

### App Size
Build and check binary size:
```bash
xcodebuild -scheme PrivateViewer -configuration Release \
  | grep -E "Linking|ld warning"
```

## Continuous Integration

### GitHub Actions (Coming Soon)
```yaml
name: iOS Build
on: [push, pull_request]
jobs:
  build:
    runs-on: macos-latest
    steps:
      - uses: actions/checkout@v3
      - name: Build
        run: xcodebuild -scheme PrivateViewer
```

### Local Testing Before Commit
```bash
# Clean build
Cmd+Shift+K

# Rebuild
Cmd+B

# Run tests (if available)
Cmd+U

# Check for warnings
xcodebuild | grep warning
```

## Distribution

### TestFlight (Beta Testing)
1. **Archive:** Product → Archive
2. **Organizer:** Cmd+Shift+2 → Archives
3. **Distribute:** Select archive → Distribute App
4. **TestFlight:** Follow prompts to upload to TestFlight
5. **Invite Testers:** Via TestFlight website

### App Store (Production)
1. Create app listing in App Store Connect
2. Configure app info (screenshots, description, etc.)
3. Build and archive
4. Upload via Xcode or Transporter
5. Submit for review

## Resources

- [Apple Developer Documentation](https://developer.apple.com/documentation/)
- [SwiftUI Tutorials](https://developer.apple.com/tutorials/swiftui)
- [Xcode Help](https://help.apple.com/xcode/)
- [iOS Release Notes](https://developer.apple.com/ios/release-notes/)

## Getting Help

- **Build errors:** Check the Issue Navigator
- **Runtime crashes:** Check Console output
- **Design questions:** See [ARCHITECTURE.md](./ARCHITECTURE.md)
- **Sandbox execution:** See [SANDBOX.md](./SANDBOX.md)
- **Contributing:** See [CONTRIBUTING.md](./CONTRIBUTING.md)

---

**Happy building! 🚀**

If you run into issues, check the error message carefully—Xcode usually points to the exact problem.
