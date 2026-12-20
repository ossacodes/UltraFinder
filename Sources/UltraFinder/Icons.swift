import SwiftUI
import AppKit
import ImageIO
import QuickLookThumbnailing

// MARK: - Sidebar icons (hand-drawn to match the reference set)

struct SidebarIconView: View {
    let kind: SidebarIconKind
    var selected: Bool = false

    var body: some View {
        Canvas { context, size in
            var ctx = context
            let s = min(size.width, size.height) / 30.0
            ctx.scaleBy(x: s, y: s)
            drawIcon(&ctx, kind: kind, selected: selected)
        }
        .frame(width: 20, height: 20)
    }

    private func grayGradient(_ selected: Bool) -> GraphicsContext.Shading {
        let top = selected ? Color(red: 0.66, green: 0.66, blue: 0.65) : Color(red: 0.615, green: 0.615, blue: 0.612)
        let bottom = selected ? Color(red: 0.43, green: 0.43, blue: 0.43) : Color(red: 0.405, green: 0.405, blue: 0.402)
        return .linearGradient(Gradient(colors: [top, bottom]),
                               startPoint: CGPoint(x: 10, y: 0), endPoint: CGPoint(x: 20, y: 30))
    }

    private func lightGradient(_ selected: Bool) -> GraphicsContext.Shading {
        .linearGradient(Gradient(colors: [Color(white: 0.88), Color(white: 0.70)]),
                        startPoint: CGPoint(x: 0, y: 0), endPoint: CGPoint(x: 0, y: 30))
    }

    private func arrowGradient() -> GraphicsContext.Shading {
        .linearGradient(Gradient(colors: [Color.white.opacity(0.98), Color(white: 0.86)]),
                        startPoint: CGPoint(x: 15, y: 5), endPoint: CGPoint(x: 15, y: 20))
    }

