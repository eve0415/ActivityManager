---
name: verify
description: Build the project and run all tests to verify changes compile and pass.
---

Run the following commands sequentially. Stop and report on the first failure.

1. **Build:**
```bash
xcodebuild -scheme ActivityManager -configuration Debug build 2>&1 | tail -20
```

2. **Test:**
```bash
xcodebuild -scheme ActivityManager test 2>&1 | tail -40
```

Report a concise summary: build status, test count, pass/fail, and any errors.
