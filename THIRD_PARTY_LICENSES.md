# Third-Party Licenses & Upstream Attributions

OmniNX is licensed under the [MIT License](LICENSE). Its architecture, patch tooling, UI design system, and cross-platform native runtime build upon or reference the following open-source projects. When redistributing source or binary builds of OmniNX, retain the corresponding copyright notices and license texts as required below.

---

## 1. Core Execution & Launcher Foundations

| Component | Upstream Repository | License | Copyright / Attribution |
|---|---|---|---|
| **nxnative** | [seedds/nxnative](https://github.com/seedds/nxnative) | MIT | Copyright (c) 2026 seedds |
| **NX2Apple** | [LNPANDY/NX2Apple](https://github.com/LNPANDY/NX2Apple) | MIT | Copyright (c) 2026 LNPANDY and NX2Apple contributors |
| **S2Arm Frontend & Design Specs** | [jhaizhou-ops/S2Arm](https://github.com/jhaizhou-ops/S2Arm) (`launchers/macos/frontend`) | MIT / Apache-2.0 | Copyright (c) 2026 S2Arm contributors, LumaDock / LumaNX contributors |

---

## 2. Android Native Porting & Custom GPU Driver Ecosystem

| Component | Upstream Repository | License | Role / Usage |
|---|---|---|---|
| **droidplay-core** | [enjoyerofslop/droidplay-core](https://github.com/enjoyerofslop/droidplay-core) | MIT (nxnative fork) | Android Bionic host & NVN-to-Vulkan replay architecture reference |
| **nx2android** | [shirai91/nx2android](https://github.com/shirai91/nx2android) | Open Source | Java-free / Gradle-free `mkapk.py` APK packaging & NDK pipeline reference |
| **BananaNative / Swap2-Native** | [mamcjr/Swap2-Native](https://github.com/mamcjr/Swap2-Native) | MIT | Switch 2 (`NVN2`) SPIR-V translation & Adreno binder compatibility (`adreno_binder_compat.c`) |
| **libadrenotools** | [bylaws/libadrenotools](https://github.com/bylaws/libadrenotools) | BSD-2-Clause | Copyright (c) 2021 Billy Laws — Custom Qualcomm Adreno / Mesa Turnip driver loading |
| **liblinkernsbypass** | [bylaws/liblinkernsbypass](https://github.com/bylaws/liblinkernsbypass) | BSD-2-Clause | Copyright (c) 2021 Billy Laws — Android Bionic linker namespace bypass for custom drivers |

---

## 3. Shader, Compression, Disassembly & Font Libraries

| Component | License | Role / Usage |
|---|---|---|
| **SPIRV-Cross & Vulkan-Headers** | Apache-2.0 / MIT | Khronos Group — Shader cross-compilation (Apple Metal) & Vulkan C headers (Android) |
| **glslang & SPIRV-Tools** | BSD-3-Clause / Apache-2.0 | Offline SPIR-V assembly, validation, and optimization |
| **Capstone** | BSD-3-Clause | ARM64 instruction decoding for static NSO analysis and function signature matching |
| **LZ4 & Zstandard (zstd)** | BSD-2-Clause / BSD-3-Clause | NSO segment decompression, NSZ/XCZ/NUP unpacking, and RomFS archive compression |
| **bcdec** | MIT / Unlicense | Copyright (c) 2022 Sergii Kudlai — Block-compressed texture decoding reference |
| **Manrope Typeface** | SIL Open Font License 1.1 | Copyright (c) 2018 Michael Sharanda — Launcher UI display & tabular typography |
