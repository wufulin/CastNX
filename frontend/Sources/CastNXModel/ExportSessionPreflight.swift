import CastNXCore
import Foundation

/// Inline Preflight execution extracted from `ExportSessionStore` so each Swift file stays concise (< 800 lines).
extension ExportSessionStore {
    public func startPreflight(for game: GameCatalogEntry) {
        guard !selectedPlatforms.isEmpty, !preflightRunning else { return }
        activeGame = game
        showPreflight = true
        preflightRunning = true
        preflightPassed = false

        let installAndroid = androidSelected && !androidExportOnly
        let installIOS = iosSelected && !iosExportOnly
        var items: [PreflightCheckItem] = [
            PreflightCheckItem(kind: .toolchain, label: "工具链"),
        ]
        if installAndroid || installIOS {
            let authLabel: String
            if installAndroid && installIOS {
                authLabel = "Android 与 iOS 设备授权"
            } else if installIOS {
                authLabel = "iOS 设备与签名团队"
            } else {
                authLabel = "设备授权"
            }
            items.append(PreflightCheckItem(kind: .deviceAuth, label: authLabel))
        }
        items.append(PreflightCheckItem(
            kind: .freeSpace,
            label: installAndroid ? "手机与 Mac 剩余空间" : "这台 Mac 剩余空间"
        ))
        items.append(PreflightCheckItem(
            kind: .prodKeys,
            label: game.switchGeneration == .switch2 ? "Switch 2 解包检查" : "prod.keys"
        ))
        preflightItems = items

        Task { [weak self] in
            await self?.runPreflightSteps(game: game, installAndroid: installAndroid, installIOS: installIOS)
        }
    }