    private func drawIcon(_ ctx: inout GraphicsContext, kind: SidebarIconKind, selected: Bool) {
        switch kind {
        case .downloads:
            let rect = CGRect(x: 3.6, y: 1.6, width: 22.8, height: 26.8)
            let box = Path(roundedRect: rect, cornerRadius: 6.4, style: .continuous)
            ctx.fill(box, with: grayGradient(selected))
            // subtle inner edge light
            ctx.stroke(box, with: .linearGradient(Gradient(colors: [Color.white.opacity(0.28), Color.black.opacity(0.10)]),
                                                  startPoint: CGPoint(x: 15, y: 1.6), endPoint: CGPoint(x: 15, y: 28.4)),
                       lineWidth: 0.8)
            var arrow = Path()
            arrow.move(to: CGPoint(x: 15.0, y: 6.4))
            arrow.addLine(to: CGPoint(x: 15.0, y: 17.4))
            arrow.move(to: CGPoint(x: 9.4, y: 12.4))
            arrow.addLine(to: CGPoint(x: 15.0, y: 18.0))
            arrow.addLine(to: CGPoint(x: 20.6, y: 12.4))
            let style = StrokeStyle(lineWidth: 2.55, lineCap: .round, lineJoin: .round)
            ctx.stroke(arrow, with: .color(Color.black.opacity(0.18)), style: StrokeStyle(lineWidth: 2.55, lineCap: .round, lineJoin: .round))
            ctx.stroke(arrow, with: arrowGradient(), style: style)

        case .documents:
            var page = Path()
            page.move(to: CGPoint(x: 8.2, y: 1.5))
            page.addLine(to: CGPoint(x: 18.6, y: 1.5))
            page.addLine(to: CGPoint(x: 26.0, y: 8.8))
            page.addLine(to: CGPoint(x: 26.0, y: 24.0))
            page.addQuadCurve(to: CGPoint(x: 21.6, y: 28.5), control: CGPoint(x: 26.0, y: 28.5))
            page.addLine(to: CGPoint(x: 8.4, y: 28.5))
            page.addQuadCurve(to: CGPoint(x: 4.0, y: 24.0), control: CGPoint(x: 4.0, y: 28.5))
            page.addLine(to: CGPoint(x: 4.0, y: 5.7))
            page.addQuadCurve(to: CGPoint(x: 8.2, y: 1.5), control: CGPoint(x: 4.0, y: 1.5))
            page.closeSubpath()
            ctx.fill(page, with: grayGradient(selected))
            ctx.stroke(page, with: .linearGradient(Gradient(colors: [Color.white.opacity(0.26), Color.black.opacity(0.16)]),
                                                   startPoint: CGPoint(x: 15, y: 1.5), endPoint: CGPoint(x: 15, y: 28.5)),
                       lineWidth: 0.8)
            // folded corner
            var fold = Path()
            fold.move(to: CGPoint(x: 18.35, y: 2.5))
            fold.addLine(to: CGPoint(x: 18.35, y: 6.6))
            fold.addQuadCurve(to: CGPoint(x: 20.6, y: 8.9), control: CGPoint(x: 18.35, y: 8.9))
            fold.addLine(to: CGPoint(x: 25.0, y: 8.9))
            fold.closeSubpath()
            ctx.fill(fold, with: .linearGradient(Gradient(colors: [Color(white: 0.97), Color(white: 0.82)]),
                                                 startPoint: CGPoint(x: 18, y: 2), endPoint: CGPoint(x: 25, y: 9)))

        case .desktop:
            let bodyRect = CGRect(x: 1.4, y: 2.6, width: 27.2, height: 17.6)
            let body = Path(roundedRect: bodyRect, cornerRadius: 5.0, style: .continuous)
            ctx.fill(body, with: grayGradient(selected))
            ctx.stroke(body, with: .linearGradient(Gradient(colors: [Color.white.opacity(0.26), Color.black.opacity(0.14)]),
                                                   startPoint: CGPoint(x: 15, y: 2.6), endPoint: CGPoint(x: 15, y: 20.2)),
                       lineWidth: 0.8)
            // neck
            var neck = Path()
            neck.move(to: CGPoint(x: 13.3, y: 20.0))
            neck.addLine(to: CGPoint(x: 16.7, y: 20.0))
            neck.addLine(to: CGPoint(x: 17.5, y: 25.1))
            neck.addLine(to: CGPoint(x: 12.5, y: 25.1))
            neck.closeSubpath()
            ctx.fill(neck, with: .color(Color(white: 0.58)))
            // foot
            let foot = Path(roundedRect: CGRect(x: 8.8, y: 24.6, width: 12.4, height: 2.7), cornerRadius: 1.35)
            ctx.fill(foot, with: .linearGradient(Gradient(colors: [Color(white: 0.80), Color(white: 0.62)]),
                                                 startPoint: CGPoint(x: 15, y: 24.6), endPoint: CGPoint(x: 15, y: 27.3)))
            // tiny highlight on screen
            ctx.fill(Path(roundedRect: CGRect(x: 4.4, y: 4.4, width: 21.2, height: 3.0), cornerRadius: 1.5),
                     with: .color(Color.white.opacity(0.10)))

        case .applications:
            // subtle faded crossbar
            var bar = Path()
            bar.move(to: CGPoint(x: 3.8, y: 17.4))
            bar.addLine(to: CGPoint(x: 26.2, y: 17.4))
            ctx.stroke(bar, with: .linearGradient(Gradient(stops: [
                .init(color: Color(white: 0.66, opacity: 0.0), location: 0.0),
                .init(color: Color(white: 0.66, opacity: 0.62), location: 0.27),
                .init(color: Color(white: 0.56, opacity: 0.62), location: 0.73),
                .init(color: Color(white: 0.56, opacity: 0.0), location: 1.0)
            ]), startPoint: CGPoint(x: 3.8, y: 17.4), endPoint: CGPoint(x: 26.2, y: 17.4)),
                       style: StrokeStyle(lineWidth: 2.6, lineCap: .round))
            // darker slash
            var slash = Path()
            slash.move(to: CGPoint(x: 10.6, y: 6.4))
            slash.addLine(to: CGPoint(x: 24.2, y: 26.0))
            ctx.stroke(slash, with: .linearGradient(Gradient(colors: [Color(white: 0.58), Color(white: 0.40)]),
                                                    startPoint: CGPoint(x: 10.6, y: 6.4), endPoint: CGPoint(x: 24.2, y: 26.0)),
                       style: StrokeStyle(lineWidth: 3.0, lineCap: .round))
            // bright slash
            var bright = Path()
            bright.move(to: CGPoint(x: 6.2, y: 26.8))
            bright.addLine(to: CGPoint(x: 19.0, y: 3.6))
            ctx.stroke(bright, with: .linearGradient(Gradient(colors: [Color(white: 0.92), Color(white: 0.78)]),
                                                     startPoint: CGPoint(x: 6.2, y: 26.8), endPoint: CGPoint(x: 19.0, y: 3.6)),
                       style: StrokeStyle(lineWidth: 3.2, lineCap: .round))
            // rounded tip reproduction
            ctx.fill(Path(ellipseIn: CGRect(x: 17.4, y: 2.0, width: 3.2, height: 3.2)), with: .color(Color(white: 0.86)))
            ctx.fill(Path(ellipseIn: CGRect(x: 4.7, y: 25.3, width: 3.2, height: 3.2)), with: .color(Color(white: 0.92)))

        case .icloud:
            var cloud = Path()
            cloud.addRoundedRect(in: CGRect(x: 2.4, y: 14.2, width: 25.2, height: 11.6), cornerSize: CGSize(width: 5.8, height: 5.8))
            cloud.addEllipse(in: CGRect(x: 2.2, y: 14.8, width: 11.6, height: 11.2))
            cloud.addEllipse(in: CGRect(x: 7.2, y: 9.6, width: 11.4, height: 12.2))
            cloud.addEllipse(in: CGRect(x: 11.8, y: 4.8, width: 13.6, height: 14.6))
            cloud.addEllipse(in: CGRect(x: 18.0, y: 12.8, width: 10.2, height: 10.6))
            cloud.addEllipse(in: CGRect(x: 20.0, y: 15.2, width: 8.8, height: 9.8))
            ctx.fill(cloud, with: .linearGradient(Gradient(colors: [Color(white: 0.52), Color(white: 0.36)]),
                                                  startPoint: CGPoint(x: 12, y: 5), endPoint: CGPoint(x: 19, y: 27)))
            // soft top-left light on the largest lobe
            ctx.drawLayer { layer in
                layer.clip(to: cloud)
                layer.fill(Path(ellipseIn: CGRect(x: 10.0, y: 3.0, width: 17.0, height: 17.0)),
                           with: .linearGradient(Gradient(colors: [Color.white.opacity(0.14), Color.white.opacity(0)]),
                                                 startPoint: CGPoint(x: 14, y: 5), endPoint: CGPoint(x: 22, y: 17)))
            }

        case .home:
            // body
            var body = Path()
            body.move(to: CGPoint(x: 5.5, y: 13.6))
            body.addLine(to: CGPoint(x: 15.0, y: 5.6))
            body.addLine(to: CGPoint(x: 24.5, y: 13.6))
            body.addLine(to: CGPoint(x: 24.5, y: 21.8))
            body.addQuadCurve(to: CGPoint(x: 19.7, y: 26.9), control: CGPoint(x: 24.5, y: 26.9))
            body.addLine(to: CGPoint(x: 10.3, y: 26.9))
            body.addQuadCurve(to: CGPoint(x: 5.5, y: 21.8), control: CGPoint(x: 5.5, y: 26.9))
            body.closeSubpath()
            ctx.fill(body, with: .linearGradient(Gradient(colors: [Color(white: 0.53), Color(white: 0.35)]),
                                                 startPoint: CGPoint(x: 15, y: 8), endPoint: CGPoint(x: 15, y: 27)))
            // dark doorway
            var door = Path()
            door.move(to: CGPoint(x: 12.7, y: 26.9))
            door.addLine(to: CGPoint(x: 12.7, y: 21.0))
            door.addArc(center: CGPoint(x: 15.0, y: 21.0), radius: 2.3, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false)
            door.addLine(to: CGPoint(x: 17.3, y: 26.9))
            door.closeSubpath()
            ctx.fill(door, with: .color(Color(white: 0.20)))
            // bright roof chevron
            var roof = Path()
            roof.move(to: CGPoint(x: 2.8, y: 13.3))
            roof.addLine(to: CGPoint(x: 15.0, y: 3.1))
            roof.addLine(to: CGPoint(x: 27.2, y: 13.3))
            let roofStyle = StrokeStyle(lineWidth: 3.1, lineCap: .round, lineJoin: .round)
            ctx.stroke(roof, with: .color(Color.black.opacity(0.18)), style: StrokeStyle(lineWidth: 3.1, lineCap: .round, lineJoin: .round))
            ctx.stroke(roof, with: .linearGradient(Gradient(colors: [Color(white: 0.88), Color(white: 0.70)]),
                                                   startPoint: CGPoint(x: 15, y: 3), endPoint: CGPoint(x: 15, y: 14)),
                       style: roofStyle)

        case .airdrop:
            let center = CGPoint(x: 15.0, y: 15.2)
            func ring(_ radius: CGFloat, _ width: CGFloat, _ topAlpha: Double) -> Path {
                Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
            }
            let ringStyle = { (w: CGFloat) in StrokeStyle(lineWidth: w, lineCap: .round) }
            ctx.stroke(ring(11.6, 2.5, 0.8), with: .linearGradient(Gradient(colors: [Color(white: 0.64), Color(white: 0.38)]),
                                                                   startPoint: CGPoint(x: 15, y: 3), endPoint: CGPoint(x: 15, y: 27)), style: ringStyle(2.5))
            ctx.stroke(ring(7.3, 2.3, 0.8), with: .linearGradient(Gradient(colors: [Color(white: 0.62), Color(white: 0.37)]),
                                                                  startPoint: CGPoint(x: 15, y: 8), endPoint: CGPoint(x: 15, y: 22)), style: ringStyle(2.3))
            ctx.fill(ring(2.2, 0, 0.8), with: .color(Color(white: 0.56)))
            // white pointer / person
            var tri = Path()
            tri.move(to: CGPoint(x: 15.0, y: 13.6))
            tri.addLine(to: CGPoint(x: 21.4, y: 23.6))
            tri.addQuadCurve(to: CGPoint(x: 20.2, y: 26.7), control: CGPoint(x: 22.8, y: 26.1))
            tri.addLine(to: CGPoint(x: 9.8, y: 26.7))
            tri.addQuadCurve(to: CGPoint(x: 8.6, y: 23.6), control: CGPoint(x: 7.2, y: 26.1))
            tri.closeSubpath()
            ctx.fill(tri, with: .linearGradient(Gradient(colors: [Color.white, Color(white: 0.84)]),
                                                startPoint: CGPoint(x: 15, y: 13.5), endPoint: CGPoint(x: 15, y: 26.7)))
            ctx.stroke(tri, with: .color(Color.black.opacity(0.12)), lineWidth: 0.7)

        case .network:
            let circle = Path(ellipseIn: CGRect(x: 2.7, y: 2.7, width: 24.6, height: 24.6))
            ctx.fill(circle, with: .linearGradient(Gradient(colors: [selected ? Color(white: 0.72) : Color(white: 0.67), Color(white: 0.43)]),
                                                   startPoint: CGPoint(x: 9, y: 3), endPoint: CGPoint(x: 21, y: 28)))
            ctx.drawLayer { layer in
                layer.clip(to: circle)
                let lineShading = GraphicsContext.Shading.color(Color(white: 0.95, opacity: 0.90))
                let style = StrokeStyle(lineWidth: 2.15, lineCap: .round, lineJoin: .round)
                // meridian
                layer.stroke(Path(ellipseIn: CGRect(x: 9.3, y: 2.2, width: 11.4, height: 25.6)), with: lineShading, style: style)
                // equator
                var eq = Path()
                eq.move(to: CGPoint(x: 1.4, y: 15.0))
                eq.addLine(to: CGPoint(x: 28.6, y: 15.0))
                layer.stroke(eq, with: lineShading, style: style)
                // curved latitude lines (clipped by circle)
                layer.stroke(Path(ellipseIn: CGRect(x: 2.6, y: 4.2, width: 24.8, height: 9.4)), with: lineShading, style: style)
                layer.stroke(Path(ellipseIn: CGRect(x: 2.6, y: 16.4, width: 24.8, height: 9.4)), with: lineShading, style: style)
            }
            ctx.stroke(circle, with: .linearGradient(Gradient(colors: [Color.white.opacity(0.35), Color.black.opacity(0.18)]),
                                                     startPoint: CGPoint(x: 9, y: 3), endPoint: CGPoint(x: 21, y: 28)), lineWidth: 0.9)
        }
    }
}

