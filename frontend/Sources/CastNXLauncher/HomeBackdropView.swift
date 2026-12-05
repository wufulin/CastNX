// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 S2Arm contributors
//
// Modified for CastNX (2026):
//   - Adapted from S2Arm's `HomeBackdrop.swift` to render CastNX's cached 16:9 widescreen
//     game key art full-bleed across the entire window (including behind the macOS 26 unified titlebar),
//     with cinema readability scrims on Home and 42pt frosted ambient blur on Export/Session screens.

import AppKit
import CastNXCore
import CastNXModel
import SwiftUI

public struct HomeBackdropView: View {
    public let titleID: String?
    public let frosted: Bool
    @ObservedObject private var artworkStore: ArtworkStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(titleID: String?, artworkStore: ArtworkStore, frosted: Bool = false) {
        self.titleID = titleID
        self.artworkStore = artworkStore
        self.frosted = frosted
    }

    public var body: some View {
        let art = titleID.map { artworkStore.artwork(for: $0) }
        let bannerImage = CastNXArtworkImageCache.trimmedBannerImage(at: art?.bannerURL)
            ?? CastNXArtworkImageCache.image(at: art?.coverURL)
        let visualKey = "\(titleID ?? "empty"):\(art?.bannerURL?.path ?? art?.coverURL?.path ?? "grad")"

        GeometryReader { geometry in
            ZStack {
                CastNXTheme.canvas

                if frosted {
                    artworkLayer(bannerImage: bannerImage, size: geometry.size)
                        .id(visualKey)
                        .transition(.opacity)
                        .blur(radius: 42, opaque: true)
                    Color(red: 0.08, green: 0.09, blue: 0.11).opacity(0.62)
                    LinearGradient(
                        stops: [
                            .init(color: CastNXTheme.canvas.opacity(0.45), location: 0.0),
                            .init(color: CastNXTheme.canvas.opacity(0.25), location: 0.45),
                            .init(color: CastNXTheme.canvas.opacity(0.68), location: 1.0),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                } else {
                    artworkLayer(bannerImage: bannerImage, size: geometry.size)
                        .id(visualKey)
                        .transition(.opacity)

                    if bannerImage != nil {
                        // S2Arm-inspired cinema readability scrims: keep key art vibrant while ensuring crisp white typography.
                        LinearGradient(
                            stops: [
                                .init(color: Color.black.opacity(0.62), location: 0.0),
                                .init(color: Color.black.opacity(0.24), location: 0.38),
                                .init(color: Color.clear, location: 0.74),
                            ],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                        LinearGradient(
                            stops: [
                                .init(color: Color.black.opacity(0.58), location: 0.0),
                                .init(color: Color.black.opacity(0.28), location: 0.18),
                                .init(color: Color.black.opacity(0.06), location: 0.42),
                                .init(color: Color.black.opacity(0.32), location: 0.64),
                                .init(color: Color.black.opacity(0.90), location: 1.0),
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    } else {
                        // Fallback dark scrims when no downloaded key art is available yet
                        LinearGradient(
                            stops: [
                                .init(color: CastNXTheme.canvas.opacity(0.70), location: 0.0),
                                .init(color: CastNXTheme.canvas.opacity(0.35), location: 0.38),
                                .init(color: CastNXTheme.canvas.opacity(0.88), location: 0.76),
                                .init(color: CastNXTheme.canvas.opacity(0.97), location: 1.0),
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    }
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .overlay(alignment: .topTrailing) {
                // Soft top-right corner vignette keeps top-bar controls crisp over bright key art.
                RadialGradient(
                    colors: [Color.black.opacity(0.42), .clear],
                    center: .topTrailing,
                    startRadius: 0,
                    endRadius: 400
                )
                .frame(width: 400, height: 340)
            }
            .clipped()
            .animation(reduceMotion ? nil : .easeInOut(duration: DesignTokens.Motion.backdropFadeSeconds), value: visualKey)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func artworkLayer(bannerImage: NSImage?, size: CGSize) -> some View {
        if let bannerImage {
            Image(nsImage: bannerImage)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fill)
                .frame(width: size.width, height: size.height)
                .clipped()
        } else if let titleID {
            let palette = CastNXGameArtPalette.palette(for: titleID)
            RadialGradient(
                colors: [
                    palette.backdropGlowPrimary,
                    palette.backdropGlowSecondary,
                    CastNXTheme.canvas,
                ],
                center: UnitPoint(x: 0.72, y: 0.26),
                startRadius: 24,
                endRadius: 640
            )
        } else {
            RadialGradient(
                colors: [
                    Color(red: 0.314, green: 0.353, blue: 0.471).opacity(0.36),
                    CastNXTheme.canvas,
                ],
                center: UnitPoint(x: 0.70, y: 0.20),
                startRadius: 20,
                endRadius: 560
            )
        }
    }
}
