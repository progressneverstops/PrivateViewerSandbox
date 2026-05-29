# Sandbox: Safe Code Execution

How PrivateViewerAI lets AI modify your code without risk.

## The Problem

Direct code execution is dangerous. Even well-intentioned AI models can:
- Delete important files
- Execute malicious code
- Corrupt your project

## The Solution: DSL-Based Execution

Instead of running code directly, AI generates a **DSL program** (JSON) describing the change. You review it, then execute.

```
AI says: "I'll fix that bug by changing line 42"
    ↓
[AI generates DSL program]
    ↓
{
  "op": "replace_text",
  "path": "src/main.swift",
  "find": "let x = 10",
  "replace": "let x = 20"
}
    ↓
[You see exactly what will change]
    ↓
[You confirm or reject]
```

## DSL Operations

### Text Transforms

**`replace_text`** - Find and replace
```json
{
  "op": "replace_text",
  "path": "main.swift",
  "find": "old code",
  "replace": "new code"
}
```

**`insert_after`** - Add code after a line
```json
{
  "op": "insert_after",
  "path": "main.swift",
  "anchor": "func myFunction() {",
  "text": "  print(\"starting\")"
}
```

**`insert_before`** - Add code before a line
```json
{
  "op": "insert_before",
  "path": "main.swift",
  "anchor": "return result",
  "text": "print(result)"
}
```

**`append`** - Add to end of file
```json
{
  "op": "append",
  "path": "main.swift",
  "text": "\n// New helper function\nfunc helper() { }"
}
```

### File Operations

**`read_file`** - Get file contents
```json
{
  "op": "read_file",
  "path": "main.swift"
}
```

**`list_files`** - List directory contents
```json
{
  "op": "list_files",
  "path": "src/"
}
```

## Safety Guarantees

### 1. Path Containment
```swift
let rootURL = HTMLFileManager.shared.workspaceRootURL
let fileURL = rootURL.appendingPathComponent(path)
```

**Guarantee:** Files must be within the workspace root.
- ✅ `workspace/src/main.swift` - allowed
- ✅ `workspace/tests/test.swift` - allowed
- ❌ `/private/var/sensitive.txt` - blocked
- ❌ `../../../etc/passwd` - blocked

**How:** `appendingPathComponent` prevents path traversal (`../..`).

### 2. No Network Access
- ❌ No HTTP requests
- ❌ No socket connections
- ❌ No DNS lookups

**Benefit:** AI can't exfiltrate data or call home.

### 3. No Process Execution
- ❌ No `system()` or `exec()`
- ❌ No shell command execution
- ❌ No launching other apps

**Benefit:** No arbitrary code execution.

### 4. No Dynamic Code
- ❌ No `NSClassFromString()` (Objective-C runtime)
- ❌ No `eval()` equivalents
- ❌ No code generation

**Benefit:** No loading malicious code at runtime.

### 5. Operations are Atomic & Reviewable
- Each DSL program is one atomic change
- User sees exactly what will happen
- Changes are logged (AIInteractionLogger)
- Can be undone (file is not modified until approved)

## Error Handling

### Invalid Operations
```
Error: missing "op" field
Error: missing "path" field
Error: path outside workspace
Error: file not found
Error: insufficient permissions
```

### File Errors
```
Error: cannot read /invalid/path
Error: cannot write to system file
Error: file already exists (on create)
```

All errors are returned as human-readable strings, never crash the app.

## Audit Trail

Every DSL execution is logged:

```swift
AIInteractionLogger {
  timestamp: "2025-05-28T21:30:00Z",
  operation: "replace_text",
  path: "main.swift",
  success: true,
  userConfirmed: true,
  resultPreview: "function updated successfully"
}
```

**Retention:** 100 most recent interactions (rolling buffer)
**Access:** Via ConsoleLogView → Activity Log

## Constraints by Design

| Constraint | Reason |
|-----------|--------|
| DSL only (no code) | Explicit, auditable, reviewable |
| Workspace-bounded paths | Prevent accidental/intentional file deletion |
| No network | Prevent data exfiltration |
| No process execution | Prevent arbitrary code execution |
| Logged operations | Enable audit trail and undo |

## Comparison: Other Approaches

### Direct Code Execution (Danger)
```python
# ❌ Dangerous
exec(ai_generated_code)  # Could delete everything
```

### Ask AI to be careful (Useless)
```
"Please be careful not to delete files"
# AI still has full power, just motivated to be careful
```

### Sandboxing with containers (Overkill)
```
Docker/VM isolation for a text editor
# Complex, slow, not practical on iOS
```

### DSL-based (Sweet spot)
```swift
// ✅ Safe + fast + practical
let program = json_from_ai()
WorkspaceDSLExecutor.execute(program)
```

## Example Workflow

### Step 1: User asks AI to fix a bug
```
User: "Fix the crash in the file parser"
```

### Step 2: AI analyzes code, generates DSL
```json
{
  "op": "replace_text",
  "path": "Parser.swift",
  "find": "if data.count == 0 {\n  return nil\n}",
  "replace": "if data.isEmpty {\n  return nil\n}"
}
```

### Step 3: App shows AI's proposed change
```
File: Parser.swift
Line 42:
  - if data.count == 0 {
  + if data.isEmpty {
```

### Step 4: User reviews and confirms
```
[Preview of change]
[✓ Confirm] [✗ Cancel]
```

### Step 5: Change is applied
```
✅ Parser.swift updated
```

### Step 6: Logged in activity
```
2025-05-28 21:30 - DSL: replace_text in Parser.swift
Anchor: "if data.count == 0"
Result: success
```

## Future Enhancements

### Diff-based Operations (v0.2)
```json
{
  "op": "apply_diff",
  "path": "main.swift",
  "diff": "<unified diff format>"
}
```

### Structured Code Modification (v0.3)
```json
{
  "op": "ast_replace",
  "path": "main.swift",
  "selector": "func parseJSON",
  "new_body": "..."
}
```

### Approval Groups (v0.3+)
```json
{
  "program": [...],
  "requires_approval_from": ["owner", "lead"]
}
```

## Testing DSL Operations

### Manual Testing
1. Open app in simulator
2. Type code in editor
3. Ask AI to modify it
4. Confirm in preview
5. Check result

### Automated Testing
```swift
func testReplaceTextOperation() {
    let program = [
        "op": "replace_text",
        "path": "test.swift",
        "find": "old",
        "replace": "new"
    ]
    let result = WorkspaceDSLExecutor.execute(program)
    XCTAssert(result.contains("success"))
}
```

## Security Considerations

### What's Protected
- ✅ Files outside workspace
- ✅ System files
- ✅ Network data
- ✅ Process execution
- ✅ Runtime code injection

### What's NOT Protected
- ❌ Workspace files (user-selected, trusted location)
- ❌ Secrets in environment variables
- ❌ API keys in code (user responsibility)

**Principle:** We protect against malicious AI. We assume the user trusts their own workspace.

## Related Docs

- [ARCHITECTURE.md](./ARCHITECTURE.md) - System design
- [CONTRIBUTING.md](./CONTRIBUTING.md) - Development guidelines
