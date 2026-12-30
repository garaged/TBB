# TBB-GUIDE-001 — Practical in-app help

## Intent and decisions

Make the essential phone workflows discoverable in a short guide in Overview. Keep sharing, recovery, security, and Watch details in dedicated sections so beginners can complete the first setup without reading advanced topics. Explain actual behavior, including private copies on restore and pending Watch delivery; do not suggest that privacy masking encrypts data or that a queued capture is committed.

## Acceptance criteria

- Overview offers an accessible guide with concise setup, recording, budget, and dashboard steps in English and Spanish.
- Separate sections explain household selection and sharing, encrypted backups and private-copy restore, local protection and privacy masking, and paired Watch capture and pending status.
- Guide content introduces no analytics, network access, or disclosure of ledger data. It works with Dynamic Type and VoiceOver.
- User documentation and manual acceptance match the actual navigation and are checked on iPhone and iPad in English and Spanish.

## Verification design

Localization checks cover all guide strings. CI builds both app targets. The manual checklist tests the actual workflows, accessibility, and guidance against current behavior.
