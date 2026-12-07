// 產生 App 圖示佔位圖（純幾何圖形，無 SF Symbols）：swift scripts/make-icon.swift <輸出.png>
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let size = 1024
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.png"
let cs = CGColorSpaceCreateDeviceRGB()
// noneSkipLast：不含 alpha 通道（App Store 圖示不可透明）
let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                    space: cs, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> CGColor { CGColor(red: r/255, green: g/255, blue: b/255, alpha: 1) }

ctx.setFillColor(color(232, 93, 47)); ctx.fill(CGRect(x: 0, y: 0, width: size, height: size))
// 跑道：白色圓角長橢圓外框
let track = CGRect(x: 192, y: 312, width: 640, height: 400)
ctx.setStrokeColor(color(255, 255, 255)); ctx.setLineWidth(72)
ctx.addPath(CGPath(roundedRect: track, cornerWidth: 200, cornerHeight: 200, transform: nil)); ctx.strokePath()
// 內圈細線
ctx.setLineWidth(20)
ctx.addPath(CGPath(roundedRect: track.insetBy(dx: 100, dy: 100), cornerWidth: 100, cornerHeight: 100, transform: nil)); ctx.strokePath()

let img = ctx.makeImage()!
let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: out) as CFURL, UTType.png.identifier as CFString, 1, nil)!
CGImageDestinationAddImage(dest, img, nil); CGImageDestinationFinalize(dest)
