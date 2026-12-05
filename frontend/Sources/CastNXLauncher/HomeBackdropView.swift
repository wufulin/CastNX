// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 S2Arm contributors
//
// Modified for CastNX (2026):
//   - Adapted from S2Arm's `HomeBackdrop` style to render CastNX's `#0B0D12` canvas with a
//     32% poster/ambient radial vignette and 0.28s fade transition (`docs/02-ui-ux-design-spec.md` §2).

import CastNXCore
import SwiftUI

public struct HomeBackdropView: View {
    public let titleID: String?

    public init(titleID: String?) {
        self.titleID = titleID
    }

    public var body: some View {
        let palette = titleID.map(CastNXGameArtPalette.palette(for:))
        ZStack {
            CastNXTheme.canvas
            if let palette {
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
                .id(titleID ?? "empty")
                .transition(.opacity)
            } else {
                RadialGradient(
                    colors: [
                        Color(red: 0.314, green: 0.353, blue: 0.471).opacity(DesignTokens.Motion.backdropVignetteOpacity),
                        CastNXTheme.canvas,
                    ],
                    center: UnitPoint(x: 0.70, y: 0.20),
                    startRadius: 20,
                    endRadius: 560
                )
            }

            // Vertical & horizontal readability scrims matching docs/ui-preview/index.html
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
            LinearGradient(
                stops: [
                    .init(color: CastNXTheme.canvas.opacity(0.85), location: 0.0),
                    .init(color: CastNXTheme.canvas.opacity(0.20), location: 0.60),
                    .init(color: CastNXTheme.canvas.opacity(0.70), location: 1.0),
                ],
                startPoint: .leading,
                endPoint: .trailing
            )
        }
        .animation(.easeInOut(duration: DesignTokens.Motion.backdropFadeSeconds), value: titleID)
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}