// MARK: - Reference folder icon

struct FolderIconView: View {
    var width: CGFloat = 124
    var height: CGFloat = 102

    var body: some View {
        Canvas { context, size in
            var ctx = context
            ctx.scaleBy(x: size.width / 124.0, y: size.height / 102.0)
            drawFolder(&ctx)
        }
        .frame(width: width, height: height)
        .shadow(color: Color.black.opacity(0.22), radius: max(1, width * 0.046), x: 0, y: width * 0.035)
    }

    private func drawFolder(_ ctx: inout GraphicsContext) {
        // ---- Back plate with raised tab ----
        var back = Path()
        back.move(to: CGPoint(x: 0, y: 22))
        back.addCurve(to: CGPoint(x: 27, y: 0), control1: CGPoint(x: 0, y: 9), control2: CGPoint(x: 9, y: 0))
        back.addLine(to: CGPoint(x: 38.5, y: 0))
        back.addCurve(to: CGPoint(x: 61, y: 8.5), control1: CGPoint(x: 49, y: 0), control2: CGPoint(x: 57, y: 4))
        back.addCurve(to: CGPoint(x: 84, y: 9.8), control1: CGPoint(x: 66.5, y: 10.5), control2: CGPoint(x: 74, y: 9.8))
        back.addLine(to: CGPoint(x: 104.5, y: 9.8))
        back.addCurve(to: CGPoint(x: 124, y: 29.3), control1: CGPoint(x: 115.8, y: 9.8), control2: CGPoint(x: 124, y: 17.5))
        back.addLine(to: CGPoint(x: 124, y: 78))
        back.addLine(to: CGPoint(x: 0, y: 78))
        back.closeSubpath()

        ctx.fill(back, with: .linearGradient(
            Gradient(stops: [
                .init(color: Color(r: 92, g: 125, b: 225), location: 0.00),
                .init(color: Color(r: 84, g: 117, b: 219), location: 0.08),
                .init(color: Color(r: 75, g: 110, b: 217), location: 0.18),
                .init(color: Color(r: 69, g: 106, b: 216), location: 0.32),
                .init(color: Color(r: 63, g: 100, b: 214), location: 0.55),
                .init(color: Color(r: 56, g: 93, b: 210), location: 1.00)
            ]),
            startPoint: CGPoint(x: 62, y: 0), endPoint: CGPoint(x: 62, y: 100)))

        ctx.drawLayer { layer in
            layer.clip(to: back)
            // the right half of the plate catches a little more sky light
            layer.fill(Path(CGRect(x: 58, y: 0, width: 66, height: 100)),
                       with: .linearGradient(Gradient(colors: [Color(r: 90, g: 122, b: 223, a: 0.0), Color(r: 94, g: 126, b: 226, a: 0.62)]),
                                             startPoint: CGPoint(x: 58, y: 0), endPoint: CGPoint(x: 124, y: 0)))
            // soft rim light along the top of the tab and plate
            layer.stroke(back, with: .linearGradient(
                Gradient(colors: [Color.white.opacity(0.18), Color.white.opacity(0.05), Color.clear]),
                startPoint: CGPoint(x: 62, y: 0), endPoint: CGPoint(x: 62, y: 26)), lineWidth: 1.4)
            // soft sheen on the tab
            layer.fill(Path(ellipseIn: CGRect(x: 8, y: -20, width: 96, height: 44)),
                       with: .linearGradient(Gradient(colors: [Color.white.opacity(0.10), Color.clear]),
                                             startPoint: CGPoint(x: 58, y: 0), endPoint: CGPoint(x: 58, y: 24)))
        }

        // ---- Front flap: generous radius at the top, tighter at the bottom ----
        let frontRect = CGRect(x: 0.4, y: 18.5, width: 123.2, height: 83.9)
        let front = Path(roundedRect: frontRect,
                         cornerRadii: RectangleCornerRadii(topLeading: 29, bottomLeading: 16, bottomTrailing: 16, topTrailing: 29),
                         style: .continuous)
        // soft shadow cast onto the back plate
        ctx.drawLayer { layer in
            layer.addFilter(.shadow(color: Color.black.opacity(0.34), radius: 3.2, x: 0, y: -1.4))
            layer.fill(front, with: .color(Color(r: 68, g: 100, b: 212)))
        }
        // body gradient: luminous periwinkle plateau fading slightly at the foot
        ctx.fill(front, with: .linearGradient(
            Gradient(stops: [
                .init(color: Color(r: 122, g: 156, b: 251), location: 0.00),
                .init(color: Color(r: 120, g: 154, b: 251), location: 0.14),
                .init(color: Color(r: 120, g: 154, b: 251), location: 0.26),
                .init(color: Color(r: 119, g: 153, b: 250), location: 0.50),
                .init(color: Color(r: 119, g: 153, b: 250), location: 0.68),
                .init(color: Color(r: 114, g: 150, b: 250), location: 0.78),
                .init(color: Color(r: 108, g: 146, b: 250), location: 0.86),
                .init(color: Color(r: 106, g: 143, b: 250), location: 0.94),
                .init(color: Color(r: 102, g: 139, b: 249), location: 1.00)
            ]),
            startPoint: CGPoint(x: 62, y: frontRect.minY), endPoint: CGPoint(x: 62, y: frontRect.maxY)))

        ctx.drawLayer { layer in
            layer.clip(to: front)
            // rounded inner shading along both sides (blue-preserving multiply)
            layer.fill(Path(CGRect(x: 0, y: 18, width: 18, height: 86)),
                       with: .linearGradient(Gradient(colors: [Color(r: 60, g: 115, b: 250, a: 0.21), Color(r: 60, g: 115, b: 250, a: 0.0)]),
                                             startPoint: CGPoint(x: 1.5, y: 0), endPoint: CGPoint(x: 18, y: 0)))
            layer.fill(Path(CGRect(x: 102, y: 18, width: 22, height: 86)),
                       with: .linearGradient(Gradient(colors: [Color(r: 60, g: 115, b: 250, a: 0.0), Color(r: 60, g: 115, b: 250, a: 0.28)]),
                                             startPoint: CGPoint(x: 102, y: 0), endPoint: CGPoint(x: 122.5, y: 0)))

            // glossy top rim band that hugs the flap's rounded top corners
            let band = front.subtracting(front.offsetBy(dx: 0, dy: 13.4))
            layer.fill(band, with: .linearGradient(
                Gradient(stops: [
                    .init(color: Color(r: 146, g: 163, b: 212), location: 0.000),
                    .init(color: Color(r: 178, g: 190, b: 224), location: 0.066),
                    .init(color: Color(r: 205, g: 206, b: 210), location: 0.220),
                    .init(color: Color(r: 200, g: 204, b: 216), location: 0.294),
                    .init(color: Color(r: 182, g: 196, b: 237), location: 0.375),
                    .init(color: Color(r: 160, g: 181, b: 247), location: 0.456),
                    .init(color: Color(r: 143, g: 170, b: 250), location: 0.515),
                    .init(color: Color(r: 138, g: 168, b: 252), location: 0.580),
                    .init(color: Color(r: 129, g: 164, b: 248), location: 0.680),
                    .init(color: Color(r: 124, g: 158, b: 248), location: 0.800),
                    .init(color: Color(r: 120, g: 154, b: 250), location: 0.950),
                    .init(color: Color(r: 120, g: 154, b: 250), location: 1.000)
                ]),
                startPoint: CGPoint(x: 62, y: 18.4), endPoint: CGPoint(x: 62, y: 32.0)))
        }
    }
}

