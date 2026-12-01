import SwiftUI
import UIKit

/// Geometry of the live picture when it shrinks to picture-in-picture over menus.
enum WatchLayout {
    /// PiP width as a fraction of the screen width: a quarter on landscape
    /// screens (always the case on Apple TV), more on a phone held upright.
    static let pictureInPictureWidthFraction: CGFloat = 0.25
    static let portraitPictureInPictureWidthFraction: CGFloat = 0.34
    static let pictureInPictureAspectRatio: CGFloat = 16 / 9

    /// The video engine's rendering surface: 16:9 at the display's long side.
    ///
    /// It depends only on the display, never on rotation or window size, so the
    /// engine never has to resize (libmpv's Metal context only picks up a new
    /// size when a file loads). The surface is scaled to fit instead. On Apple
    /// TV this is exactly the screen.
    @MainActor
    static var videoSurfaceSize: CGSize {
        let bounds = UIScreen.main.bounds
        let longSide = max(bounds.width, bounds.height)
        return CGSize(width: longSide, height: longSide / pictureInPictureAspectRatio)
    }
    /// Where the video surface goes in full screen so the video itself, not the
    /// surface, fills as much of `screen` as its shape allows.
    ///
    /// The engine fits the video inside its 16:9 surface, so a narrower picture
    /// (4:3) has black sides there. On a screen narrower than 16:9 (iPad, an
    /// open iPhone Duo, an upright iPhone) fitting the surface would add bars
    /// above and below too; instead the surface grows past the screen edges,
    /// taking its black sides with it. A 16:9 screen (Apple TV) is unchanged.
    /// Without a known shape the video is taken to be 16:9.
    static func fullScreenSurfaceFrame(in screen: CGSize, videoAspectRatio: CGFloat?) -> CGRect {
        let surfaceRatio = pictureInPictureAspectRatio
        let videoRatio = videoAspectRatio ?? surfaceRatio
        // The video's size within a surface one unit tall.
        let video = videoRatio < surfaceRatio
            ? CGSize(width: videoRatio, height: 1)
            : CGSize(width: surfaceRatio, height: surfaceRatio / videoRatio)
        let height = min(screen.width / video.width, screen.height / video.height)
        let width = height * surfaceRatio
        return CGRect(x: (screen.width - width) / 2, y: (screen.height - height) / 2, width: width, height: height)
    }

    /// Distance from the screen edges: the tvOS overscan-safe margins, or a
    /// small gap inside the safe area on iPhone and iPad.
    static let pictureInPictureHorizontalInset = PlatformMetric.value(tv: CGFloat(80), touch: 16)
    static let pictureInPictureVerticalInset = PlatformMetric.value(tv: CGFloat(60), touch: 16)

    /// The PiP window in the bottom-right corner of `screen`, kept inside `safeArea`
    /// (the notch and home indicator on iPhone; Apple TV passes none, as its
    /// insets already cover overscan).
    static func pictureInPictureFrame(in screen: CGSize, safeArea: EdgeInsets = EdgeInsets()) -> CGRect {
        let width = pictureInPictureWidth(in: screen)
        let height = width / pictureInPictureAspectRatio
        return CGRect(
            x: screen.width - safeArea.trailing - pictureInPictureHorizontalInset - width,
            y: screen.height - safeArea.bottom - pictureInPictureVerticalInset - height,
            width: width,
            height: height
        )
    }

    /// Room scrolling menus leave for the PiP window on iPhone and iPad: below
    /// the content in portrait (so the last rows can scroll clear of it), and
    /// beside it in landscape (so rows never pass underneath). Apple TV menus
    /// are already laid out beside the window.
    static func pictureInPictureClearance(in screen: CGSize) -> EdgeInsets {
        #if os(tvOS)
        EdgeInsets()
        #else
        let width = pictureInPictureWidth(in: screen)
        if screen.width > screen.height {
            return EdgeInsets(top: .zero, leading: .zero, bottom: .zero, trailing: width + pictureInPictureHorizontalInset)
        }
        return EdgeInsets(top: .zero, leading: .zero, bottom: width / pictureInPictureAspectRatio + pictureInPictureVerticalInset * 2, trailing: .zero)
        #endif
    }

    private static func pictureInPictureWidth(in screen: CGSize) -> CGFloat {
        let isPortrait = screen.height > screen.width
        return screen.width * (isPortrait ? portraitPictureInPictureWidthFraction : pictureInPictureWidthFraction)
    }
}

extension EnvironmentValues {
    /// Room scrolling menus should leave for the picture-in-picture window.
    @Entry var pictureInPictureClearance = EdgeInsets()
    /// Height of the free version's ad banner under the menus (iPhone and iPad).
    /// The menus' own safe area doesn't include it, so a bar pinned to their
    /// bottom edge has to rise above it.
    @Entry var adBannerClearance: CGFloat = .zero
}
