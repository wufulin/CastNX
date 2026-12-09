// SPDX-License-Identifier: MIT
// Copyright (c) 2026 CastNX Contributors

import AppKit
import CastNXCore
import CastNXModel
import SwiftUI

/// Full-bleed atmospheric window backdrop rendering the selected game's 16:9 key art
/// (or a TitleID-seeded ambient glow) with readability scrims on Home and ambient blur
/// on Export / Session screens.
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
        let hero = CastNXArtworkImageCache.heroImage(at: art?.bannerURL)
            ?? CastNXArtworkImageCache.image(at: art?.coverURL)
        let transitionKey = "\(titleID ?? "none")|\(art?.bannerURL?.path ?? art?.coverURL?.path ?? "ambient")"

        GeometryReader { proxy in
            ZStack {
                CastNXTheme.canvas

                baseVisualLayer(hero: hero, size: proxy.size)
                    .id(transitionKey)
                    .transition(.opacity)
                    .blur(radius: frosted ? 40 : 0, opaque: true)

                if frosted {
                    frostedOverlay
                } else {
                    homeReadabilityOverlay(hasArtwork: hero != nil)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .clipped()
            .animation(
                reduceMotion ? nil : .easeInOut(duration: DesignTokens.Motion.backdropFadeSeconds),
                value: transitionKey
            )
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func baseVisualLayer(hero: NSImage?, size: CGSize) -> some View {
        if let hero {
            Image(nsImage: hero)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fill)
                .frame(width: size.width, height: size.height)
                .clipped()
        } else if let titleID {
            let palette = CastNXCoverPalette.forTitleID(titleID)
            RadialGradient(
                colors: [palette.ambientGlow, palette.trailingColor.opacity(0.45), CastNXTheme.canvas],
                center: UnitPoint(x: 0.74, y: 0.24),
                startRadius: 20,
                endRadius: max(size.width, size.height) * 0.72
            )
        } else {
            RadialGradient(
                colors: [CastNXTheme.platformMac.opacity(0.16), CastNXTheme.canvas],
                center: UnitPoint(x: 0.68, y: 0.18),
                startRadius: 16,
                endRadius: max(size.width, size.height) * 0.65
            )
        }
    }

    private var frostedOverlay: some View {
        ZStack {
            CastNXTheme.canvas.opacity(0.58)
            LinearGradient(
                colors: [
                    CastNXTheme.canvas.opacity(0.42),
                    CastNXTheme.canvas.opacity(0.24),
                    CastNXTheme.canvas.opacity(0.70),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
    }

    @ViewBuilder
    private func homeReadabilityOverlay(hasArtwork: Bool) -> some View {
        if hasArtwork {
            // Preserve crisp legibility for hero text (bottom-left), shelf, and top controls
            ZStack {
                LinearGradient(
                    stops: [
                        .init(color: CastNXTheme.canvas.opacity(0.72), location: 0.0),
                        .init(color: CastNXTheme.canvas.opacity(0.26), location: 0.42),
                        .init(color: Color.clear, location: 0.78),
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                LinearGradient(
                    stops: [
                        .init(color: CastNXTheme.canvas.opacity(0.62), location: 0.0),
                        .init(color: CastNXTheme.canvas.opacity(0.14), location: 0.22),
                        .init(color: CastNXTheme.canvas.opacity(0.12), location: 0.48),
                        .init(color: CastNXTheme.canvas.opacity(0.54), location: 0.72),
                        .init(color: CastNXTheme.canvas.opacity(0.94), location: 1.0),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                RadialGradient(
                    colors: [Color.black.opacity(0.38), .clear],
                    center: .topTrailing,
                    startRadius: 0,
                    endRadius: 420
                )
            }
        } else {
            LinearGradient(
                stops: [
                    .init(color: CastNXTheme.canvas.opacity(0.55), location: 0.0),
                    .init(color: CastNXTheme.canvas.opacity(0.20), location: 0.40),
                    .init(color: CastNXTheme.canvas.opacity(0.92), location: 1.0),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
    }
}
