import CoreGraphics
import Testing
@testable import UltraMacCore

struct WallpaperTests {
    @Test func spanningKeepsOneCropAcrossOffsetDisplays() {
        let left = CGRect(x: -200, y: -100, width: 200, height: 200)
        let right = CGRect(x: 0, y: 0, width: 300, height: 150)
        let desktop = left.union(right)
        let imageSize = CGSize(width: 400, height: 400)

        let leftCrop = WallpaperLibrary.spanImageFrame(imageSize: imageSize, desktop: desktop, display: left)
        let rightCrop = WallpaperLibrary.spanImageFrame(imageSize: imageSize, desktop: desktop, display: right)
        #expect(leftCrop == CGRect(x: 0, y: -125, width: 500, height: 500))
        #expect(rightCrop == CGRect(x: -200, y: -225, width: 500, height: 500))
    }
}