// MARK: - Generic file glyph

struct FileGlyph: View {
    let kind: FileKind
    var size: CGFloat = 92

    var body: some View {
        ZStack {
            switch kind {
            case .folder:
                FolderIconView(width: size * 1.15, height: size * 0.94)
            case .image:
                roundedTile(colors: [Color(r: 96, g: 205, b: 232), Color(r: 70, g: 126, b: 236)])
                    .overlay(alignment: .topTrailing) {
                        Circle().fill(Color.white.opacity(0.9)).frame(width: size * 0.17, height: size * 0.17)
                            .padding(size * 0.16)
                    }
                    .overlay(alignment: .bottom) {
                        GeometryReader { geo in
                            let w = geo.size.width, h = geo.size.height
                            Path { p in
                                p.move(to: CGPoint(x: 0, y: h))
                                p.addLine(to: CGPoint(x: w * 0.34, y: h * 0.42))
                                p.addLine(to: CGPoint(x: w * 0.55, y: h * 0.70))
                                p.addLine(to: CGPoint(x: w * 0.72, y: h * 0.50))
                                p.addLine(to: CGPoint(x: w, y: h))
                                p.closeSubpath()
                            }
                            .fill(Color.white.opacity(0.86))
                            .clipShape(RoundedRectangle(cornerRadius: size * 0.18, style: .continuous))
                        }
                    }
            case .audio:
                roundedTile(colors: [Color(r: 255, g: 128, b: 180), Color(r: 132, g: 92, b: 244)])
                    .overlay(waveform)
            case .video:
                RoundedRectangle(cornerRadius: size * 0.20, style: .continuous)
                    .fill(LinearGradient(colors: [Color(r: 78, g: 76, b: 130), Color(r: 31, g: 30, b: 55)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .overlay(alignment: .topLeading) {
                        HStack(spacing: 3) {
                            Circle().fill(Color(r: 255, g: 110, b: 100)); Circle().fill(Color(r: 255, g: 200, b: 86)); Circle().fill(Color(r: 98, g: 214, b: 120))
                        }
                        .frame(width: size * 0.24)
                        .padding(size * 0.12)
                    }
                    .overlay {
                        ZStack {
                            Circle().fill(Color.white.opacity(0.16)).frame(width: size * 0.44, height: size * 0.44)
                            Image(systemName: "play.fill").font(.system(size: size * 0.19, weight: .bold)).foregroundColor(.white).offset(x: size * 0.02)
                        }
                    }
            case .application:
                RoundedRectangle(cornerRadius: size * 0.23, style: .continuous)
                    .fill(LinearGradient(colors: [Color(r: 110, g: 154, b: 255), Color(r: 58, g: 98, b: 238)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .overlay {
                        Image(systemName: "sparkles").font(.system(size: size * 0.38, weight: .semibold)).foregroundColor(.white.opacity(0.95))
                    }
                    .overlay(alignment: .bottomTrailing) {
                        Text("APP").font(.system(size: max(7, size * 0.10), weight: .heavy)).foregroundColor(.white.opacity(0.85)).padding(size * 0.08)
                    }
            case .archive:
                RoundedRectangle(cornerRadius: size * 0.18, style: .continuous)
                    .fill(LinearGradient(colors: [Color(r: 247, g: 198, b: 92), Color(r: 202, g: 137, b: 46)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .overlay {
                        VStack(spacing: 0) {
                            Image(systemName: "zipper").font(.system(size: size * 0.58, weight: .regular)).foregroundColor(.white.opacity(0.94))
                        }
                    }
            case .font:
                RoundedRectangle(cornerRadius: size * 0.17, style: .continuous)
                    .fill(LinearGradient(colors: [Color(white: 0.98), Color(r: 224, g: 230, b: 243)], startPoint: .top, endPoint: .bottom))
                    .overlay {
                        Text("Aa").font(.system(size: size * 0.44, weight: .bold, design: .serif))
                            .foregroundColor(Color(r: 38, g: 46, b: 66))
                    }
                    .overlay(alignment: .bottom) {
                        RoundedRectangle(cornerRadius: 3).fill(kind.tint).frame(height: size * 0.09).padding(.horizontal, size * 0.16).padding(.bottom, size * 0.12)
                    }
            case .design:
                RoundedRectangle(cornerRadius: size * 0.19, style: .continuous)
                    .fill(LinearGradient(colors: [Color(r: 48, g: 52, b: 68), Color(r: 24, g: 27, b: 38)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .overlay {
                        HStack(spacing: size * 0.035) {
                            Circle().fill(Color(r: 255, g: 96, b: 112)).frame(width: size * 0.17, height: size * 0.17)
                            Circle().fill(Color(r: 255, g: 158, b: 72)).frame(width: size * 0.17, height: size * 0.17)
                            Circle().fill(Color(r: 152, g: 112, b: 255)).frame(width: size * 0.17, height: size * 0.17)
                            Circle().fill(Color(r: 68, g: 203, b: 186)).frame(width: size * 0.17, height: size * 0.17)
                        }
                    }
            case .pdf, .text, .code, .document, .spreadsheet, .presentation, .other:
                paperGlyph
            }
        }
        .frame(width: size, height: size)
    }

    private func roundedTile(colors: [Color]) -> some View {
        RoundedRectangle(cornerRadius: size * 0.20, style: .continuous)
            .fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay(RoundedRectangle(cornerRadius: size * 0.20, style: .continuous).strokeBorder(Color.white.opacity(0.20), lineWidth: 1))
    }

    private var waveform: some View {
        HStack(spacing: size * 0.045) {
            ForEach([0.28, 0.55, 0.85, 0.45, 0.95, 0.62, 0.36, 0.72, 0.30], id: \.self) { h in
                Capsule().fill(Color.white.opacity(0.92)).frame(width: size * 0.055, height: size * 0.62 * h)
            }
        }
    }

    private var paperGlyph: some View {
        let accent: Color = kind.tint
        let darkPaper = kind == .code
        return ZStack {
            // page body with folded corner
            let shape = FoldedPageShape()
            shape.fill(darkPaper
                       ? LinearGradient(colors: [Color(r: 45, g: 46, b: 70), Color(r: 27, g: 28, b: 45)], startPoint: .top, endPoint: .bottom)
                       : LinearGradient(colors: [Color(white: 0.98), Color(r: 226, g: 230, b: 238)], startPoint: .top, endPoint: .bottom))
            shape.fill(LinearGradient(colors: [Color.white.opacity(darkPaper ? 0.05 : 0.35), Color.clear], startPoint: .topLeading, endPoint: .center))
            // accent bar on left edge
            RoundedRectangle(cornerRadius: size * 0.03).fill(accent)
                .frame(width: size * 0.085, height: size * 0.58)
                .offset(x: -size * 0.315, y: size * 0.12)
            // Clip the fold to the same diagonal as the page.
            shape.fill(.clear)
                .overlay(alignment: .topTrailing) {
                    let fold = size * 0.74 * FoldedPageShape.foldFraction
                    UnevenRoundedRectangle(bottomLeadingRadius: fold * 0.28)
                        .fill(darkPaper ? .white.opacity(0.25) : accent.opacity(0.45))
                        .frame(width: fold, height: fold)
                }
                .clipShape(shape)
            // content mark
            contentMark(accent: accent, darkPaper: darkPaper)
        }
        .frame(width: size * 0.74, height: size * 0.90)
    }

    @ViewBuilder
    private func contentMark(accent: Color, darkPaper: Bool) -> some View {
        let fg = darkPaper ? Color.white.opacity(0.92) : Color(r: 74, g: 82, b: 98)
        switch kind {
        case .pdf:
            VStack(spacing: size * 0.07) {
                Image(systemName: "doc.richtext.fill").font(.system(size: size * 0.30, weight: .semibold)).foregroundColor(accent)
                Text("PDF").font(.system(size: size * 0.14, weight: .heavy, design: .rounded)).foregroundColor(.white)
                    .padding(.horizontal, size * 0.09).padding(.vertical, size * 0.03)
                    .background(Capsule().fill(accent))
            }
            .offset(x: size * 0.02)
        case .code:
            VStack(spacing: size * 0.08) {
                Image(systemName: "chevron.left.forwardslash.chevron.right").font(.system(size: size * 0.26, weight: .bold)).foregroundColor(Color(r: 174, g: 150, b: 255))
                VStack(alignment: .leading, spacing: size * 0.055) {
                    Capsule().fill(Color.white.opacity(0.35)).frame(width: size * 0.26, height: size * 0.04)
                    Capsule().fill(Color.white.opacity(0.22)).frame(width: size * 0.18, height: size * 0.04)
                }
            }
            .offset(x: size * 0.03)
        case .text, .document, .other:
            VStack(alignment: .leading, spacing: size * 0.065) {
                Image(systemName: kind == .text ? "text.alignleft" : "doc.text.fill")
                    .font(.system(size: size * 0.25, weight: .semibold)).foregroundColor(accent)
                ForEach([0.48, 0.40, 0.46, 0.30], id: \.self) { w in
                    Capsule().fill(fg.opacity(0.48)).frame(width: size * w, height: size * 0.038)
                }
            }
            .offset(x: size * 0.04)
        case .spreadsheet:
            VStack(spacing: size * 0.055) {
                Image(systemName: "tablecells.fill").font(.system(size: size * 0.32, weight: .semibold)).foregroundColor(accent)
                HStack(spacing: size * 0.045) {
                    ForEach(0..<3, id: \.self) { i in
                        RoundedRectangle(cornerRadius: 2).fill(fg.opacity(0.30 + Double(i) * 0.1)).frame(width: size * 0.10, height: size * 0.18)
                    }
                }
            }
            .offset(x: size * 0.02)
        case .presentation:
            VStack(spacing: size * 0.075) {
                Image(systemName: "play.rectangle.fill").font(.system(size: size * 0.32, weight: .semibold)).foregroundColor(accent)
                HStack(alignment: .bottom, spacing: size * 0.04) {
                    ForEach([0.10, 0.18, 0.13, 0.22], id: \.self) { h in
                        Capsule().fill(fg.opacity(0.45)).frame(width: size * 0.06, height: size * h)
                    }
                }
            }
            .offset(x: size * 0.02)
        default:
            EmptyView()
        }
    }
}

struct FoldedPageShape: Shape {
    static let foldFraction: CGFloat = 0.34

    func path(in rect: CGRect) -> Path {
        let fold = rect.width * Self.foldFraction
        let r = rect.width * 0.13
        var p = Path()
        p.move(to: CGPoint(x: rect.minX + r, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX - fold, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + fold))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - r))
        p.addQuadCurve(to: CGPoint(x: rect.maxX - r, y: rect.maxY), control: CGPoint(x: rect.maxX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX + r, y: rect.maxY))
        p.addQuadCurve(to: CGPoint(x: rect.minX, y: rect.maxY - r), control: CGPoint(x: rect.minX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.minY + r))
        p.addQuadCurve(to: CGPoint(x: rect.minX + r, y: rect.minY), control: CGPoint(x: rect.minX, y: rect.minY))
        p.closeSubpath()
        return p
    }
}

/// The main visual for an item in grid / gallery / preview contexts.
struct ItemVisual: View {
    let item: FileItem
    var folderWidth: CGFloat = 72
    var glyphSize: CGFloat = 54

    var body: some View {
        Group {
        if item.customIcon, let url = item.url {
            let side = item.isFolder ? folderWidth : glyphSize
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                .resizable().scaledToFit().frame(width: side, height: side)
        } else if item.kind == .application, let url = item.url {
            InstalledAppIcon(url: url, size: glyphSize)
        } else if item.kind == .folder {
            FolderIconView(width: folderWidth, height: folderWidth * 102 / 124)
        } else if item.kind == .image, let url = item.url {
            ThumbnailView(url: url, side: glyphSize, modifiedAt: item.modifiedAt)
        } else if item.kind == .video, let url = item.url {
            VideoThumbnailView(url: url, modifiedAt: item.modifiedAt, side: glyphSize)
        } else {
            FileGlyph(kind: item.kind, size: glyphSize)
        }
        }
        .modifier(HiddenItemFinish(isHidden: item.isHidden))
        .overlay(alignment: .topTrailing) {
            HStack(spacing: -3) {
                ForEach(item.tags.prefix(3), id: \.self) { tag in
                    Circle().fill(TagPalette.color(for: tag)).frame(width: 11, height: 11)
                        .overlay(Circle().stroke(.black.opacity(0.38), lineWidth: 1))
                }
            }.allowsHitTesting(false)
        }
    }
}

/// Small icon used in rows and breadcrumbs.
struct ItemMiniIcon: View {
    let item: FileItem
    var size: CGFloat = 26

    var body: some View {
        Group {
        if item.customIcon, let url = item.url {
            let side = size
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                .resizable().scaledToFit().frame(width: side, height: side)
        } else if item.kind == .application, let url = item.url {
            InstalledAppIcon(url: url, size: size)
        } else if item.kind == .folder {
            FolderIconView(width: size, height: size * 102 / 124).shadow(color: .black.opacity(0.25), radius: 2, y: 1.5)
        } else if item.kind == .image, let url = item.url {
            ThumbnailView(url: url, side: size * 0.84, corner: size * 0.18, modifiedAt: item.modifiedAt)
                .frame(width: size, height: size)
        } else if item.kind == .video, let url = item.url {
            VideoThumbnailView(url: url, modifiedAt: item.modifiedAt, side: size * 0.84)
                .frame(width: size, height: size)
        } else {
            FileGlyph(kind: item.kind, size: size * 0.86)
        }
        }
        .modifier(HiddenItemFinish(isHidden: item.isHidden))
    }
}

/// A muted graphite finish keeps hidden items recognizable in every view.
private struct HiddenItemFinish: ViewModifier {
    let isHidden: Bool

    func body(content: Content) -> some View {
        if isHidden {
            content
                .saturation(0)
                .brightness(-0.43)
                .contrast(0.85)
                .opacity(0.88)
        } else {
            content
        }
    }
}

/// Resolve installed bundle icons through Finder's registered icon services.
/// Keep the original image sizing and cache per path for all view modes.
@MainActor
private enum InstalledAppIconCache {
    private static let images: NSCache<NSURL, NSImage> = {
        let cache = NSCache<NSURL, NSImage>()
        cache.countLimit = 300
        return cache
    }()

    static func icon(for url: URL) -> NSImage {
        let key = url as NSURL
        if let image = images.object(forKey: key) { return image }
        let image = NSWorkspace.shared.icon(forFile: url.path)
        images.setObject(image, forKey: key)
        return image
    }
}

private struct InstalledAppIcon: View {
    let url: URL
    let size: CGFloat
    @State private var image: NSImage?

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFit()
            } else {
                FileGlyph(kind: .application, size: size)
            }
        }
        .frame(width: size, height: size)
        .task(id: url) {
            image = InstalledAppIconCache.icon(for: url)
        }
    }
}

// MARK: - Image thumbnails

private struct VideoThumbnailView: View {
    let url: URL
    let modifiedAt: Date
    let side: CGFloat
    @State private var image: NSImage?

    private var cacheKey: String {
        "video:\(url.path)#\(modifiedAt.timeIntervalSince1970)#\(Int(side))"
    }

    /// Size-independent key so a drag preview can reuse the thumbnail that is
    /// already on screen without waiting for Quick Look again.
    private var sharedKey: String {
        "video:\(url.path)#\(modifiedAt.timeIntervalSince1970)"
    }

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: side, height: side)
                    .clipShape(RoundedRectangle(cornerRadius: side * 0.16))
            } else {
                FileGlyph(kind: .video, size: side)
            }
        }
        .frame(width: side, height: side)
        .task(id: cacheKey) {
            image = nil
            if let cached = ThumbnailCache.shared.image(for: cacheKey) {
                image = cached
                return
            }
            if let cached = ThumbnailCache.shared.image(for: sharedKey) {
                image = cached
                return
            }
            let request = QLThumbnailGenerator.Request(
                fileAt: url, size: CGSize(width: max(side, 64), height: max(side, 64)),
                scale: 2, representationTypes: .thumbnail
            )
            do {
                let thumbnail = try await QLThumbnailGenerator.shared.generateBestRepresentation(for: request)
                guard !Task.isCancelled else { return }
                ThumbnailCache.shared.store(thumbnail.nsImage, for: cacheKey)
                ThumbnailCache.shared.store(thumbnail.nsImage, for: sharedKey)
                image = thumbnail.nsImage
            } catch {
                // Keep the video icon for unsupported or unavailable files.
            }
        }
    }
}

final class ThumbnailCache {
    static let shared = ThumbnailCache()
    private let cache = NSCache<NSString, NSImage>()
    private init() { cache.countLimit = 300 }

    func image(for key: String) -> NSImage? { cache.object(forKey: key as NSString) }
    func store(_ image: NSImage, for key: String) { cache.setObject(image, forKey: key as NSString) }

    nonisolated static func loadThumbnail(url: URL, maxPixel: CGFloat) -> NSImage? {
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel * 2,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true
        ]
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
        return NSImage(cgImage: cg, size: NSSize(width: maxPixel, height: maxPixel))
    }
}

struct ThumbnailView: View {
    let url: URL
    var side: CGFloat = 90
    var corner: CGFloat? = nil
    var modifiedAt: Date? = nil
    @State private var image: NSImage?

    private var cacheKey: String {
        url.path + "#\(Int(side))#" + String(format: "%.3f", modifiedAt?.timeIntervalSince1970 ?? 0)
    }

    var body: some View {
        ZStack {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                FileGlyph(kind: .image, size: side)
            }
        }
        .frame(width: side, height: side)
        .clipShape(RoundedRectangle(cornerRadius: corner ?? side * 0.16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: corner ?? side * 0.16, style: .continuous).strokeBorder(Color.white.opacity(0.18), lineWidth: 1))
        .shadow(color: Color.black.opacity(0.35), radius: 7, x: 0, y: 5)
        .task(id: cacheKey) {
            if let cached = ThumbnailCache.shared.image(for: cacheKey) { image = cached; return }
            let loaded = await Task.detached(priority: .utility) {
                ThumbnailCache.loadThumbnail(url: url, maxPixel: max(side, 64))
            }.value
            if let loaded {
                ThumbnailCache.shared.store(loaded, for: cacheKey)
                image = loaded
            }
        }
    }
}