    func runPreflightSteps(game: GameCatalogEntry, installAndroid: Bool, installIOS: Bool) async {
        defer { preflightRunning = false }

        for idx in preflightItems.indices {
            preflightItems[idx].status = .checking
            let kind = preflightItems[idx].kind

            switch kind {
            case .toolchain:
                let report = await engineStatus.probeToolchain(
                    forMac: macSelected,
                    forAndroid: androidSelected,
                    forIOS: iosSelected,
                    needsNsz: game.containsCompressedContainer
                )
                lastToolchain = report.resolved
                if report.allReady {
                    let detail = iosSelected
                        ? "Xcode iOS \(report.resolved.iosSDKVersion ?? "26+") SDK 与构建组件已就绪"
                        : (androidSelected ? ".NET 10 与 Android 组件已就绪" : "Mac 构建组件已就绪")
                    preflightItems[idx].status = .passed(detail: detail)
                } else {
                    let missing = report.firstMissing
                    let fix = missing?.fixKind ?? .syncEngine
                    preflightItems[idx].status = .failed(
                        message: missing?.detail ?? report.readySummary,
                        primaryAction: .repairToolchain(fix, buttonTitle: Self.fixButtonTitle(for: fix)),
                        allowExportOnlyFallback: false
                    )
                    return
                }

            case .deviceAuth:
                var readyDetails: [String] = []
                if installAndroid {
                    await deviceStore.refresh()
                    if let dev = deviceStore.activeDevice {
                        readyDetails.append(dev.displayName)
                    } else {
                        let action: PreflightFixAction
                        switch deviceStore.state {
                        case .noAdb:
                            action = .repairToolchain(.installAndroidComponents, buttonTitle: "安装")
                        case .noDevice:
                            action = .openUsbGuide
                        default:
                            action = .retryCheck(buttonTitle: "我已操作，重新检查")
                        }
                        preflightItems[idx].status = .failed(
                            message: deviceStore.state.message,
                            primaryAction: action,
                            allowExportOnlyFallback: true
                        )
                        return
                    }
                }
                if installIOS {
                    await appleDeviceStore.refresh()
                    guard let iosDev = appleDeviceStore.activeDevice else {
                        let action: PreflightFixAction
                        switch appleDeviceStore.state {
                        case .needsDeveloperMode:
                            action = .openIOSDeveloperModeGuide
                        case .noXcode:
                            action = .repairToolchain(.installXcodeCLI, buttonTitle: "安装 Xcode 工具")
                        default:
                            action = .retryCheck(buttonTitle: "我已操作，重新检查")
                        }
                        preflightItems[idx].status = .failed(
                            message: appleDeviceStore.state.message,
                            primaryAction: action,
                            allowExportOnlyFallback: true
                        )
                        return
                    }
                    guard let team = appleDeviceStore.activeSigningTeam else {
                        preflightItems[idx].status = .failed(
                            message: "未在钥匙串检测到 Apple Development 签名证书，请先在 Xcode → Settings → Accounts 登录 Apple ID",
                            primaryAction: .retryCheck(buttonTitle: "已登录，重新检查"),
                            allowExportOnlyFallback: true
                        )
                        return
                    }
                    readyDetails.append("\(iosDev.displayName) · 团队 \(team.id)")
                }
                preflightItems[idx].status = .passed(detail: readyDetails.joined(separator: " / "))

            case .freeSpace:
                let hasSeed = (try? paths.buildSeedDirectory(for: game.titleID))
                    .map { FileManager.default.fileExists(atPath: $0.appendingPathComponent("seed.json").path) } ?? false

                if installAndroid {
                    let req = DiskSpaceProbe.estimatedPhoneRequiredBytes(
                        sourceBytes: game.totalSizeBytes,
                        hasCompressedNSZOrXCZ: game.containsCompressedContainer
                    )
                    let check = await deviceStore.checkPhoneFreeSpace(requiredBytes: req)
                    if check.sufficient, let avail = check.availableBytes {
                        preflightItems[idx].status = .passed(detail: "手机剩余 \(ByteFormatter.format(avail))")
                    } else if let avail = check.availableBytes {
                        let msg = "手机剩余空间不足（当前 \(ByteFormatter.format(avail))，还差 \(ByteFormatter.format(check.deficitBytes))）"
                        preflightItems[idx].status = .failed(
                            message: msg,
                            primaryAction: .retryCheck(buttonTitle: "空间够了，重试"),
                            allowExportOnlyFallback: true
                        )
                        return
                    } else {
                        preflightItems[idx].status = .failed(
                            message: "无法读取手机 /data 剩余空间，请确认 USB 调试授权",
                            primaryAction: .retryCheck(buttonTitle: "重新检查"),
                            allowExportOnlyFallback: true
                        )
                        return
                    }
                } else {
                    let req = DiskSpaceProbe.estimatedMacRequiredBytes(
                        sourceBytes: game.totalSizeBytes,
                        hasCompressedNSZOrXCZ: game.containsCompressedContainer,
                        hasExistingSeed: hasSeed,
                        buildingMac: macSelected,
                        buildingAndroid: androidSelected,
                        buildingIOS: iosSelected
                    )
                    if let avail = DiskSpaceProbe.availableBytes(at: engineStatus.exportRootDirectory) {
                        if avail >= req {
                            preflightItems[idx].status = .passed(detail: "剩余 \(ByteFormatter.format(avail))")
                        } else {
                            let deficit = req - avail
                            preflightItems[idx].status = .failed(
                                message: "这台 Mac 剩余空间不足（当前 \(ByteFormatter.format(avail))，预计还差 \(ByteFormatter.format(deficit))）",
                                primaryAction: .retryCheck(buttonTitle: "空间够了，重试"),
                                allowExportOnlyFallback: false
                            )
                            return
                        }
                    } else {
                        preflightItems[idx].status = .passed(detail: "空间检查就绪")
                    }
                }

            case .prodKeys:
                engineStatus.refresh()
                if !game.requiresProdKeys || game.switchGeneration == .switch2 {
                    preflightItems[idx].status = .passed(detail: "免密钥（.nup / 导出目录 / 构建种子）")
                } else if engineStatus.hasProdKeys {
                    preflightItems[idx].status = .passed(detail: engineStatus.prodKeysValidation?.summary ?? "可以解开本体与更新")
                } else {
                    preflightItems[idx].status = .failed(
                        message: "Switch 1 游戏需要导入 prod.keys 才能解密",
                        primaryAction: .importProdKeys,
                        allowExportOnlyFallback: false
                    )
                    return
                }
            }
        }

        preflightPassed = true
        proceedAfterPreflight(for: game)
    }

    private static func fixButtonTitle(for fix: ToolchainFixKind) -> String {
        switch fix {
        case .syncEngine: return "同步引擎"
        case .setupPythonVenv: return "配置 Python 环境"
        case .installAndroidComponents: return "安装 Android 组件"
        case .installDotnet10: return "安装 .NET 10"
        case .installJdk21: return "安装 OpenJDK 21"
        case .installXcodeCLI: return "安装 Xcode 工具"
        case .installXcodegen: return "安装 XcodeGen"
        }
    }
}
