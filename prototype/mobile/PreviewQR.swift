// Generate a scannable code locally. No external QR service sees the preview URL.
import Foundation
import CoreImage
import CoreImage.CIFilterBuiltins
import AppKit

let generator = CIFilter.qrCodeGenerator()
generator.message = FileHandle.standardInput.readDataToEndOfFile()
generator.correctionLevel = "Q"
guard let qr = generator.outputImage else { fatalError("QR encoding failed") }
let region = qr.extent.insetBy(dx: -5, dy: -5)
let image = qr.composited(over: CIImage(color: .white)).cropped(to: region)
    .transformed(by: CGAffineTransform(scaleX: 16, y: 16))
let context = CIContext(options: [.useSoftwareRenderer: true])
let output = URL(fileURLWithPath: CommandLine.arguments[1])
try context.writePNGRepresentation(of: image, to: output, format: .RGBA8,
                                   colorSpace: CGColorSpaceCreateDeviceRGB())
let codes = CIDetector(ofType: CIDetectorTypeQRCode, context: context)?.features(in: image)
guard let code = codes?.first as? CIQRCodeFeature,
      code.messageString == String(data: generator.message, encoding: .utf8) else {
    fatalError("QR verification failed")
}
