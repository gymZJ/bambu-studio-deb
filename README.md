# Bambu Studio DEB for Coplo

Independent packaging from the official Bambu Lab stable Release source, not a fork.
The workflow checks upstream every six hours, builds directly on the GitHub-hosted Ubuntu 24.04 amd64 runner without a container, and does an install/CLI smoke test on that runner. Packaging uses the existing Coplo package workflow layout.

The first build produces a candidate artifact for one-time Docker verification on NJUST. Target systems are Debian 13 and maintained Ubuntu versions from 24.04 onward; do not claim compatibility until verified. NJUST is not a runner or a dependency of future builds. The workflow publishes new packages automatically once the repository variable `COPLO_AUTOPUBLISH` is set to `true` after the first candidate is validated. The proprietary network plugin is not included.
