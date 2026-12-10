# Security & Copyright Policy / 安全与版权响应政策

## Supported Versions / 支持版本

| Version | Supported |
|---|---|
| `main` / latest `v0.5.x` | Yes |
| `< v0.5.0` | No |

---

## Reporting a Security Vulnerability / 报告安全漏洞

Karto is an offline, zero-telemetry desktop workbench that runs local build scripts, reads user-supplied files, manages local Android signing keystores, and imports/exports portable save archives.

If you discover a security vulnerability (for example: shell/command injection in build orchestration, path traversal in save ZIP extraction, unintended exposure of local keystore credentials, or supply-chain issues in build/release scripts):

1. **Please do NOT open a public GitHub issue.**
2. Report it privately via **[GitHub Security Advisories](https://github.com/wufulin/Karto/security/advisories/new)**.
3. Include reproduction steps, affected platform/version, and impact assessment.
4. We aim to acknowledge reports within **7 days** and coordinate disclosure once a fix is verified.

> [!CAUTION]
> **Never attach** `prod.keys`, `title.keys`, Android signing keystores (`.p12` / `.jks`), save data, or game files to any security report or issue.

---

## Intellectual Property, DMCA & Takedown Notices / 知识产权与版权下架联系

Karto is an independent, **non-commercial open-source project** licensed under the [MIT License](LICENSE) (see [Decision D-014](docs/05-decision-log.md)).

- Karto is **not affiliated with, endorsed by, or associated with Nintendo** or any console manufacturer. All trademarks belong to their respective owners.
- This repository **does not host, distribute, link to, or assist in obtaining** any copyrighted game files, console firmware, decryption keys, or key-extraction utilities.
- Built platform outputs produced locally by users from their own dumped console assets are strictly for **personal use only** and must never be shared or redistributed.

If you are a rights holder or authorized representative and believe any content in this repository infringes your intellectual property:

- You may submit a formal notice through **[GitHub's DMCA Takedown Policy](https://docs.github.com/en/site-policy/content-removal-policies/dmca-takedown-policy)**; or
- Contact the repository maintainer directly via a private **[GitHub Security Advisory](https://github.com/wufulin/Karto/security/advisories/new)** or GitHub profile **[@wufulin](https://github.com/wufulin)** with the specific URLs and details so the matter can be reviewed and addressed promptly.
