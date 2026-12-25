# Security

Please report sensitive issues through [GitHub private vulnerability reporting](https://github.com/orca-studio/orca-preview/security/advisories/new). Include the macOS version, commit, entry point, permission state and a minimal example using synthetic files. Keep private documents, signing material and personal paths out of reports.

## What to review

- The app and Quick Look extension are sandboxed. The optional Finder helper runs outside the sandbox. It registers a Finder-specific key filter and reads the selection to open supported items. It does not log keystrokes.
- HTML opens with scripts and neighboring file access disabled. A trusted directory allows local resources and JavaScript for pages under that root. Only trust a directory you control. Keep unrelated files outside it. You can revoke trust from the preview window or settings.
- Folder summaries inspect metadata and include hidden files. Source previews show metadata and editor shortcuts. Avoid sharing screenshots that contain private names.

Review [FinderBridge](FinderBridge), [LocalProject.swift](Shared/LocalProject.swift) and [WebPreview.swift](Shared/WebPreview.swift) when changing these boundaries.
